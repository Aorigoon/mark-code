import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;
import '../../core/widgets/simple_sheet.dart' show showSimpleSheet;
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/secrets/secret_store.dart';
import '../shell/glass_search_bar.dart';
import 'media_providers.dart';

IconData _kindIcon(MediaKind k) => switch (k) {
  MediaKind.image => Icons.image_outlined,
  MediaKind.video => Icons.movie_outlined,
  MediaKind.voice => Icons.record_voice_over_outlined,
  MediaKind.footage => Icons.videocam_outlined,
  MediaKind.render => Icons.dns_outlined,
};

/// Settings > Media generation, in the Accounts page style: what is set up
/// on top, then every provider by kind with a Connect pill, filter chips, a
/// floating search bar and "+ Add" for a custom (OpenAI-compatible) URL.
class MediaGenerationScreen extends StatefulWidget {
  const MediaGenerationScreen({super.key});

  @override
  State<MediaGenerationScreen> createState() => _MediaGenerationScreenState();
}

class _MediaGenerationScreenState extends State<MediaGenerationScreen> {
  final _search = TextEditingController();
  MediaKind? _filter;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    MediaPrefs.instance.load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _match(MediaProvider p) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty ||
        p.name.toLowerCase().contains(q) ||
        p.about.toLowerCase().contains(q) ||
        p.kinds.any((k) => k.label.toLowerCase().contains(q)) ||
        p.models.any((m) => m.label.toLowerCase().contains(q));
  }

  void _open(MediaProvider p) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => MediaProviderScreen(provider: p)));

  /// What this provider is used for right now ("Images, Voice"), if anything.
  String _inUse(MediaProvider p) =>
      MediaKind.values.where((k) => MediaPrefs.instance.provider(k) == p.id).map((k) => k.label).join(', ');

  Widget _row(MediaProvider p, {required bool connected}) {
    final used = _inUse(p);
    return _Row(
      logo: _Logo(p),
      name: p.name,
      subtitle: connected
          ? (used.isNotEmpty ? 'In use for ${used.toLowerCase()}' : (p.needsKey ? 'Connected' : 'Free, no key'))
          : p.about,
      subtitleColor: connected ? AppColors.success : null,
      onTap: () => _open(p),
      trailing: connected
          ? Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary)
          : _Pill(
              label: p.needsKey ? 'Connect' : 'Use',
              onTap: () => p.needsKey ? showMediaKeySheet(context, p) : _open(p),
            ),
    );
  }

  Future<void> _add() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddCustomMediaScreen()));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([SecretStore.instance, MediaPrefs.instance]),
    builder: (context, _) {
      final all = [...MediaPrefs.instance.custom, ...kMediaProviders];
      bool kindOk(MediaProvider p) => _filter == null || p.kinds.contains(_filter);
      final shown = all.where((p) => _match(p) && kindOk(p)).toList();
      bool isSet(MediaProvider p) => (p.needsKey && p.connected) || _inUse(p).isNotEmpty || p.isCustom;
      final connected = shown.where(isSet).toList();
      final rest = shown.where((p) => !isSet(p)).toList();
      return MuiPage(
        title: 'Media generation',
        padding: const EdgeInsets.symmetric(horizontal: 16),
        bottomBar: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: GlassSearchBar(controller: _search, hint: 'Search providers'),
            ),
            SafeArea(
              top: false,
              left: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
                child: Tooltip(
                  message: 'Add a custom provider',
                  child: GlassPillButton(icon: Icons.add_rounded, label: 'Add', compact: true, onTap: _add),
                ),
              ),
            ),
          ],
        ),
        empty: shown.isEmpty
            ? EmptyHint(icon: Icons.search_off_rounded, text: 'No providers match "${_search.text.trim()}"')
            : null,
        children: [
          _Chips(value: _filter, onChanged: (k) => setState(() => _filter = k)),
          const SizedBox(height: 18),
          if (connected.isNotEmpty) ...[
            const _GroupLabel('Connected'),
            _Group(children: [for (final p in connected) _row(p, connected: true)]),
            const SizedBox(height: 14),
          ],
          for (final k in MediaKind.values)
            if ((_filter == null || _filter == k) && rest.any((p) => p.kinds.first == k)) ...[
              _GroupLabel(k.label),
              _Group(children: [for (final p in rest.where((p) => p.kinds.first == k)) _row(p, connected: false)]),
              const SizedBox(height: 14),
            ],
          const SizedBox(height: 8),
        ],
      );
    },
  );
}

