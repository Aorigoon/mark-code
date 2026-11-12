import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../core/widgets/simple_sheet.dart' show showSimpleSheet;
import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import '../../services/secrets/secret_store.dart';
import '../../utils/url_opener.dart';
import '../agent/widgets/text_prompt_dialog.dart';
import '../connectors/connector_actions.dart';

/// One-tap "Deploy to Cloudflare Pages": picks the built site folder, runs
/// `npx --yes wrangler pages deploy` inside Linux with the saved Cloudflare
/// token, and shows the *.pages.dev URL with Open / Copy.
Future<void> showDeploySheet(BuildContext context, {String? guestDir}) async {
  final secrets = SecretStore.instance;
  await secrets.load();
  if (!secrets.has('CLOUDFLARE_API_TOKEN')) {
    if (!context.mounted) return;
    await ConnectorActions.connectCloudflare(context);
    if (!secrets.has('CLOUDFLARE_API_TOKEN')) return;
  }
  if (!context.mounted) return;
  final dir = guestDir ?? await _pickSiteFolder(context);
  if (dir == null || !context.mounted) return;
  final slug = await showTextPromptDialog(
    context,
    title: 'Cloudflare Pages project',
    initial: slugFor(dir),
    hint: 'my-site',
    confirmLabel: 'Deploy',
  );
  if (slug == null || !context.mounted) return;
  final clean = _slugify(slug);
  await showMuiSheet<void>(context,
      maxHeightFactor: 0.7, isDismissible: false, builder: (_) => _DeploySheet(guestDir: dir, project: clean));
}

/// Project name from a folder: `/root/projects/shop/dist` → `shop`.
String slugFor(String guestDir) {
  final parts = guestDir.split('/').where((p) => p.isNotEmpty).toList();
  var name = parts.isEmpty ? 'mark-site' : parts.last;
  const buildDirs = {'dist', 'build', 'out', 'public', 'www', 'site', '_site', 'docs'};
  if (buildDirs.contains(name) && parts.length > 1) name = parts[parts.length - 2];
  if (name == 'workspace' || name == 'root') name = 'mark-site';
  return _slugify(name);
}

String _slugify(String s) {
  var out = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-').replaceAll(RegExp(r'-+'), '-');
  out = out.replaceAll(RegExp(r'^-|-$'), '');
  if (out.length > 58) out = out.substring(0, 58);
  return out.isEmpty ? 'mark-site' : out;
}

/// Folders with an index.html under the workspace and projects, newest first.
Future<String?> _pickSiteFolder(BuildContext context) async {
  final env = await BootstrapService.bootstrap();
  final found = <(String, DateTime)>[];
  Future<void> scan(Directory d, String guest, int depth) async {
    if (depth > 4 || !await d.exists()) return;
    try {
      await for (final e in d.list(followLinks: false)) {
        final name = e.path.split('/').last;
        if (e is File && name == 'index.html') {
          found.add((guest, (await e.stat()).modified));
        } else if (e is Directory && !name.startsWith('.') && name != 'node_modules' && name != 'uploads') {
          await scan(e, '$guest/$name', depth + 1);
        }
      }
    } catch (_) {}
  }

  for (final root in ['/root/workspace', '/root/projects']) {
    await scan(Directory(ProotRunner.hostPath(env, root)), root, 0);
  }
  found.sort((a, b) => b.$2.compareTo(a.$2));
  if (!context.mounted) return null;
  if (found.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No built site found. Ask Mark to build it first (a folder with index.html).')));
    return null;
  }
  final rows = [for (final f in found.take(12)) f.$1.replaceFirst('/root/', '')];
  final pick = await showSimpleSheet(context, title: 'Which folder?', rows: rows);
  return pick == null ? null : '/root/$pick';
}

class _DeploySheet extends StatefulWidget {
  final String guestDir;
  final String project;
  const _DeploySheet({required this.guestDir, required this.project});

  @override
  State<_DeploySheet> createState() => _DeploySheetState();
}

