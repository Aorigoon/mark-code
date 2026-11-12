import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/widgets/input_card.dart';
import '../../services/browser/browser_bridge.dart';
import '../../services/chat_bridge.dart';
import '../../services/opencode/models/models.dart';
import '../../services/secrets/secret_store.dart';
import '../agent/state/agent_controller.dart';
import '../browser/live_browser_card.dart' show showBrowserSheet;
import '../connectors/custom_accounts.dart';

/// The box the agent asks for with `request_secret`: the site's icon and
/// name, one pill field per value (passwords hidden with an eye), a Login /
/// Save button, and "Secured by Mark". Values are stored encrypted and
/// exported to the AI's shell as environment variables; the AI never sees
/// them.
///
/// Instead of typing a password the user can log in themselves in Mark's
/// browser (the login stays saved there for later chats), or close the box.
/// Either answer reaches the waiting tool through [ChatBridge], so the AI
/// continues on its own. If the tool already stopped waiting, saving sends
/// the AI a short note so it picks the task up again.
class SecretRequestCard extends StatefulWidget {
  final OcToolPart? part;
  final String? name;
  final String? label;
  final String? help;

  /// Several env vars in one box without a tool part ("Update key" on a
  /// custom account).
  final List<String>? names;

  /// Opens with the inputs showing even when the values are saved.
  final bool startOpen;

  /// Called after the values were saved.
  final VoidCallback? onSaved;

  /// The box belongs to the newest reply in the chat: if its tool already
  /// stopped waiting, it still shows the form (not a "Not shared" chip).
  final bool latest;

  const SecretRequestCard({
    super.key,
    this.part,
    this.name,
    this.label,
    this.help,
    this.names,
    this.startOpen = false,
    this.onSaved,
    this.latest = false,
  });

  @override
  State<SecretRequestCard> createState() => _SecretRequestCardState();
}

class _Field {
  final String name;
  final String label;
  final String hint;
  final TextEditingController ctrl = TextEditingController();
  _Field(this.name, this.label, this.hint);

  static final _secretRe = RegExp(r'PASS|SECRET|TOKEN|KEY|PIN|OTP|CODE|PRIVATE|CREDENTIAL');
  static final _emailRe = RegExp(r'EMAIL|MAIL');
  static final _userRe = RegExp(r'USER|LOGIN|ACCOUNT|PHONE|ID$');

  bool get secret => _secretRe.hasMatch(name) || !(_emailRe.hasMatch(name) || _userRe.hasMatch(name));
  bool get email => _emailRe.hasMatch(name);
}

class _SecretRequestCardState extends State<SecretRequestCard> {
  late final List<_Field> _fields = _readFields();
  late bool _editing = widget.startOpen;
  bool _saving = false;
  bool _error = false;

  /// 'declined' or 'browser_login' once the user chose one of those.
  String? _answer;
  bool _sentFollowUp = false;

  /// One box, one or more inputs: the agent may send `fields` (each with a
  /// name, label and hint), or a single `name`.
  List<_Field> _readFields() {
    final raw = widget.part?.input['fields'];
    final out = <_Field>[];
    if (raw is List) {
      for (final f in raw) {
        if (f is Map && (f['name'] ?? '').toString().trim().isNotEmpty) {
          final n = SecretStore.normalize(f['name'].toString());
          final label = (f['label'] ?? '').toString().trim();
          final hint = (f['hint'] ?? '').toString().trim();
          out.add(
            _Field(n, label.isEmpty ? n : label, hint.isNotEmpty ? hint : (label.isNotEmpty ? label : _hintFor(n))),
          );
        }
      }
    }
    if (out.isEmpty && widget.names != null) {
      for (final n in widget.names!) {
        final v = SecretStore.normalize(n);
        if (v.isNotEmpty) out.add(_Field(v, v, _hintFor(v)));
      }
    }
    if (out.isEmpty) {
      final n = SecretStore.normalize((widget.name ?? widget.part?.input['name'] ?? 'SECRET').toString());
      out.add(_Field(n, 'Secret', _hintFor(n)));
    }
    return out;
  }

  static String _hintFor(String n) {
    if (RegExp(r'EMAIL|MAIL').hasMatch(n)) return 'Email';
    if (RegExp(r'PASS').hasMatch(n)) return 'Password';
    if (RegExp(r'USER|LOGIN').hasMatch(n)) return 'Username';
    if (RegExp(r'TOKEN').hasMatch(n)) return 'Token';
    if (RegExp(r'KEY').hasMatch(n)) return 'API key';
    return 'Paste the value';
  }

  String get _label {
    final l = (widget.label ?? widget.part?.input['label'] ?? '').toString().trim();
    return l.isEmpty ? _fields.map((f) => f.name).join(' + ') : l;
  }

