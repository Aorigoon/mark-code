import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../shell/glass_search_bar.dart';
import 'server_sheets.dart';
import 'server_store.dart';

/// Settings > Servers: the user's own VPS boxes. Search + Add like Accounts;
/// Add opens a sheet that logs in once and puts the app's SSH key on the box.
class ServersScreen extends StatefulWidget {
  const ServersScreen({super.key});

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  final _search = TextEditingController();
  final _store = ServerStore.instance;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _store.addListener(_changed);
    _store.load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final list = [
      for (final s in _store.servers)
        if (q.isEmpty || s.name.toLowerCase().contains(q) || s.host.contains(q) || (s.os ?? '').toLowerCase().contains(q)) s,
    ];
    return MuiPage(
      title: 'Servers',
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottomBar: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: GlassSearchBar(controller: _search, hint: 'Search servers')),
          SafeArea(
            top: false,
            left: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
              child: GlassPillButton(
                icon: Icons.add_rounded,
                label: 'Add',
                compact: true,
                onTap: () => showAddServerSheet(context),
              ),
            ),
          ),
        ],
      ),
      children: [
        if (_store.servers.isEmpty)
          _Empty(onAdd: () => showAddServerSheet(context))
        else if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(
              child: Text('No server matches "$q"', style: TextStyle(color: AppColors.textTertiary, fontSize: 15)),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Text(
              '${list.length} ${list.length == 1 ? 'server' : 'servers'}',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textTertiary),
            ),
          ),
          GlassCard(
            radius: 26,
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: AppColors.ink.withValues(alpha: 0.06)),
                  _ServerRow(server: list[i], onTap: () => showServerSheet(context, list[i])),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Ask Mark to build, deploy or run anything on these servers. It logs in with the app\'s SSH key.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
            ),
          ),
        ],
        const SizedBox(height: 120),
      ],
    );
  }
}

class ServerAvatar extends StatelessWidget {
  final ServerInfo server;
  final double size;
  const ServerAvatar({super.key, required this.server, this.size = 44});

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(size * 0.3),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.ink.withValues(alpha: 0.14), AppColors.ink.withValues(alpha: 0.05)],
              ),
            ),
            child: Icon(Icons.dns_rounded, size: size * 0.48, color: AppColors.textPrimary),
          ),
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(
                color: server.connected ? AppColors.success : AppColors.textTertiary,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.background, width: 2),
              ),
            ),
          ),
        ],
      );
}

class _ServerRow extends StatelessWidget {
  final ServerInfo server;
  final VoidCallback onTap;
  const _ServerRow({required this.server, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final facts = [server.os, server.ram == null ? null : '${server.ram} RAM'].whereType<String>().join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
        child: Row(
          children: [
            ServerAvatar(server: server),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    server.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    facts.isEmpty ? server.address : '${server.address} · $facts',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final VoidCallback onAdd;
  const _Empty({required this.onAdd});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 48),
        child: Column(
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.ink.withValues(alpha: 0.14), AppColors.ink.withValues(alpha: 0.04)],
                ),
              ),
              child: Icon(Icons.dns_rounded, size: 40, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 20),
            Text('Bring your own server',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Add a VPS from Contabo, Hetzner, DigitalOcean or anywhere. Mark can then build APKs, run apps and '
                'show you the logs, right from this phone.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, height: 1.45, color: AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  shape: const StadiumBorder(),
                ),
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add server', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      );
}