class _DeploySheetState extends State<_DeploySheet> {
  static final _urlRe = RegExp(r'https://[a-z0-9.-]+\.pages\.dev');
  final List<String> _lines = [];
  String _status = 'Preparing…';
  String? _url;
  String? _error;
  bool _running = true;
  Process? _process;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _process?.kill();
    super.dispose();
  }

  void _add(String line) {
    final l = SecretStore.instance.mask(line.replaceAll(RegExp(r'\x1B\[[0-9;]*[A-Za-z]'), '')).trimRight();
    if (l.isEmpty || !mounted) return;
    final m = _urlRe.firstMatch(l);
    setState(() {
      _lines.add(l);
      if (_lines.length > 60) _lines.removeAt(0);
      if (m != null) _url = m.group(0);
      if (l.contains('Uploading')) _status = 'Uploading files…';
      if (l.contains('Deploying')) _status = 'Publishing…';
    });
  }

  String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

  Future<void> _run() async {
    final s = SecretStore.instance;
    try {
      final env = await BootstrapService.bootstrap();
      setState(() => _status = 'Starting wrangler (first time can take a minute)…');
      final cmd = 'cd ${_q(widget.guestDir)} || exit 4; '
          'command -v npx >/dev/null 2>&1 || { echo "MUI_NO_NODE"; exit 3; }; '
          'npx --yes wrangler pages project create ${_q(widget.project)} --production-branch main >/dev/null 2>&1 || true; '
          'npx --yes wrangler pages deploy . --project-name ${_q(widget.project)} --branch main --commit-dirty=true';
      final p = await ProotRunner.start(env, cmd, extraEnv: {
        'HOME': '/root',
        'CI': '1',
        'WRANGLER_SEND_METRICS': 'false',
        'CLOUDFLARE_API_TOKEN': s.valueOf('CLOUDFLARE_API_TOKEN') ?? '',
        if (s.has('CLOUDFLARE_ACCOUNT_ID')) 'CLOUDFLARE_ACCOUNT_ID': s.valueOf('CLOUDFLARE_ACCOUNT_ID')!,
      });
      _process = p;
      for (final st in [p.stdout, p.stderr]) {
        st.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(_add);
      }
      final code = await p.exitCode.timeout(const Duration(minutes: 10), onTimeout: () {
        p.kill();
        return -1;
      });
      if (!mounted) return;
      setState(() {
        _running = false;
        if (_lines.contains('MUI_NO_NODE')) {
          _error = 'Node.js is not installed in Linux. Ask Mark to install Node.js 18 or newer, then try again.';
        } else if (code == 4) {
          _error = 'The folder ${widget.guestDir} no longer exists.';
        } else if (code == -1) {
          _error = 'Deploy timed out after 10 minutes.';
        } else if (code != 0 || _url == null) {
          _error = 'Deploy failed (exit $code). See the log below.';
        } else {
          _status = 'Live';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = 'Could not start the deploy: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Deploy to Cloudflare Pages',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text('${widget.guestDir.replaceFirst('/root/', '')} → ${widget.project}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
          const SizedBox(height: 14),
          Row(children: [
            if (_running)
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Icon(_error == null ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                  size: 18, color: _error == null ? AppColors.textPrimary : AppColors.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(_error ?? _status,
                  style: TextStyle(fontSize: 14.5, color: _error == null ? AppColors.textPrimary : AppColors.danger)),
            ),
          ]),
          if (!_running && _error == null && url != null) ...[
            const SizedBox(height: 14),
            SheetCard(children: [
              SheetRow(
                title: url.replaceFirst('https://', ''),
                subtitle: 'Your site is live',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy_rounded, size: 20),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: url));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
                    },
                  ),
                  IconButton(
                    tooltip: 'Open',
                    icon: const Icon(Icons.open_in_new_rounded, size: 20),
                    onPressed: () => openUrl(context, url),
                  ),
                ]),
              ),
            ]),
          ],
          const SizedBox(height: 12),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 180),
              padding: const EdgeInsets.all(12),
              decoration: SheetLook.cardDecoration(context, radius: 14),
              child: SingleChildScrollView(
                reverse: true,
                child: Text(_lines.where((l) => l != 'MUI_NO_NODE').join('\n'),
                    style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.35, color: AppColors.textSecondary)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              _process?.kill();
              Navigator.pop(context);
            },
            child: Text(_running ? 'Cancel' : 'Close'),
          ),
        ]),
      ),
    );
  }
}