  String get _help => (widget.help ?? widget.part?.input['help'] ?? '').toString().trim();

  /// `app` / `domain` from request_secret: saving adds a custom account.
  String get _app => (widget.part?.input['app'] ?? '').toString().trim();
  String get _domain => (widget.part?.input['domain'] ?? '').toString().trim();

  /// A website login (a password next to an email or username).
  bool get _isLogin =>
      _fields.length >= 2 && _fields.any((f) => f.name.contains('PASS')) && _fields.any((f) => !f.secret);

  /// The service name for titles: app, else a known name in the label.
  String get _service {
    if (_app.isNotEmpty) return _app;
    final host = SiteIcon.guess(_domain, _label);
    if (host != null) {
      final base = host.split('.').reversed.skip(1).firstOrNull ?? host;
      return base.isEmpty ? host : '${base[0].toUpperCase()}${base.substring(1)}';
    }
    return _label;
  }

  String? get _loginUrl {
    final host = SiteIcon.guess(_domain, '$_app $_label');
    if (host == null) return null;
    return 'https://$host';
  }

  /// Key the waiting tool reads its answer under (same rule as the .ts tool).
  String get _bridgeKey => ChatBridge.slug(_fields.map((f) => f.name).join('-'));

  @override
  void dispose() {
    for (final f in _fields) {
      f.ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_fields.any((f) => f.ctrl.text.trim().isEmpty)) {
      setState(() => _error = true);
      return;
    }
    setState(() {
      _saving = true;
      _error = false;
    });
    for (final f in _fields) {
      // Website logins stay in the app: typed into the browser, never in Linux.
      await SecretStore.instance.save(f.name, f.ctrl.text.trim(), browserOnly: _isLogin);
      f.ctrl.clear();
    }
    if (_app.isNotEmpty) {
      await CustomAccountStore.instance
          .register(name: _app, domain: _domain, envVars: [for (final f in _fields) f.name])
          .catchError((_) => null);
    }
    widget.onSaved?.call();
    _continueAgent('The user saved ${_fields.map((f) => '\$${f.name}').join(', ')} in the Secret box.');
    if (mounted) {
      setState(() {
        _saving = false;
        _editing = false;
        _answer = null;
      });
    }
  }

  /// How many times the user already closed this same box in this chat.
  int get _declinesBefore {
    final part = widget.part;
    if (part == null) return 0;
    var n = 0;
    for (final e in AgentController.instance.store.messages(part.sessionId)) {
      for (final p in e.parts.whereType<OcToolPart>()) {
        if (p.callId == part.callId) return n;
        if (!p.tool.contains('request_secret')) continue;
        final st = _statusOf(p);
        if ((st == 'declined' || st == 'declined_final') && _keyOf(p) == _bridgeKey) n++;
      }
    }
    return n;
  }

  static String? _statusOf(OcToolPart p) {
    final out = p.output;
    if (out == null || out.isEmpty) return null;
    try {
      final j = jsonDecode(out);
      if (j is Map) return j['status']?.toString();
    } catch (_) {}
    return null;
  }

  static String _keyOf(OcToolPart p) {
    final raw = p.input['fields'];
    final names = <String>[];
    if (raw is List) {
      for (final f in raw) {
        if (f is Map && (f['name'] ?? '').toString().trim().isNotEmpty)
          names.add(SecretStore.normalize(f['name'].toString()));
      }
    }
    if (names.isEmpty) names.add(SecretStore.normalize((p.input['name'] ?? 'SECRET').toString()));
    return ChatBridge.slug(names.join('-'));
  }

  /// After two "Not shared" in one chat the box closes by itself: the AI is
  /// told not to ask again.
  static const maxDeclines = 2;

  /// The answer recorded by the finished tool, or none.
  String? get _recorded => widget.part == null ? null : _statusOf(widget.part!);

  /// The tool is really waiting right now (not an old part left "running"
  /// after the app was closed).
  bool get _waiting {
    final p = widget.part;
    return p != null && p.isActive && AgentController.instance.store.isBusy(p.sessionId);
  }

  @override
  void initState() {
    super.initState();
    if (_waiting && _declinesBefore >= maxDeclines) {
      _answer = 'declined';
      unawaited(ChatBridge.respond('request_secret', _bridgeKey, 'declined_final'));
    }
  }

  Future<void> _decline() async {
    final part = widget.part;
    if (part == null) {
      setState(() => _editing = false);
      return;
    }
    final last = _declinesBefore + 1 >= maxDeclines;
    await ChatBridge.respond('request_secret', _bridgeKey, last ? 'declined_final' : 'declined');
    if (mounted) {
      setState(() {
        _answer = 'declined';
        _editing = false;
      });
    }
  }

