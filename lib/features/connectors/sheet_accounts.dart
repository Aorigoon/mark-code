import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/secrets/secret_store.dart';
import '../mcp/mcp_service.dart';
import '../shell/glass_search_bar.dart';
import 'account_connect_sheet.dart';
import 'connector_registry.dart';
import 'connectors_screen.dart' show CustomAccountLogo;
import 'custom_accounts.dart';

/// Which accounts show in the composer's Accounts sheet.
///
/// Catalog accounts are opt-in ([ids], in order). Your own items, custom MCP
/// servers (`mcp:<name>`) and accounts added with a key (`acct:<id>`), show
/// by default, so anything you or the AI adds appears in the sheet at once;
/// switching one off puts it in [hidden].
class SheetAccounts {
  SheetAccounts._();
  static const _k = 'mui.sheetAccounts';
  static const _kHidden = 'mui.sheetAccounts.hidden';
  static const defaults = ['github', 'cloudflare', 'supabase', 'context7', 'exa'];
  static final ids = ValueNotifier<List<String>>(List.of(defaults));
  static final hidden = ValueNotifier<Set<String>>(<String>{});
  static bool _loaded = false;

  static String mcpKey(String name) => 'mcp:$name';
  static String accountKey(String id) => 'acct:$id';

  static bool shows(String key) => !hidden.value.contains(key);

  static Future<List<String>> load() async {
    if (_loaded) return ids.value;
    final p = await SharedPreferences.getInstance();
    final known = {for (final c in ConnectorRegistry.all) c.id};
    final saved = p.getStringList(_k);
    if (saved != null) ids.value = saved.where(known.contains).toList();
    hidden.value = (p.getStringList(_kHidden) ?? const []).toSet();
    _loaded = true;
    return ids.value;
  }

  static Future<void> set(List<String> next) async {
    ids.value = List.of(next);
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_k, next);
  }

  static Future<void> setShown(String key, bool on) async {
    final next = Set.of(hidden.value);
    on ? next.remove(key) : next.add(key);
    hidden.value = next;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kHidden, next.toList());
  }
}

/// Settings page: which accounts appear in the message box's Accounts sheet.
/// Same page style as Providers (large title that moves into the bar on
/// scroll, app background) with a search bar at the bottom.
class ManageSheetAccountsScreen extends StatefulWidget {
  const ManageSheetAccountsScreen({super.key});
  @override
  State<ManageSheetAccountsScreen> createState() => _ManageSheetAccountsScreenState();
}

class _ManageSheetAccountsScreenState extends State<ManageSheetAccountsScreen> {
  static final _catalog = {for (final c in ConnectorRegistry.all) c.id, 'github'};
  List<String> _sel = List.of(SheetAccounts.ids.value);
  List<McpEntry> _mcp = const [];
  final _search = TextEditingController();
  String _q = '';

  @override
  void initState() {
    super.initState();
    SheetAccounts.load().then((v) {
      if (mounted) setState(() => _sel = List.of(v));
    });
    CustomAccountStore.instance.addListener(_changed);
    SheetAccounts.hidden.addListener(_changed);
    CustomAccountStore.instance.load();
    McpService.list()
        .then((l) {
          if (mounted) setState(() => _mcp = l.where((e) => !_catalog.contains(e.name) && e.config != null).toList());
        })
        .catchError((_) {});
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    CustomAccountStore.instance.removeListener(_changed);
    SheetAccounts.hidden.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  void _flip(String id, bool on) {
    setState(() => on ? (_sel.contains(id) ? null : _sel.add(id)) : _sel.remove(id));
    SheetAccounts.set(_sel);
  }

  bool _match(String name) => _q.isEmpty || name.toLowerCase().contains(_q);

  Widget _logoBox(Widget child) => SizedBox(width: 30, height: 30, child: Center(child: child));

  @override
  Widget build(BuildContext context) {
    final apps = ConnectorRegistry.all.where((c) => _match(c.name)).toList();
    final mcp = _mcp.where((m) => _match(m.name)).toList();
    final accounts = CustomAccountStore.instance.accounts.where((a) => _match(a.name)).toList();
    final nothing = apps.isEmpty && mcp.isEmpty && accounts.isEmpty;
    return MuiPage(
      title: 'Manage accounts',
      subtitle:
          'Choose what shows in the Accounts sheet of the message box. MCP servers and accounts you or the AI '
          'add show up here too.',
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottomBar: GlassSearchBar(
        controller: _search,
        hint: 'Search accounts',
        onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
      ),
      empty: nothing
          ? EmptyHint(icon: Icons.search_off_rounded, text: 'Nothing matches "${_search.text.trim()}"')
          : null,
      children: [
        if (accounts.isNotEmpty || mcp.isNotEmpty) ...[
          const SheetLabel('Added by you'),
          SheetCard(
            dividerIndent: 60,
            children: [
              for (final a in accounts)
                SheetRow(
                  leading: _logoBox(CustomAccountLogo(account: a, size: 30)),
                  title: a.name,
                  subtitle: a.envVars.every(SecretStore.instance.has) ? 'Account · key saved' : 'Account · key missing',
                  trailing: Switch(
                    value: SheetAccounts.shows(SheetAccounts.accountKey(a.id)),
                    onChanged: (v) => SheetAccounts.setShown(SheetAccounts.accountKey(a.id), v),
                  ),
                  onTap: () {
                    final k = SheetAccounts.accountKey(a.id);
                    SheetAccounts.setShown(k, !SheetAccounts.shows(k));
                  },
                ),
              for (final m in mcp)
                SheetRow(
                  leading: _logoBox(Icon(Icons.dns_outlined, size: 24, color: AppColors.textSecondary)),
                  title: m.name,
                  subtitle: 'MCP server · ${m.statusLabel}',
                  trailing: Switch(
                    value: SheetAccounts.shows(SheetAccounts.mcpKey(m.name)),
                    onChanged: (v) => SheetAccounts.setShown(SheetAccounts.mcpKey(m.name), v),
                  ),
                  onTap: () {
                    final k = SheetAccounts.mcpKey(m.name);
                    SheetAccounts.setShown(k, !SheetAccounts.shows(k));
                  },
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (apps.isNotEmpty) ...[
          const SheetLabel('Apps and MCP servers'),
          SheetCard(
            dividerIndent: 60,
            children: [
              for (final c in apps)
                SheetRow(
                  leading: _logoBox(AccountLogo(info: c, size: 28)),
                  title: c.name,
                  trailing: Switch(value: _sel.contains(c.id), onChanged: (v) => _flip(c.id, v)),
                  onTap: () => _flip(c.id, !_sel.contains(c.id)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 96),
      ],
    );
  }
}
