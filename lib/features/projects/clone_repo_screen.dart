import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/app_colors.dart';
import '../shell/glass_search_bar.dart';
import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import '../../services/secrets/secret_store.dart';
import 'project_service.dart';

/// One of the user's GitHub repositories.
class CloneRepo {
  final String fullName;
  final String name;
  final String cloneUrl;
  final bool private;
  final String? description;
  final DateTime? pushed;
  const CloneRepo(this.fullName, this.name, this.cloneUrl, this.private, this.description, this.pushed);
}

/// Clone a Git repository into a new project, shown in place inside the
/// shell (same background, the top bar's first button is the back arrow).
/// One glass bar at the bottom: typing filters the user's GitHub repos (when
/// GitHub is connected); a GitHub link or `owner/repo` shows a Clone action
/// that works for any public repo. The clone runs in Linux with `git clone`.
class CloneRepoScreen extends StatefulWidget {
  /// Called with the new project once the clone finished.
  final ValueChanged<Project> onCloned;
  const CloneRepoScreen({super.key, required this.onCloned});

  /// Screenshot tests: pretend GitHub is connected with these repos.
  @visibleForTesting
  static List<CloneRepo>? debugRepos;

  /// Screenshot tests: show the clone progress bar at this fraction.
  @visibleForTesting
  static double? debugProgress;

  @override
  State<CloneRepoScreen> createState() => CloneRepoScreenState();
}

class CloneRepoScreenState extends State<CloneRepoScreen> {
  final _query = TextEditingController();
  List<CloneRepo>? _repos;
  String? _reposError;
  bool _loadingRepos = false;

  // Clone progress
  double _progress = 0;
  GlassProgressState? _phase;
  String _cloneName = '';
  String? _lastUrl, _lastName;
  String _errMsg = '';

  /// True while a clone runs (the shell keeps the page open).
  bool get busy => _phase == GlassProgressState.running;

  /// Back from the error bar returns to the picker first.
  bool get showingError => _phase == GlassProgressState.error;
  void dismissError() => setState(() => _phase = null);

  bool get _connected => CloneRepoScreen.debugRepos != null || _token != null;

  String? get _token {
    final s = SecretStore.instance;
    return s.valueOf('GH_TOKEN') ?? s.valueOf('GITHUB_TOKEN');
  }