  /// Opens the site in Mark's browser; the user logs in there themselves.
  /// The browser keeps the login (cookies) for later chats.
  Future<void> _loginInBrowser() async {
    final url = _loginUrl;
    if (url == null) return;
    final b = BrowserBridge.instance;
    final wait = b.userLogin(url, 'Log in to $_service, then tap Done');
    if (mounted) unawaited(showBrowserSheet(context));
    final r = await wait;
    if (r != 'done') return;
    await ChatBridge.respond('request_secret', _bridgeKey, 'browser_login', extra: {'url': b.url});
    _continueAgent(
      'The user logged in to $_service themselves in the Mark browser (no password was shared). '
      'Continue with the browser tool; the session is there.',
    );
    if (mounted) setState(() => _answer = 'browser_login');
  }

  /// When the tool already stopped waiting (it timed out), the AI would sit
  /// idle; send it one short note so it continues on its own.
  void _continueAgent(String what) {
    final part = widget.part;
    if (part == null || part.isActive || _sentFollowUp) return;
    _sentFollowUp = true;
    final agent = AgentController.instance;
    final note =
        '[Mark] $what Continue the task from where you stopped. If it matters later, update memory. '
        'If the task is finished or you need a decision, ask the user what to do next with ask_user (buttons).';
    // The AI may still be busy with other steps (it did not wait for the box):
    // send the note as soon as it is free, so it never misses the new key.
    unawaited(() async {
      for (var i = 0; i < 900 && agent.store.isBusy(part.sessionId); i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      await agent.send(part.sessionId, note);
    }());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SecretStore.instance,
      builder: (context, _) {
        final saved = _fields.every((f) => SecretStore.instance.has(f.name));
        final service = _service;
        final recorded = _recorded;
        final answer = _answer ?? (recorded == 'declined_final' ? 'declined' : recorded);
        if (answer == 'browser_login') {
          return DoneChip(text: 'Logged in to $service in the browser', icon: Icons.public_rounded);
        }
        // Closed by the user, or an old box whose tool stopped waiting:
        // one quiet chip, so it never pops up again on reopening the chat.
        final stale = widget.part != null && !_waiting && !saved && !widget.latest;
        if ((answer == 'declined' || stale) && !_editing) {
          return DoneChip(
            text: 'Not shared',
            icon: Icons.close_rounded,
            actionLabel: 'Share',
            onTap: () => setState(() {
              _answer = null;
              _editing = true;
            }),
          );
        }
        if (saved && !_editing) {
          return DoneChip(
            text: _isLogin ? '$service login saved' : '$_label saved',
            actionLabel: 'Change',
            onTap: () => setState(() => _editing = true),
          );
        }
        return _form(context, saved, service);
      },
    );
  }

  Widget _form(BuildContext context, bool saved, String service) {
    final isLogin = _isLogin;
    final description = _help.isNotEmpty
        ? _help
        : isLogin
        ? 'Enter your $service credentials and Mark will save them to your encrypted vault.'
        : 'Mark needs this to continue. It is saved encrypted on your phone and never shows in the chat.';
    return InputCard(
      leading: SiteIcon(
        domain: _domain,
        name: '$_app $_label'.trim(),
        size: 34,
        fallbackIcon: isLogin ? null : Icons.key_rounded,
      ),
      title: isLogin ? 'Login' : (_app.isNotEmpty ? '$_app · $_label' : _label),
      description: description,
      onClose: widget.part != null ? _decline : (widget.startOpen ? null : () => setState(() => _editing = false)),
      secured: true,
      children: [
        for (var i = 0; i < _fields.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          PillField(
            controller: _fields[i].ctrl,
            hint: _fields[i].hint,
            secret: _fields[i].secret,
            autofocus: i == 0 && widget.part != null && widget.part!.isActive,
            keyboardType: _fields[i].email ? TextInputType.emailAddress : null,
            autofillHints: _fields[i].email
                ? const [AutofillHints.email]
                : _fields[i].name.contains('PASS')
                ? const [AutofillHints.password]
                : null,
            action: i == _fields.length - 1 ? TextInputAction.done : TextInputAction.next,
            error: _error && _fields[i].ctrl.text.trim().isEmpty,
            onSubmitted: (_) => i == _fields.length - 1 ? _save() : FocusScope.of(context).nextFocus(),
          ),
        ],
        if (_loginUrl != null && widget.part != null) ...[
          const SizedBox(height: 8),
          CardLink(label: 'Log in myself in the browser', icon: Icons.open_in_browser_rounded, onTap: _loginInBrowser),
        ],
      ],
      actions: [
        if (saved) CardButton(label: 'Cancel', onTap: () => setState(() => _editing = false)),
        CardButton(label: isLogin ? 'Login' : (saved ? 'Replace' : 'Save'), primary: true, busy: _saving, onTap: _save),
      ],
    );
  }
}
