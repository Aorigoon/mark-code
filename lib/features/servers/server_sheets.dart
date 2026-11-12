import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;
import 'server_service.dart';
import 'server_store.dart';
import 'servers_screen.dart' show ServerAvatar;

Future<void> showAddServerSheet(BuildContext context) =>
    showSmokedSheet<void>(context, builder: (_) => const _AddServerSheet());

Future<void> showServerSheet(BuildContext context, ServerInfo server) =>
    showSmokedSheet<void>(context, builder: (_) => _ServerSheet(server: server));

// ------------------------------------------------------------------ shared

Widget _field(
  TextEditingController c,
  String label,
  String hint, {
  bool mono = false,
  bool secret = false,
  int lines = 1,
  TextInputType? keyboard,
  Widget? trailing,
}) =>
    Builder(builder: (context) => Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: SheetLook.card(context),
        border: Border.all(color: SheetLook.hairline(), width: 0.7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                TextField(
                  controller: c,
                  obscureText: secret,
                  minLines: lines,
                  maxLines: lines,
                  autocorrect: false,
                  enableSuggestions: !secret,
                  keyboardType: keyboard,
                  style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: mono ? 'monospace' : null),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.only(top: 4),
                    hintText: hint,
                    hintStyle: TextStyle(color: AppColors.textTertiary),
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    ));

Widget _primary(String label, VoidCallback? onTap, {bool busy = false}) => SizedBox(
      height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.onAccent,
          disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        ),
        onPressed: busy ? null : onTap,
        child: busy
            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent))
            : Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    );

// ------------------------------------------------------------------ add

class _AddServerSheet extends StatefulWidget {
  const _AddServerSheet();

  @override
  State<_AddServerSheet> createState() => _AddServerSheetState();
}

class _AddServerSheetState extends State<_AddServerSheet> {
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController(text: 'root');
  final _secret = TextEditingController();
  bool _useKey = false;
  bool _show = false;
  bool _busy = false;
  String? _step;
  String? _error;
  ServerInfo? _done;

  @override
  void dispose() {
    for (final c in [_name, _host, _port, _user, _secret]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect() async {
    final host = _host.text.trim();
    if (host.isEmpty) return setState(() => _error = 'Enter the server\'s IP address.');
    if (_secret.text.trim().isEmpty) {
      return setState(() => _error = _useKey ? 'Paste your private key.' : 'Enter the password.');
    }
    final store = ServerStore.instance;
    await store.load();
    final name = _name.text.trim().isEmpty ? host : _name.text.trim();
    final server = ServerInfo(
      id: store.newId(name),
      name: name,
      host: host,
      port: int.tryParse(_port.text.trim()) ?? 22,
      user: _user.text.trim().isEmpty ? 'root' : _user.text.trim(),
      added: DateTime.now(),
    );
    setState(() {
      _busy = true;
      _error = null;
      _step = 'Connecting';
    });
    try {
      final done = await ServerService.connect(
        server,
        password: _useKey ? null : _secret.text,
        privateKey: _useKey ? _secret.text : null,
        onStep: (s) {
          if (mounted) setState(() => _step = s);
        },
      );
      _secret.clear();
      if (mounted) setState(() => _done = done);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 6, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: done != null ? _success(done) : _form(),
        ),
      ),
    );
  }

  Widget _header(String title, String sub) => Column(
        children: [
          const SizedBox(height: 8),
          Text(title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary)),
          const SizedBox(height: 18),
        ],
      );

  Widget _form() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header('Add a server', 'Any Linux VPS. Your password is used once to add the app\'s key, then forgotten.'),
          _field(_name, 'Name', 'e.g. Contabo build box'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(flex: 3, child: _field(_host, 'IP address', '185.20.1.5', mono: true, keyboard: TextInputType.url)),
              const SizedBox(width: 10),
              Expanded(child: _field(_port, 'Port', '22', mono: true, keyboard: TextInputType.number)),
            ],
          ),
          const SizedBox(height: 10),
          _field(_user, 'Username', 'root', mono: true),
          const SizedBox(height: 14),
          _segmented(),
          const SizedBox(height: 10),
          _field(
            _secret,
            _useKey ? 'Private key' : 'Password',
            _useKey ? '-----BEGIN OPENSSH PRIVATE KEY-----' : '••••••••',
            mono: true,
            secret: !_useKey && !_show,
            lines: _useKey ? 4 : 1,
            trailing: _useKey
                ? null
                : IconButton(
                    icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 20, color: AppColors.textTertiary),
                    onPressed: () => setState(() => _show = !_show),
                  ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, size: 18, color: AppColors.danger),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: TextStyle(color: AppColors.danger, fontSize: 13.5, height: 1.35))),
                ],
              ),
            ),
          if (_busy && _step != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.textSecondary),
                  ),
                  const SizedBox(width: 10),
                  Text('$_step…', style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                ],
              ),
            ),
          const SizedBox(height: 18),
          _primary('Connect', _connect, busy: _busy),
        ],
      );

  Widget _segmented() => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(22)),
        child: Row(
          children: [
            for (final (v, l) in const [(false, 'Password'), (true, 'SSH key')])
              Expanded(
                child: GestureDetector(
                  onTap: _busy ? null : () => setState(() => _useKey = v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _useKey == v ? AppColors.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      l,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _useKey == v ? AppColors.onAccent : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _success(ServerInfo s) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, size: 34, color: AppColors.success),
            ),
          ),
          const SizedBox(height: 14),
          _header('${s.name} is connected', 'Mark can now run commands, build and deploy on this server.'),
          _FactsGrid(server: s),
          const SizedBox(height: 18),
          _primary('Done', () => Navigator.of(context).maybePop()),
        ],
      );
}

