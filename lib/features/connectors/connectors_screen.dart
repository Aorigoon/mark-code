import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../mcp/add_mcp_sheet.dart';
import '../../core/widgets/sheet_ui.dart';
import '../mcp/mcp_service.dart';
import '../preview/preview_screen.dart';
import '../secrets/secret_card.dart';
import '../../services/secrets/secret_store.dart';
import '../shell/glass_search_bar.dart';
import '../../core/widgets/settings_ui.dart';
import 'account_connect_sheet.dart';
import 'connector_registry.dart';
import 'custom_accounts.dart';

/// Connectors page: what is connected sits on top, then every connector with
/// its logo and a Connect pill, filter chips, and a floating search bar.
class ConnectorsScreen extends StatefulWidget {
  const ConnectorsScreen({super.key});

  @override
  State<ConnectorsScreen> createState() => _ConnectorsScreenState();
}

enum _Filter { all, apps, mcp }

class _ConnectorsScreenState extends State<ConnectorsScreen> {
  final Map<String, ConnectorState> _state = {for (final c in ConnectorRegistry.all) c.id: ConnectorState.checking};
  final Set<String> _busy = {};
  List<McpEntry> _mcp = const [];
  _Filter _filter = _Filter.all;
  final _search = TextEditingController();

  static final _builtInMcp = {for (final c in ConnectorRegistry.all) c.id, 'github'};

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    CustomAccountStore.instance.addListener(_onCustom);
    SecretStore.instance.addListener(_onCustom);
    CustomAccountStore.instance.load();
    _refresh();
  }

  void _onCustom() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CustomAccountStore.instance.removeListener(_onCustom);
    SecretStore.instance.removeListener(_onCustom);
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      ...ConnectorRegistry.all.map((c) async {
        final s = await ConnectorRegistry.check(c.id);
        if (mounted) setState(() => _state[c.id] = s);
      }),
      () async {
        try {
          final l = await McpService.list();
          if (mounted) setState(() => _mcp = l.where((e) => !_builtInMcp.contains(e.name)).toList());
        } catch (_) {}
      }(),
    ]);
  }

  Future<void> _toggle(ConnectorInfo c, bool connect) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy.add(c.id));
    try {
      await ConnectorRegistry.toggle(context, c.id, connect);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
    final s = await ConnectorRegistry.check(c.id);
    if (mounted) {
      setState(() {
        _state[c.id] = s;
        _busy.remove(c.id);
      });
    }
  }

  /// A custom MCP server: its address, on/off and Remove, in a sheet.
  Future<void> _openMcp(McpEntry m) async {
    final cfg = m.config ?? const {};
    final where = (cfg['url'] ?? (cfg['command'] is List ? (cfg['command'] as List).join(' ') : cfg['command']) ?? '')
        .toString();
    await showMuiSheet<void>(
      context,
      builder: (ctx) {
        var on = m.enabled;
        return StatefulBuilder(
          builder: (ctx, set) => SheetScrollView(
            title: m.name,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetCard(
                  children: [
                    if (where.isNotEmpty) SheetRow(leading: const Icon(Icons.link_rounded, size: 22), title: where),
                    SheetRow(
                      leading: const Icon(Icons.power_settings_new_rounded, size: 22),
                      title: 'Turned on',
                      trailing: Switch(
                        value: on,
                        onChanged: (v) {
                          set(() => on = v);
                          McpService.setEnabled(m.name, v).then((_) => _refresh()).catchError((_) {});
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SheetCard(
                  children: [
                    SheetRow(
                      leading: Icon(Icons.delete_outline_rounded, size: 22, color: AppColors.danger),
                      title: 'Remove server',
                      onTap: () async {
                        Navigator.pop(ctx);
                        await McpService.remove(m.name);
                        _refresh();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    _refresh();
  }

  /// A custom app account (added from a Secret box): its env var names
  /// (never the values), Update key and Remove.
  Future<void> _openCustom(CustomAccount a) async {
    await showMuiSheet<void>(
      context,
      maxHeightFactor: 0.7,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 14),
              child: Row(
                children: [
                  CustomAccountLogo(account: a, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.name,
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        if (a.domain.isNotEmpty)
                          Text(a.domain, style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SheetLabel('Environment variables'),
            SheetCard(
              children: [
                for (final v in a.envVars)
                  SheetRow(
                    leading: const Icon(Icons.key_outlined, size: 22),
                    title: '\$$v',
                    subtitle: SecretStore.instance.has(v) ? 'Saved on this phone' : 'Not saved',
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SheetCard(
              children: [
                SheetRow(
                  leading: const Icon(Icons.refresh_rounded, size: 22),
                  title: 'Update key',
                  onTap: () {
                    Navigator.pop(ctx);
                    _updateKey(a);
                  },
                ),
                SheetRow(
                  leading: Icon(Icons.delete_outline_rounded, size: 22, color: AppColors.danger),
                  title: 'Remove',
                  onTap: () async {
                    Navigator.pop(ctx);
                    await CustomAccountStore.instance.remove(a);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Secure entry for the same env vars, in the Secret box style.
  Future<void> _updateKey(CustomAccount a) => showMuiSheet<void>(
    context,
    maxHeightFactor: 0.8,
    builder: (ctx) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: SecretRequestCard(
        names: a.envVars,
        label: '${a.name} key',
        startOpen: true,
        onSaved: () => Navigator.of(ctx).maybePop(),
      ),
    ),
  );

  bool _match(String name, String desc) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty || name.toLowerCase().contains(q) || desc.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final connected = [
      for (final c in ConnectorRegistry.all)
        if (_state[c.id] == ConnectorState.connected && _match(c.name, c.description)) c,
    ];
    final showApps = _filter != _Filter.mcp;
    final showMcp = _filter != _Filter.apps;
    final connectedShown = connected.where((c) => c.kind == AccountKind.mcp ? showMcp : showApps).toList();
    final custom = [
      for (final m in _mcp)
        if (_match(m.name, 'mcp')) m,
    ];
    bool shown(ConnectorInfo c) => c.kind == AccountKind.mcp ? showMcp : showApps;
    final customApps = [
      if (showApps)
        for (final a in CustomAccountStore.instance.accounts)
          if (_match(a.name, a.domain)) a,
    ];
    final apps = [
      for (final c in ConnectorRegistry.all)
        if (_state[c.id] != ConnectorState.connected && _match(c.name, c.description) && shown(c)) c,
    ];

    Widget unconnectedRow(ConnectorInfo c) => _Row(
      logo: AccountLogo(info: c),
      name: c.name,
      subtitle: c.description,
      trailing: switch (_state[c.id]!) {
        ConnectorState.checking => const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        ConnectorState.builtIn => _Pill(
          label: 'Open',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PreviewScreen(
                  initialUrl: c.id == 'wikipedia' ? 'https://www.wikipedia.org' : 'https://duckduckgo.com'),
            ),
          ),
        ),
        ConnectorState.paused => _Pill(
          label: 'Turn on',
          busy: _busy.contains(c.id),
          onTap: () async {
            setState(() => _busy.add(c.id));
            await ConnectorRegistry.resume(c.id);
            final st = await ConnectorRegistry.check(c.id);
            if (mounted) {
              setState(() {
                _busy.remove(c.id);
                _state[c.id] = st;
              });
            }
          },
        ),
        _ => _Pill(label: 'Connect', busy: _busy.contains(c.id), onTap: () => _toggle(c, true)),
      },
    );

    Future<void> addMcp() async {
      if (await showAddMcpSheet(context) == true) _refresh();
    }

    return MuiPage(
      title: 'Accounts',
      onRefresh: _refresh,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      // Search (~80%) and a separate "+ Add" pill (custom MCP server), like Skills.
      bottomBar: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: GlassSearchBar(controller: _search, hint: 'Search accounts'),
          ),
          SafeArea(
            top: false,
            left: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
              child: Tooltip(
                message: 'Add a custom MCP server',
                child: GlassPillButton(icon: Icons.add_rounded, label: 'Add', compact: true, onTap: addMcp),
              ),
            ),
          ),
        ],
      ),
      children: [
        _Chips(value: _filter, onChanged: (f) => setState(() => _filter = f)),
        const SizedBox(height: 18),
        if (connectedShown.isNotEmpty || customApps.isNotEmpty || (showMcp && custom.isNotEmpty)) ...[
          if (_filter == _Filter.all) const _GroupLabel('Connected'),
          _Group(
            children: [
              for (final c in connectedShown)
                _Row(
                  logo: AccountLogo(info: c),
                  name: c.name,
                  subtitle: 'Connected',
                  subtitleColor: AppColors.success,
                  // Tap: the same connect sheet again, to put in a new key
                  // (a key that hit its limit, or a better plan's key).
                  onTap: c.needsKey ? () => _toggle(c, true) : null,
                  trailing: _RoundAction(
                    icon: Icons.delete_outline_rounded,
                    busy: _busy.contains(c.id),
                    onTap: () => _toggle(c, false),
                  ),
                ),
              for (final a in customApps)
                _Row(
                  logo: CustomAccountLogo(account: a),
                  name: a.name,
                  subtitle: a.envVars.every(SecretStore.instance.has) ? 'Connected' : 'Key missing',
                  subtitleColor: a.envVars.every(SecretStore.instance.has) ? AppColors.success : null,
                  onTap: () => _openCustom(a),
                  trailing: _RoundAction(
                    icon: Icons.delete_outline_rounded,
                    onTap: () => CustomAccountStore.instance.remove(a),
                  ),
                ),
              if (showMcp)
                for (final m in custom)
                  _Row(
                    logo: _Logo.letter(m.name),
                    name: m.name,
                    subtitle: 'Custom MCP · ${m.statusLabel}',
                    onTap: () => _openMcp(m),
                    trailing: Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
                  ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (_filter == _Filter.all) ...[
          if (apps.any((c) => c.kind != AccountKind.mcp)) ...[
            const _GroupLabel('Apps'),
            _Group(
              children: [
                for (final c in apps)
                  if (c.kind != AccountKind.mcp) unconnectedRow(c),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (apps.any((c) => c.kind == AccountKind.mcp)) ...[
            const _GroupLabel('MCP servers'),
            _Group(
              children: [
                for (final c in apps)
                  if (c.kind == AccountKind.mcp) unconnectedRow(c),
              ],
            ),
          ],
        ] else if (apps.isNotEmpty)
          _Group(children: [for (final c in apps) unconnectedRow(c)]),
      ],
    );
  }
}

class _Chips extends StatelessWidget {
  final _Filter value;
  final ValueChanged<_Filter> onChanged;
  const _Chips({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(30)),
    child: Row(
      children: [
        for (final (f, l) in const [(_Filter.all, 'All'), (_Filter.apps, 'Apps'), (_Filter.mcp, 'MCP servers')])
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(f),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: f == value ? AppColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Text(
                  l,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: f == value ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Small grey heading over a group on the "All" tab.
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

class _Logo extends StatelessWidget {
  final IconData? icon;
  final Color? color;
  final String? letter;
  const _Logo._({this.icon, this.color, this.letter});
  const _Logo.letter(String name) : this._(letter: name);

  @override
  Widget build(BuildContext context) {
    const size = 42.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: (color ?? AppColors.ink).withValues(alpha: color == null ? 0.08 : 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: letter != null
          ? Text(
              letter!.isEmpty ? '?' : letter![0].toUpperCase(),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            )
          : Icon(icon, size: 22, color: color ?? AppColors.textPrimary),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool busy;
  const _Pill({required this.label, required this.onTap, this.busy = false});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.08),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: busy ? null : onTap,
      child: Container(
        height: 40,
        constraints: const BoxConstraints(minWidth: 92),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.center,
        child: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(
                label,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
              ),
      ),
    ),
  );
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool busy;
  const _RoundAction({required this.icon, required this.onTap, this.busy = false});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.08),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: busy ? null : onTap,
      child: SizedBox(
        width: 64,
        height: 40,
        child: Center(
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon, size: 21, color: AppColors.textSecondary),
        ),
      ),
    ),
  );
}

/// Logo of a custom account: the downloaded favicon, or a monochrome letter
/// avatar when there is none.
class CustomAccountLogo extends StatelessWidget {
  final CustomAccount account;
  final double size;
  const CustomAccountLogo({super.key, required this.account, this.size = 42});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(size * 0.28);
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), borderRadius: r),
      child: Text(
        account.name.isEmpty ? '?' : account.name[0].toUpperCase(),
        style: TextStyle(fontSize: size * 0.43, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
      ),
    );
    final path = account.logoPath;
    if (path == null) return letter;
    // Favicons are small; sit them on a light tile so dark logos stay visible.
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: r),
      child: Image.file(
        File(path),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => letter,
      ),
    );
  }
}

/// Screenshot tests only: the Connected group with a key account and a
/// custom app account, as the Accounts page draws them.
@visibleForTesting
Widget debugConnectedGroup() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const _GroupLabel('Connected'),
    _Group(
      children: [
        _Row(
          logo: AccountLogo(info: ConnectorRegistry.byId('context7')!),
          name: 'Context7',
          subtitle: 'Connected',
          subtitleColor: AppColors.success,
          onTap: () {},
          trailing: _RoundAction(icon: Icons.delete_outline_rounded, onTap: () {}),
        ),
        _Row(
          logo: _Logo.letter('Gmail'),
          name: 'Gmail',
          subtitle: 'Connected',
          subtitleColor: AppColors.success,
          onTap: () {},
          trailing: _RoundAction(icon: Icons.delete_outline_rounded, onTap: () {}),
        ),
      ],
    ),
  ],
);