  @override
  void initState() {
    super.initState();
    if (CloneRepoScreen.debugProgress != null) {
      _phase = GlassProgressState.running;
      _progress = CloneRepoScreen.debugProgress!;
      _cloneName = 'vercel/next.js';
    }
    if (CloneRepoScreen.debugRepos != null) {
      _repos = CloneRepoScreen.debugRepos;
      return;
    }
    SecretStore.instance.load().then((_) {
      if (mounted && _token != null) _loadRepos();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadRepos() async {
    final token = _token;
    if (token == null) return;
    setState(() {
      _loadingRepos = true;
      _reposError = null;
    });
    try {
      final out = <CloneRepo>[];
      for (var page = 1; page <= 3; page++) {
        final r = await http.get(
          Uri.parse('https://api.github.com/user/repos?per_page=100&page=$page&sort=pushed'
              '&affiliation=owner,collaborator,organization_member'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/vnd.github+json', 'User-Agent': 'Mark'},
        ).timeout(const Duration(seconds: 20));
        if (r.statusCode == 401) throw 'GitHub did not accept the saved token. Reconnect GitHub in Accounts.';
        if (r.statusCode != 200) throw 'GitHub answered ${r.statusCode}.';
        final list = jsonDecode(r.body) as List;
        for (final j in list.cast<Map<String, dynamic>>()) {
          out.add(CloneRepo(
            j['full_name'] as String,
            j['name'] as String,
            j['clone_url'] as String,
            j['private'] == true,
            j['description'] as String?,
            DateTime.tryParse('${j['pushed_at']}'),
          ));
        }
        if (list.length < 100) break;
      }
      if (mounted) setState(() => _repos = out);
    } catch (e) {
      if (mounted) setState(() => _reposError = e is String ? e : 'Could not load your repositories ($e).');
    } finally {
      if (mounted) setState(() => _loadingRepos = false);
    }
  }

  /// A clone URL for what was typed, or null when it is a search: GitHub
  /// links (extra path like /tree/main is dropped), `github.com/owner/repo`,
  /// `owner/repo`, other https git URLs and `git@` addresses.
  static String? normalizeRepo(String raw) {
    var u = raw.trim();
    if (u.isEmpty || u.contains(' ')) return null;
    if (u.startsWith('git@')) return u.contains(':') && u.contains('/') ? u : null;
    if (RegExp(r'^[\w-]+/[\w.-]+$').hasMatch(u)) {
      if (!u.startsWith('github.com/')) u = 'https://github.com/$u';
    }
    if (!u.contains('://')) {
      if (!u.contains('.') || !u.contains('/')) return null;
      u = 'https://$u';
    }
    final uri = Uri.tryParse(u);
    if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.length < 2) return null;
    if (uri.host == 'github.com' || uri.host == 'www.github.com') {
      var repo = segs[1];
      if (repo.endsWith('.git')) repo = repo.substring(0, repo.length - 4);
      return 'https://github.com/${segs[0]}/$repo';
    }
    return u;
  }

  static String _nameFrom(String url) {
    var n = url.split('/').where((s) => s.isNotEmpty).last;
    if (n.endsWith('.git')) n = n.substring(0, n.length - 4);
    return n;
  }

  static String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

  Future<void> _clone(String url, String name) async {
    FocusScope.of(context).unfocus();
    _lastUrl = url;
    _lastName = name;
    final m = RegExp(r'github\.com/([^/]+/[^/]+?)(\.git)?/?$').firstMatch(url);
    setState(() {
      _phase = GlassProgressState.running;
      _progress = 0;
      _errMsg = '';
      _cloneName = m?.group(1) ?? name;
    });
    Project? p;
    try {
      final env = await BootstrapService.bootstrap();
      p = await ProjectService.createUnique(name);
      final auth = url.startsWith('https://github.com/') && _token != null;
      // The token never lands in .git/config: it is sent as a header for
      // this one command, read from the agent's secrets file.
      final cmd = StringBuffer()
        ..write('set -e; ')
        ..write('if ! command -v git >/dev/null; then echo "Installing git…"; apt-get update -qq; '
            'DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git ca-certificates >/dev/null; fi; ')
        ..write('export GIT_TERMINAL_PROMPT=0; ');
      if (auth) {
        cmd
          ..write('[ -f ~/.mark/secrets.env ] && . ~/.mark/secrets.env; ')
          ..write('B=\$(printf "x-access-token:%s" "\${GH_TOKEN:-\$GITHUB_TOKEN}" | base64 -w0); ')
          ..write('git -c "http.https://github.com/.extraheader=AUTHORIZATION: basic \$B" ');
      } else {
        cmd.write('git ');
      }
      cmd.write('clone --progress ${_q(url)} ${_q(p.guestPath)}');
      final r = await ProotRunner.run(env, cmd.toString(), timeout: const Duration(minutes: 20), onLine: (line) {
        final l = line.trim();
        if (l.isEmpty || !mounted) return;
        final pm = RegExp(r'(\d{1,3})%').firstMatch(l);
        if (pm == null) return;
        final f = (int.parse(pm.group(1)!) / 100).clamp(0.0, 1.0);
        double? v;
        if (l.contains('Counting objects')) {
          v = 0.00 + f * 0.03;
        } else if (l.contains('Compressing objects')) {
          v = 0.03 + f * 0.03;
        } else if (l.contains('Receiving objects')) {
          v = 0.06 + f * 0.82;
        } else if (l.contains('Resolving deltas')) {
          v = 0.88 + f * 0.10;
        } else if (l.contains('Updating files')) {
          v = 0.98 + f * 0.02;
        }
        if (v == null) return;
        final nv = v;
        setState(() => _progress = math.max(_progress, nv));
      });
      if (!r.ok) {
        final reason = r.exitCode == -1 ? 'The clone took too long and was stopped.' : _explain(r.output);
        throw reason;
      }
      await ProjectNames.instance.set(p, name);
      await ProjectService.refresh();
      if (!mounted) return;
      setState(() {
        _progress = 1;
        _phase = GlassProgressState.done;
      });
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      widget.onCloned(p);
    } catch (e) {
      if (p != null) {
        try {
          await ProjectService.delete(p);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _phase = GlassProgressState.error;
          _errMsg = e is String ? e : 'Could not clone this repository.';
        });
      }
    }
  }

  static String _explain(String out) {
    final o = out.toLowerCase();
    if (o.contains('repository not found') || o.contains('not found')) {
      return 'Repository not found. Check the URL, or connect GitHub in Accounts for private repos.';
    }
    if (o.contains('authentication failed') || o.contains('could not read username')) {
      return 'This repository needs a login. Connect GitHub in Accounts and try again.';
    }
    if (o.contains('could not resolve host') || o.contains('unable to access')) {
      return 'Could not reach the server. Check your connection.';
    }
    return 'Could not clone this repository.';
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(children: [
      Positioned.fill(child: IgnorePointer(ignoring: busy, child: _picker(top))),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: ListenableBuilder(
          listenable: _query,
          builder: (context, _) {
            final url = normalizeRepo(_query.text);
            return GlassSearchBar(
              controller: _query,
              hint: 'Clone repository or search',
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (url != null && _phase == null) _clone(url, _nameFrom(url));
              },
              trailing: url == null ? null : GlassBarAction(label: 'Clone', onTap: () => _clone(url, _nameFrom(url))),
              overlay: _phase == null
                  ? null
                  : GlassBarProgress(
                      title: _cloneName,
                      progress: _progress,
                      state: _phase!,
                      status: 'Cloning… ${(_progress * 100).round()}%',
                      doneLabel: 'Cloned',
                      message: _errMsg,
                      onRetry: () => _clone(_lastUrl!, _lastName!),
                      onDismiss: () => setState(() => _phase = null),
                      animateIn: CloneRepoScreen.debugProgress == null,
                    ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _picker(double top) {
    final raw = _query.text.trim();
    final f = raw.toLowerCase();
    final url = normalizeRepo(raw);
    final repos = _repos
        ?.where((r) =>
            f.isEmpty ||
            r.fullName.toLowerCase().contains(f) ||
            (r.description ?? '').toLowerCase().contains(f) ||
            (url != null && r.cloneUrl.toLowerCase().startsWith(url.toLowerCase())))
        .toList();
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 4),
        child: Text('Clone a repository',
            style: TextStyle(
                fontSize: 26, height: 1.2, letterSpacing: -0.6, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
      ),
    ];
    // Clone progress (mirrors the bottom bar: same state, same numbers).
    if (_phase != null) rows.add(_progressLine());
    Widget note(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: Text(t, style: TextStyle(fontSize: 15.5, height: 1.45, color: AppColors.textTertiary)),
        );
    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
          child: Text(t,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textTertiary, letterSpacing: 0.2)),
        );
    if (!_connected) {
      if (url == null) {
        rows.add(note('Paste a public repository link below to clone it, like github.com/owner/repo. '
            'Connect GitHub in Accounts to see your own repositories here.'));
      } else {
        rows
          ..add(header('Matching repositories'))
          ..add(note('Not yet'));
      }
    } else if (_loadingRepos) {
      rows.add(const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator(strokeWidth: 2))));
    } else if (_reposError != null) {
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_reposError!, style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.textSecondary)),
          TextButton(onPressed: _loadRepos, child: const Text('Try again')),
        ]),
      ));
    } else if (repos != null) {
      rows.add(header(f.isEmpty ? 'Your repositories' : 'Matching repositories'));
      if (repos.isEmpty) {
        rows.add(note(url == null ? 'No repositories match "$raw".' : 'Not yet'));
      } else {
        for (final r in repos.take(150)) {
          rows.add(_RepoRow(repo: r, onTap: () => _clone(r.cloneUrl, r.name)));
        }
      }
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(0, top + 4, 0, 110),
      children: rows,
    );
  }

  /// Thin progress line under the title while a clone runs: repo name and
  /// percentage in small muted text over a slim rounded bar. On error it
  /// shows the reason with a Retry.
  Widget _progressLine() {
    final phase = _phase!;
    final done = phase == GlassProgressState.done;
    final error = phase == GlassProgressState.error;
    final p = done ? 1.0 : _progress.clamp(0.0, 1.0);
    final small = TextStyle(fontSize: 13, color: AppColors.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
    if (error) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 12, 0),
        child: Row(children: [
          Expanded(
            child: Text(_errMsg.isEmpty ? 'Could not clone this repository.' : _errMsg,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: small.copyWith(height: 1.35)),
          ),
          if (_lastUrl != null)
            TextButton(
              onPressed: () => _clone(_lastUrl!, _lastName!),
              style: TextButton.styleFrom(foregroundColor: AppColors.textPrimary),
              child: const Text('Retry'),
            ),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(_cloneName, maxLines: 1, overflow: TextOverflow.ellipsis, style: small)),
          const SizedBox(width: 12),
          Text(done ? 'Cloned' : '${(p * 100).round()}%',
              style: small.copyWith(color: done ? AppColors.textPrimary : AppColors.textSecondary)),
        ]),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: p),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOut,
          builder: (context, v, _) => ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 3,
              child: Stack(children: [
                Positioned.fill(child: ColoredBox(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.08 : 0.10))),
                FractionallySizedBox(
                  widthFactor: v,
                  heightFactor: 1,
                  child: ColoredBox(color: AppColors.textPrimary),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A repo in the list typography: big name, owner and description below.
class _RepoRow extends StatelessWidget {
  final CloneRepo repo;
  final VoidCallback onTap;
  const _RepoRow({required this.repo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final owner = repo.fullName.contains('/') ? repo.fullName.split('/').first : '';
    final sub = [
      if (owner.isNotEmpty) owner,
      if (repo.private) 'Private',
      if ((repo.description ?? '').isNotEmpty) repo.description!,
    ].join('  ·  ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 11, 22, 11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(repo.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 19, height: 1.3, letterSpacing: -0.3, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary)),
            ),
        ]),
      ),
    );
  }
}