const _allChips = <(MediaKind?, String)>[
  (null, 'All'),
  (MediaKind.image, 'Images'),
  (MediaKind.video, 'Video'),
  (MediaKind.voice, 'Voice'),
  (MediaKind.footage, 'Footage'),
  (MediaKind.render, 'Render'),
];

class _Chips extends StatelessWidget {
  final MediaKind? value;
  final ValueChanged<MediaKind?> onChanged;
  final List<(MediaKind?, String)> options;
  const _Chips({required this.value, required this.onChanged, this.options = _allChips});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(30)),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (final (k, l) in options)
            GestureDetector(
              onTap: () => onChanged(k),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: k == value ? AppColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Text(
                  l,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: k == value ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textTertiary),
    ),
  );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group({required this.children});

  @override
  Widget build(BuildContext context) => GlassCard(
    radius: 26,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: AppColors.ink.withValues(alpha: 0.06)),
          children[i],
        ],
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  final Widget logo;
  final String name;
  final String subtitle;
  final Color? subtitleColor;
  final Widget trailing;
  final VoidCallback? onTap;
  const _Row({
    required this.logo,
    required this.name,
    required this.subtitle,
    required this.trailing,
    this.subtitleColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: subtitleColor ?? AppColors.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _Pill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.08),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Container(
        height: 40,
        constraints: const BoxConstraints(minWidth: 92),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
        ),
      ),
    ),
  );
}

/// Add a provider by URL: any OpenAI-compatible API (images at
/// /images/generations, voices at /audio/speech), e.g. a self-hosted
/// server, OpenRouter-style gateways or a company's own endpoint.
class AddCustomMediaScreen extends StatefulWidget {
  const AddCustomMediaScreen({super.key});

  @override
  State<AddCustomMediaScreen> createState() => _AddCustomMediaScreenState();
}

class _AddCustomMediaScreenState extends State<AddCustomMediaScreen> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  MediaKind _kind = MediaKind.image;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await MediaPrefs.instance.addCustom(
        name: _name.text,
        kind: _kind,
        baseUrl: _url.text,
        model: _model.text,
        key: _key.text,
      );
      await MediaPrefs.instance.set(_kind, id, model: _model.text.trim().isEmpty ? null : _model.text.trim());
      final p = MediaPrefs.instance.custom.firstWhere((x) => x.id == id);
      nav.pop();
      nav.push(MaterialPageRoute(builder: (_) => MediaProviderScreen(provider: p, autoTest: true)));
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      t,
      style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
    ),
  );

  @override
  Widget build(BuildContext context) => MuiPage(
    title: 'Custom provider',
    actions: [
      GlassBarAction(
        label: _saving ? 'Saving…' : 'Save',
        onTap: () {
          if (!_saving) _save();
        },
      ),
    ],
    padding: const EdgeInsets.symmetric(horizontal: 20),
    children: [
      Text(
        'Any API that speaks the OpenAI format: pictures from /images/generations, voices from /audio/speech. '
        'Mark tests the key and the video engine can use it first.',
        style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary),
      ),
      const SizedBox(height: 22),
      _label('Makes'),
      _Chips2(value: _kind, onChanged: (k) => setState(() => _kind = k)),
      const SizedBox(height: 20),
      _label('Name'),
      TextField(
        controller: _name,
        decoration: const InputDecoration(hintText: 'e.g. My image server'),
      ),
      const SizedBox(height: 20),
      _label('Base URL'),
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(hintText: 'https://api.example.com/v1'),
      ),
      const SizedBox(height: 20),
      _label('Model'),
      TextField(
        controller: _model,
        decoration: const InputDecoration(hintText: 'e.g. flux-dev or tts-1'),
      ),
      const SizedBox(height: 20),
      _label('API key'),
      TextField(
        controller: _key,
        obscureText: true,
        decoration: const InputDecoration(hintText: 'Saved encrypted as a Secret'),
      ),
      if (_error != null) ...[
        const SizedBox(height: 16),
        Text(_error!, style: const TextStyle(color: AppColors.danger)),
      ],
      const SizedBox(height: 28),
    ],
  );
}

