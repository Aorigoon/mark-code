import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import '../../services/secrets/secret_store.dart';
import '../mcp/mcp_service.dart';
import 'account_connect_sheet.dart';
import 'connector_registry.dart';

/// Token-based connect and disconnect for GitHub and Cloudflare. No CLI is
/// needed: the token is kept encrypted, exported to the agent's shell, and
/// GitHub also gets git credentials plus its hosted MCP tools.
class ConnectorActions {
  ConnectorActions._();

  static Future<void> connectGithub(BuildContext context) =>
      showAccountConnectSheet(context, ConnectorRegistry.byId('github')!);

  static Future<void> connectCloudflare(BuildContext context) =>
      showAccountConnectSheet(context, ConnectorRegistry.byId('cloudflare')!);

  static Future<ProotResult> _run(String cmd, {Duration timeout = const Duration(seconds: 45)}) async =>
      ProotRunner.run(await BootstrapService.bootstrap(), cmd, timeout: timeout);

  /// Checks the token with GitHub, then saves it. Returns the account name.
  static Future<String?> connectGithubToken(String token) async {
    if (token.isEmpty) throw 'Paste your GitHub token first.';
    final r = await http
        .get(
          Uri.parse('https://api.github.com/user'),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/vnd.github+json', 'User-Agent': 'Mark'},
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw 'GitHub did not accept this token.';
    final user = jsonDecode(r.body) as Map;
    final login = (user['login'] ?? '').toString();
    final id = (user['id'] ?? '').toString();
    final s = SecretStore.instance;
    await s.save('GH_TOKEN', token);
    await s.save('GITHUB_TOKEN', token);
    if (login.isNotEmpty) await s.save('GITHUB_USER', login);
    // No GitHub MCP server: its endpoint does not accept every token and a
    // remote server that hangs blocks the AI's first reply. The AI uses
    // the REST API with \$GH_TOKEN instead.
    unawaited(_setupGit(login, id));
    return login;
  }

  /// git credentials so `git push` works with the token; installs git when missing.
  static Future<void> _setupGit(String login, String id) async {
    final email = id.isEmpty ? '$login@users.noreply.github.com' : '$id+$login@users.noreply.github.com';
    final cfg =
        '. ~/.mark/secrets.env; '
        'printf "https://x-access-token:%s@github.com\\n" "\$GH_TOKEN" > ~/.git-credentials; chmod 600 ~/.git-credentials; '
        'git config --global credential.helper store; '
        'git config --global user.name "$login"; git config --global user.email "$email"; '
        'git config --global init.defaultBranch main';
    try {
      await _run(
        'command -v git >/dev/null || (apt-get update -qq && DEBIAN_FRONTEND=noninteractive '
        'apt-get install -y -qq git ca-certificates >/dev/null 2>&1); $cfg',
        timeout: const Duration(minutes: 6),
      );
    } catch (_) {}
  }

  static Future<void> githubLogout() async {
    final s = SecretStore.instance;
    for (final n in ['GH_TOKEN', 'GITHUB_TOKEN', 'GITHUB_USER']) {
      await s.delete(n);
    }
    try {
      await McpService.remove('github');
    } catch (_) {}
    try {
      await _run('rm -f ~/.git-credentials');
    } catch (_) {}
  }

  /// Checks the token with Cloudflare and saves it with the first account id.
  static Future<String?> connectCloudflareToken(String token) async {
    if (token.isEmpty) throw 'Paste your Cloudflare API token first.';
    final h = {'Authorization': 'Bearer $token'};
    final v = await http
        .get(Uri.parse('https://api.cloudflare.com/client/v4/user/tokens/verify'), headers: h)
        .timeout(const Duration(seconds: 20));
    if (v.statusCode != 200) throw 'Cloudflare did not accept this token.';
    await SecretStore.instance.save('CLOUDFLARE_API_TOKEN', token);
    try {
      final a = await http
          .get(Uri.parse('https://api.cloudflare.com/client/v4/accounts?per_page=5'), headers: h)
          .timeout(const Duration(seconds: 20));
      final list = (jsonDecode(a.body) as Map)['result'] as List? ?? const [];
      if (list.isNotEmpty) {
        await SecretStore.instance.save('CLOUDFLARE_ACCOUNT_ID', (list.first as Map)['id'].toString());
        return (list.first as Map)['name']?.toString();
      }
    } catch (_) {}
    return null;
  }
}