class _FactsGrid extends StatelessWidget {
  final ServerInfo server;
  const _FactsGrid({required this.server});

  @override
  Widget build(BuildContext context) {
    final facts = <(IconData, String, String?)>[
      (Icons.terminal_rounded, 'System', server.os),
      (Icons.memory_rounded, 'CPU', server.cpu),
      (Icons.speed_rounded, 'RAM', server.ram),
      (Icons.storage_rounded, 'Disk', server.disk),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final f in facts)
              Container(
                width: w,
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                decoration: BoxDecoration(
                  color: SheetLook.card(context),
                  border: Border.all(color: SheetLook.hairline(), width: 0.7),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(f.$1, size: 18, color: AppColors.textTertiary),
                    const SizedBox(height: 8),
                    Text(f.$2, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                    const SizedBox(height: 2),
                    Text(
                      f.$3 ?? '—',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ details

class _ServerSheet extends StatefulWidget {
  final ServerInfo server;
  const _ServerSheet({required this.server});

  @override
  State<_ServerSheet> createState() => _ServerSheetState();
}

class _ServerSheetState extends State<_ServerSheet> {
  late ServerInfo _s = widget.server;
  final _cmd = TextEditingController();
  final _out = <String>[];
  bool _checking = false;
  bool _running = false;

  @override
  void dispose() {
    _cmd.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final s = await ServerService.check(_s);
    if (mounted) {
      setState(() {
        _s = s;
        _checking = false;
      });
    }
  }

  Future<void> _run() async {
    final cmd = _cmd.text.trim();
    if (cmd.isEmpty || _running) return;
    setState(() {
      _running = true;
      _out
        ..clear()
        ..add('\$ $cmd');
    });
    final r = await ServerService.run(_s, cmd, onLine: (l) {
      if (mounted) setState(() => _out.add(l));
    });
    if (mounted) {
      setState(() {
        _running = false;
        if (!r.ok) _out.add('exit ${r.exitCode}');
      });
    }
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${_s.name}?'),
        content: const Text('Mark will stop using this server. Nothing on the server is deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    await ServerStore.instance.remove(_s.id);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 6, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ServerAvatar(server: _s, size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onLongPress: () => Clipboard.setData(ClipboardData(text: _s.host)),
                        child: Text(
                          '${_s.address} · ${_s.connected ? 'Connected' : 'Not reachable'}',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: _s.connected ? AppColors.success : AppColors.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Check connection',
                  onPressed: _checking ? null : _check,
                  icon: _checking
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.refresh_rounded, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _FactsGrid(server: _s),
            const SizedBox(height: 18),
            Text('Run a command', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.textTertiary)),
            const SizedBox(height: 8),
            _field(
              _cmd,
              'On ${_s.name}',
              'uptime',
              mono: true,
              trailing: IconButton(
                onPressed: _running ? null : _run,
                icon: _running
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.arrow_upward_rounded, color: AppColors.textPrimary),
              ),
            ),
            if (_out.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: AppColors.light ? 0.85 : 0.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: SelectableText(
                    _out.join('\n'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.4, color: Color(0xFFE6E6E6)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'In any chat you can say "build this on ${_s.name}". Mark uses ssh ${_s.alias}.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 14),
            TextButton.icon(
              onPressed: _remove,
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Remove server'),
            ),
          ],
        ),
      ),
    );
  }
}