/// Image / Voice / Video picker for a custom provider.
class _Chips2 extends StatelessWidget {
  final MediaKind value;
  final ValueChanged<MediaKind> onChanged;
  const _Chips2({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => _Chips(
    value: value,
    options: const [(MediaKind.image, 'Images'), (MediaKind.voice, 'Voice'), (MediaKind.video, 'Video')],
    onChanged: (k) {
      if (k != null) onChanged(k);
    },
  );
}

/// Letter tile in the provider's colour (no third-party logos bundled).
class _Logo extends StatelessWidget {
  final MediaProvider p;
  const _Logo(this.p);

  static const _colors = {
    'cloudflare': Color(0xFFF38020),
    'google': Color(0xFF4285F4),
    'openai': Color(0xFF10A37F),
    'together': Color(0xFF0F6FFF),
    'fal': Color(0xFF7C3AED),
    'replicate': Color(0xFF3D3D3D),
    'stability': Color(0xFF8B5CF6),
    'pollinations': Color(0xFF22A06B),
    'elevenlabs': Color(0xFF111111),
    'edge': Color(0xFF0078D4),
    'deepgram': Color(0xFF13EF93),
    'runway': Color(0xFF1F1F1F),
    'luma': Color(0xFF5B5BD6),
    'pexels': Color(0xFF05A081),
    'pixabay': Color(0xFF2EC66D),
    'wikimedia': Color(0xFF3366CC),
  };

  static const _assets = {
    'cloudflare': 'assets/logos/cloudflare.png',
    'google': 'assets/logos/googlegemini.png',
    'openai': 'assets/logos/openai.png',
    'wikimedia': 'assets/logos/wikipedia.png',
  };

  @override
  Widget build(BuildContext context) {
    final asset = _assets[p.id];
    if (asset != null) {
      return Container(
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Image.asset(asset, fit: BoxFit.contain),
      );
    }
    final c = _colors[p.id] ?? AppColors.ink;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
      child: Text(
        p.name.characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}

/// One provider: its keys, a Test button, and which of its models the video
/// engine uses first.
class MediaProviderScreen extends StatefulWidget {
  final MediaProvider provider;
  final bool autoTest;
  const MediaProviderScreen({super.key, required this.provider, this.autoTest = false});

  @override
  State<MediaProviderScreen> createState() => _MediaProviderScreenState();
}

class _MediaProviderScreenState extends State<MediaProviderScreen> {
  KeyTest? _test;
  bool _testing = false;

  MediaProvider get p => widget.provider;

  @override
  void initState() {
    super.initState();
    if (widget.autoTest) WidgetsBinding.instance.addPostFrameCallback((_) => _runTest());
  }

  Future<void> _remove() async {
    final nav = Navigator.of(context);
    final pick = await showSimpleSheet(
      context,
      title: 'Remove ${p.name}?',
      rows: const ['Remove'],
      danger: const {'Remove'},
    );
    final ok = pick == 'Remove';
    if (ok != true) return;
    await MediaPrefs.instance.removeCustom(p);
    nav.pop();
  }

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _test = null;
    });
    final r = await testProvider(p);
    if (mounted) {
      setState(() {
        _testing = false;
        _test = r;
      });
    }
  }

  Future<void> _editKey(String name) async {
    final ok = await showMediaKeySheet(context, p, only: [name]);
    if (ok) _runTest();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([SecretStore.instance, MediaPrefs.instance]),
    builder: (context, _) {
      final prefs = MediaPrefs.instance;
      final t = _test;
      return MuiPage(
        title: p.name,
        actions: [
          if (p.isCustom)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GlassCircleButton(
                tooltip: 'Remove',
                onTap: _remove,
                child: Icon(Icons.delete_outline_rounded, size: 21, color: AppColors.textPrimary),
              ),
            ),
        ],
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          SolidCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Row(
                children: [
                  _Logo(p),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(p.about, style: TextStyle(fontSize: 14.5, height: 1.35, color: AppColors.textPrimary)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (p.needsKey) ...[
            const SheetLabel('Keys'),
            SheetCard(
              children: [
                for (final s in p.secrets)
                  SheetRow(
                    leading: const IconSquare(Icons.key_rounded, size: 40),
                    title: s,
                    subtitle: SecretStore.instance.has(s) ? 'Saved' : 'Not added',
                    trailing: Text(
                      SecretStore.instance.has(s) ? 'Change' : 'Add',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                    onTap: () => _editKey(s),
                  ),
                if (p.keyUrl.isNotEmpty)
                  SheetRow(
                    leading: const IconSquare(Icons.open_in_new_rounded, size: 40),
                    title: 'Get a key',
                    subtitle: Uri.parse(p.keyUrl).host,
                    trailing: const RowChevron(),
                    onTap: () => launchUrl(Uri.parse(p.keyUrl), mode: LaunchMode.externalApplication),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          SheetCard(
            children: [
              SheetRow(
                leading: IconSquare(
                  t == null
                      ? Icons.bolt_rounded
                      : (t.ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded),
                  size: 40,
                ),
                title: _testing ? 'Testing…' : 'Test connection',
                subtitle: t?.message ?? 'Checks the key without making anything or spending credit.',
                subtitleLines: 2,
                trailing: _testing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const RowChevron(),
                onTap: _testing ? null : _runTest,
              ),
            ],
          ),
          for (final k in p.kinds) ...[
            const SizedBox(height: 16),
            SheetLabel('Use for ${k.label.toLowerCase()}'),
            if (!p.engine.contains(k))
              SheetCard(
                children: [
                  SheetRow(
                    leading: IconSquare(_kindIcon(k), size: 40),
                    title: 'Key test only for now',
                    subtitle: 'Mark saves and tests this key. Videos will use it in a later update.',
                    subtitleLines: 2,
                  ),
                ],
              )
            else
              SheetCard(
                children: [
                  if (p.modelsFor(k).isEmpty)
                    _choice(k, null, p.name, prefs.provider(k) == p.id)
                  else
                    for (final m in p.modelsFor(k))
                      _choice(k, m, m.label, prefs.provider(k) == p.id && prefs.model(k) == m.id, note: m.note),
                ],
              ),
          ],
          const SizedBox(height: 24),
        ],
      );
    },
  );

  Widget _choice(MediaKind k, MediaModel? m, String title, bool selected, {String? note}) => SheetRow(
    leading: IconSquare(_kindIcon(k), size: 40),
    title: title,
    subtitle: note ?? (selected ? 'Mark uses this first' : 'Tap to use this first'),
    selected: selected,
    trailing: selected ? Icon(Icons.check_rounded, color: AppColors.textPrimary) : null,
    onTap: () {
      if (p.needsKey && !p.connected) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add the key first.')));
        return;
      }
      MediaPrefs.instance.set(k, p.id, model: m?.id);
    },
  );
}

/// Friendly label and hint for a secret name in the connect sheet.
(String, String) _keyText(String name) => switch (name) {
  'KAGGLE_API_TOKEN' => ('API token', 'KGAT_...'),
  'CLOUDFLARE_ACCOUNT_ID' => ('Account ID', '32 letters and numbers'),
  'CLOUDFLARE_API_TOKEN' => ('API token', 'Workers AI token'),
  _ => (
    name.replaceAll('_', ' ').toLowerCase().replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
    'Paste the key',
  ),
};

/// Bottom sheet to connect a media provider (like Accounts): logo, what it
/// does, one field per key, Connect = save + key test. Returns true when saved.
Future<bool> showMediaKeySheet(BuildContext context, MediaProvider p, {List<String>? only}) async {
  final ok = await showSmokedSheet<bool>(
    context,
    handle: false,
    builder: (_) => _MediaKeySheet(provider: p, names: only ?? p.secrets),
  );
  return ok ?? false;
}

class _MediaKeySheet extends StatefulWidget {
  final MediaProvider provider;
  final List<String> names;
  const _MediaKeySheet({required this.provider, required this.names});

  @override
  State<_MediaKeySheet> createState() => _MediaKeySheetState();
}

class _MediaKeySheetState extends State<_MediaKeySheet> {
  late final _ctl = {for (final n in widget.names) n: TextEditingController()};
  bool _hide = true;
  bool _busy = false;
  String? _error;
  bool _done = false;

  MediaProvider get p => widget.provider;

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect() async {
    for (final e in _ctl.entries) {
      if (e.value.text.trim().isEmpty) {
        setState(() => _error = 'Paste your ${_keyText(e.key).$1.toLowerCase()} first.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final nav = Navigator.of(context);
    for (final e in _ctl.entries) {
      await SecretStore.instance.save(e.key, e.value.text.trim());
    }
    final t = await testProvider(p);
    if (!mounted) return;
    if (!t.ok) {
      setState(() {
        _busy = false;
        _error = t.message;
      });
      return;
    }
    setState(() {
      _busy = false;
      _done = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (mounted) nav.pop(true);
  }

  Widget _field(String name) {
    final (label, hint) = _keyText(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
              ),
            ),
            if (p.keyUrl.isNotEmpty && name == widget.names.first)
              GestureDetector(
                onTap: () => launchUrl(Uri.parse(p.keyUrl), mode: LaunchMode.externalApplication),
                child: Text('get one', style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          height: 52,
          padding: const EdgeInsets.only(left: 16, right: 4),
          decoration: BoxDecoration(
            color: SheetLook.card(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _error != null ? AppColors.danger.withValues(alpha: 0.6) : AppColors.ink.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctl[name],
                  obscureText: _hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofocus: name == widget.names.first,
                  onSubmitted: (_) => _connect(),
                  style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: hint,
                    hintStyle: TextStyle(color: AppColors.textTertiary, fontFamily: kAppFontFamily),
                  ),
                ),
              ),
              if (name == widget.names.first)
                IconButton(
                  icon: Icon(
                    _hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: 20,
                    color: AppColors.textTertiary,
                  ),
                  onPressed: () => setState(() => _hide = !_hide),
                )
              else
                const SizedBox(width: 12),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 26, 22, 18 + safe),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(child: Transform.scale(scale: 1.5, child: _Logo(p))),
            const SizedBox(height: 22),
            Text(
              p.name,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              p.about,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.5, height: 1.35, color: AppColors.textSecondary),
            ),
            for (final n in widget.names) _field(n),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 13, color: AppColors.textTertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Stored encrypted on this phone. Never shown in chat.',
                    style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(fontSize: 13.5, color: AppColors.danger)),
            ],
            const SizedBox(height: 22),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _done ? AppColors.success : AppColors.accent,
                  foregroundColor: _done ? Colors.white : AppColors.onAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                ),
                onPressed: _busy || _done ? null : _connect,
                child: _busy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent),
                      )
                    : Text(
                        _done ? 'Connected' : 'Connect',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
