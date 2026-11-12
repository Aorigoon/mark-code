import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand_logos.dart';
import '../../core/widgets/sheet_ui.dart';
import '../mcp/mcp_service.dart';
import 'account_connect_sheet.dart';
import 'connector_registry.dart';
import 'connectors_screen.dart';
import 'custom_accounts.dart';
import '../../services/secrets/secret_store.dart';
import 'sheet_accounts.dart';

Future<void> showConnectorSheet(BuildContext context) =>
    showMuiSheet<void>(context, maxHeightFactor: 0.7, builder: (_) => const ConnectorSheet());

/// Input-box connector sheet: quick on/off for connectors and MCP servers.
class ConnectorSheet extends StatefulWidget {
  /// Pre-filled states (used by screenshot tests; skips live checks).
  final Map<String, ConnectorState>? initialStates;
  final List<McpEntry>? initialMcp;

  const ConnectorSheet({super.key, this.initialStates, this.initialMcp});

  @override
  State<ConnectorSheet> createState() => _ConnectorSheetState();
}

class _ConnectorSheetState extends State<ConnectorSheet> {
  List<String> _quick = SheetAccounts.ids.value;
  static final _catalog = {for (final c in ConnectorRegistry.all) c.id};
  late final Map<String, ConnectorState> _state = {...?widget.initialStates};
  List<McpEntry> _mcp = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initialStates == null) {
      SheetAccounts.load().then((v) {
        if (!mounted) return;
        setState(() => _quick = v);
        _refresh();
      });
    }
    if (widget.initialMcp != null) _mcp = widget.initialMcp!;
    CustomAccountStore.instance.addListener(_changed);
    CustomAccountStore.instance.load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CustomAccountStore.instance.removeListener(_changed);
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      for (final id in _quick)
        ConnectorRegistry.check(id).then((s) {
          if (mounted) setState(() => _state[id] = s);
        }),
      McpService.list()
          .then((l) {
            if (mounted) setState(() => _mcp = l.where((e) => !_catalog.contains(e.name) && e.config != null).toList());
          })
          .catchError((_) {}),
    ]);
  }

  /// The switch flips at once; pausing or resuming runs quietly after it.
  Future<void> _toggle(String id, bool v) async {
    final cur = _state[id];
    if (!v) {
      setState(() => _state[id] = ConnectorState.paused);
      ConnectorRegistry.pause(id).catchError((_) {});
      return;
    }
    if (cur == ConnectorState.paused) {
      setState(() => _state[id] = ConnectorState.connected);
      ConnectorRegistry.resume(id).catchError((_) {});
      return;
    }
    try {
      await ConnectorRegistry.toggle(context, id, true);
    } catch (_) {}
    final s = await ConnectorRegistry.check(id);
    if (mounted) setState(() => _state[id] = s);
  }

  Future<void> _toggleMcp(McpEntry e, bool v) async {
    try {
      await McpService.setEnabled(e.name, v);
      final l = await McpService.list();
      if (mounted) setState(() => _mcp = l.where((x) => !_catalog.contains(x.name) && x.config != null).toList());
    } catch (_) {}
  }

  void _openPage(Widget page) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final infos = {for (final c in ConnectorRegistry.all) c.id: c};
    return SheetScrollView(
      title: 'Accounts',
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetCard(
            children: [
              SheetRow(
                leading: const Icon(Icons.account_circle_outlined, size: 23),
                title: 'All accounts',
                trailing: const RowChevron(),
                onTap: () => _openPage(const ConnectorsScreen()),
              ),
              SheetRow(
                leading: const Icon(Icons.tune_rounded, size: 23),
                title: 'Manage accounts',
                trailing: const RowChevron(),
                onTap: () => _openPage(const ManageSheetAccountsScreen()),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SheetCard(
            children: [
              for (final id in _quick.where(infos.containsKey))
                _row(
                  logo: AccountLogo(info: infos[id]!, size: 28),
                  name: infos[id]!.name,
                  state: _state[id] ?? ConnectorState.checking,
                  onChanged: (v) => _toggle(id, v),
                  onOpen: () => _toggle(id, true),
                ),
              for (final a in CustomAccountStore.instance.accounts)
                if (SheetAccounts.shows(SheetAccounts.accountKey(a.id)))
                  SheetRow(
                    leading: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(child: CustomAccountLogo(account: a, size: 28)),
                    ),
                    title: a.name,
                    trailing: a.envVars.every(SecretStore.instance.has)
                        ? Text('Connected', style: TextStyle(fontSize: 15, color: AppColors.success))
                        : Text('Add key', style: TextStyle(fontSize: 16, color: AppColors.textTertiary)),
                    onTap: () => _openPage(const ConnectorsScreen()),
                  ),
              for (final e in _mcp.where((m) => SheetAccounts.shows(SheetAccounts.mcpKey(m.name))))
                _row(
                  logo: Icon(Icons.dns_outlined, size: 24, color: AppColors.textSecondary),
                  name: e.name,
                  state: e.enabled ? ConnectorState.connected : ConnectorState.disconnected,
                  onChanged: (v) => _toggleMcp(e, v),
                  onOpen: () => _toggleMcp(e, !e.enabled),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row({
    required Widget logo,
    required String name,
    required ConnectorState state,
    required ValueChanged<bool> onChanged,
    required VoidCallback onOpen,
  }) {
    final Widget trailing;
    if (state == ConnectorState.checking) {
      trailing = const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (state == ConnectorState.builtIn) {
      trailing = Text('Built in', style: TextStyle(fontSize: 15, color: AppColors.success));
    } else if (state == ConnectorState.connected || state == ConnectorState.paused) {
      trailing = Switch(value: state == ConnectorState.connected, onChanged: onChanged);
    } else {
      trailing = Text('Connect', style: TextStyle(fontSize: 16, color: AppColors.textTertiary));
    }
    return SheetRow(
      leading: SizedBox(width: 28, height: 28, child: Center(child: logo)),
      title: name,
      trailing: trailing,
      onTap: state == ConnectorState.connected || state == ConnectorState.paused || state == ConnectorState.builtIn
          ? null
          : onOpen,
    );
  }
}

/// Full page for one connector: what it does and a Connect button.
class ConnectorDetailScreen extends StatefulWidget {
  final ConnectorInfo info;
  const ConnectorDetailScreen({super.key, required this.info});

  @override
  State<ConnectorDetailScreen> createState() => _ConnectorDetailScreenState();
}

class _ConnectorDetailScreenState extends State<ConnectorDetailScreen> {
  ConnectorState _state = ConnectorState.checking;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final s = await ConnectorRegistry.check(widget.info.id);
    if (mounted) setState(() => _state = s);
  }

  Future<void> _set(bool v) async {
    setState(() => _state = ConnectorState.checking);
    try {
      await ConnectorRegistry.toggle(context, widget.info.id, v);
    } catch (_) {}
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.info;
    final connected = _state == ConnectorState.connected;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          Container(
            width: 76,
            height: 76,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(24)),
            child: LetterLogo(i.name, size: 42, asset: brandLogo(i.id)),
          ),
          const SizedBox(height: 20),
          Text(i.name, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
          const SizedBox(height: 8),
          Text(i.description, style: TextStyle(fontSize: 16, height: 1.45, color: AppColors.textSecondary)),
          const SizedBox(height: 28),
          SizedBox(
            height: 52,
            child: _state == ConnectorState.builtIn
                ? Center(child: Text('Built in, always on', style: TextStyle(fontSize: 16, color: AppColors.success)))
                : _state == ConnectorState.checking
                ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                : connected
                ? OutlinedButton(onPressed: () => _set(false), child: const Text('Disconnect'))
                : FilledButton(onPressed: () => _set(true), child: const Text('Connect')),
          ),
          const SizedBox(height: 16),
          Text(
            connected || _state == ConnectorState.builtIn
                ? 'Mark can use ${i.name} in your chats.'
                : 'You will be asked for an API key or token.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }
}
