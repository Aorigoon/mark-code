import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/secrets/secret_store.dart';
import '../mcp/mcp_service.dart';
import 'account_connect_sheet.dart';
import 'connector_actions.dart';

enum ConnectorState { checking, connected, paused, disconnected, builtIn }

enum AccountKind { app, mcp, builtIn }

/// How a key is sent to a hosted MCP server.
enum KeyStyle { none, bearer, query, path }

class ConnectorInfo {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  final Color color;
  final AccountKind kind;
  final String? logo;

  /// Hosted MCP address. `{key}` is replaced for [KeyStyle.path].
  final String? url;
  final KeyStyle keyStyle;
  final String keyLabel;
  final String keyHint;
  final String? keyHelpUrl;
  final bool keyOptional;

  /// A second field for accounts that need two values (Modal: ID + secret).
  final String? key2Label;
  final String key2Hint;
  final List<String> abilities;

  const ConnectorInfo(
    this.id,
    this.name,
    this.description,
    this.icon,
    this.color, {
    this.kind = AccountKind.mcp,
    this.logo,
    this.url,
    this.keyStyle = KeyStyle.none,
    this.keyLabel = 'API key',
    this.keyHint = '',
    this.keyHelpUrl,
    this.keyOptional = false,
    this.key2Label,
    this.key2Hint = '',
    this.abilities = const [],
  });

  bool get needsKey => keyStyle != KeyStyle.none || kind == AccountKind.app;
}

/// Every account Mui can connect: apps that work with an access token, and
/// hosted MCP servers that add tools to the agent.
class ConnectorRegistry {
  ConnectorRegistry._();

  static const all = [
    ConnectorInfo(
      'github',
      'GitHub',
      'Repos, issues and pull requests',
      Icons.hub_outlined,
      Color(0xFFE6E6EA),
      kind: AccountKind.app,
      logo: 'assets/logos/github.png',
      keyLabel: 'Personal access token',
      keyHint: 'ghp_… or github_pat_…',
      keyHelpUrl:
          'https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo,admin:repo_hook,write:packages,read:org,gist,user&description=Mark',
      abilities: [
        'Create repos and push code',
        'Build APKs with GitHub Actions',
        'Delete repos (always asks you first)',
        'Issues, pull requests and releases',
        'GitHub tools for the agent',
      ],
    ),
    ConnectorInfo(
      'cloudflare',
      'Cloudflare',
      'Deploy Workers and Pages',
      Icons.cloud_outlined,
      Color(0xFFF6A04D),
      kind: AccountKind.app,
      logo: 'assets/logos/cloudflare.png',
      keyLabel: 'API token',
      keyHint: 'Cloudflare API token',
      keyHelpUrl: 'https://dash.cloudflare.com/profile/api-tokens',
      abilities: ['Deploy sites to Pages', 'Publish Workers', 'Manage DNS and domains'],
    ),
    ConnectorInfo(
      'youtube',
      'YouTube',
      'Upload videos, edit titles, set the banner',
      Icons.smart_display_rounded,
      Color(0xFFFF3B30),
      kind: AccountKind.app,
      keyLabel: 'OAuth client ID',
      keyHint: '….apps.googleusercontent.com',
      key2Label: 'OAuth client secret',
      key2Hint: 'GOCSPX-…',
      keyHelpUrl: 'https://console.cloud.google.com/apis/credentials',
      abilities: [
        'Uploads your videos (private or scheduled first)',
        'Edits titles, descriptions, tags and thumbnails',
        'Sets your channel banner',
        'Client type: TVs and Limited Input devices; you sign in once in chat',
      ],
    ),
    ConnectorInfo(
      'modal',
      'Modal',
      'Cloud GPUs for heavy AI work',
      Icons.memory_rounded,
      Color(0xFF7FEE64),
      kind: AccountKind.app,
      keyLabel: 'Token ID',
      keyHint: 'ak-…',
      key2Label: 'Token secret',
      key2Hint: 'as-…',
      keyHelpUrl: 'https://modal.com/settings/tokens',
      abilities: [
        'Runs models on A100, H100 and other GPUs',
        'Fine-tuning, image and video generation',
        'Pay only while it runs',
      ],
    ),
    ConnectorInfo(
      'kaggle',
      'Kaggle',
      'Free GPU, about 30 hours a week',
      Icons.memory_rounded,
      Color(0xFF20BEFF),
      kind: AccountKind.app,
      keyLabel: 'API token',
      keyHint: 'KGAT_…',
      keyHelpUrl: 'https://www.kaggle.com/settings',
      abilities: [
        'Makes whole videos on a free T4 GPU',
        'The phone only plans, Kaggle does the heavy work',
        'Each job switches itself off when done',
      ],
    ),
    ConnectorInfo(
      'supabase',
      'Supabase',
      'Database, auth and storage',
      Icons.storage_outlined,
      Color(0xFF4ADE80),
      logo: 'assets/logos/supabase.png',
      url: 'https://mcp.supabase.com/mcp',
      keyStyle: KeyStyle.bearer,
      keyLabel: 'Access token',
      keyHint: 'sbp_…',
      keyHelpUrl: 'https://supabase.com/dashboard/account/tokens',
      abilities: ['Create tables and run SQL', 'Manage projects', 'Read logs'],
    ),
    ConnectorInfo(
      'context7',
      'Context7',
      'Up-to-date docs for any library',
      Icons.menu_book_outlined,
      Color(0xFF10B981),
      logo: 'assets/logos/context7.png',
      url: 'https://mcp.context7.com/mcp',
      keyStyle: KeyStyle.bearer,
      keyOptional: true,
      keyLabel: 'API key',
      keyHint: 'ctx7sk-…  (only for higher limits)',
      keyHelpUrl: 'https://context7.com/dashboard',
      abilities: ['Current docs for React, Flutter, Next.js and more', 'Code examples that match the version'],
    ),
    ConnectorInfo(
      'deepwiki',
      'DeepWiki',
      'Ask questions about any GitHub repo',
      Icons.auto_stories_outlined,
      Color(0xFF6B7280),
      logo: 'assets/logos/deepwiki.png',
      url: 'https://mcp.deepwiki.com/mcp',
      abilities: ['Explains public repos', 'Answers questions about their code'],
    ),
    ConnectorInfo(
      'exa',
      'Exa',
      'Fast web search for the agent',
      Icons.travel_explore,
      Color(0xFF2563EB),
      logo: 'assets/logos/exa.png',
      url: 'https://mcp.exa.ai/mcp',
      keyStyle: KeyStyle.query,
      keyOptional: true,
      keyLabel: 'API key',
      keyHint: 'Only for higher limits',
      keyHelpUrl: 'https://dashboard.exa.ai/api-keys',
      abilities: ['Searches the web', 'Finds code and docs online'],
    ),
    ConnectorInfo(
      'cloudflare-docs',
      'Cloudflare Docs',
      'Search Cloudflare documentation',
      Icons.cloud_outlined,
      Color(0xFFF6A04D),
      logo: 'assets/logos/cloudflare.png',
      url: 'https://docs.mcp.cloudflare.com/mcp',
      abilities: ['Answers Workers, Pages and R2 questions'],
    ),
    ConnectorInfo(
      'huggingface',
      'Hugging Face',
      'Models, datasets and Spaces',
      Icons.emoji_emotions_outlined,
      Color(0xFFFFC83D),
      logo: 'assets/logos/huggingface.png',
      url: 'https://huggingface.co/mcp',
      keyStyle: KeyStyle.bearer,
      keyLabel: 'Access token',
      keyHint: 'hf_… (optional)',
      keyOptional: true,
      keyHelpUrl: 'https://huggingface.co/settings/tokens',
      abilities: ['Finds models and datasets', 'Searches papers and Spaces'],
    ),
    ConnectorInfo(
      'tavily',
      'Tavily',
      'Web search and page extraction',
      Icons.travel_explore,
      Color(0xFF6CB8FF),
      logo: 'assets/logos/tavily.png',
      url: 'https://mcp.tavily.com/mcp/',
      keyStyle: KeyStyle.query,
      keyHint: 'tvly-…',
      keyHelpUrl: 'https://app.tavily.com/home',
      abilities: ['Searches the web', 'Reads full pages'],
    ),
    ConnectorInfo(
      'firecrawl',
      'Firecrawl',
      'Scrape and crawl websites',
      Icons.local_fire_department_outlined,
      Color(0xFFFF6B35),
      logo: 'assets/logos/firecrawl.png',
      url: 'https://mcp.firecrawl.dev/{key}/v2/mcp',
      keyStyle: KeyStyle.path,
      keyHint: 'fc-…',
      keyHelpUrl: 'https://www.firecrawl.dev/app/api-keys',
      abilities: ['Turns any site into clean text', 'Crawls whole websites'],
    ),
    ConnectorInfo(
      'stripe',
      'Stripe',
      'Payments, customers and products',
      Icons.payments_outlined,
      Color(0xFF635BFF),
      logo: 'assets/logos/stripe.png',
      url: 'https://mcp.stripe.com',
      keyStyle: KeyStyle.bearer,
      keyLabel: 'Secret or restricted key',
      keyHint: 'sk_test_… or rk_…',
      keyHelpUrl: 'https://dashboard.stripe.com/apikeys',
      abilities: ['Creates products and prices', 'Looks up customers and payments'],
    ),
    ConnectorInfo(
      'neon',
      'Neon',
      'Serverless Postgres',
      Icons.dataset_outlined,
      Color(0xFF34D399),
      logo: 'assets/logos/neon.png',
      url: 'https://mcp.neon.tech/mcp',
      keyStyle: KeyStyle.bearer,
      keyHint: 'Neon API key',
      keyHelpUrl: 'https://console.neon.tech/app/settings/api-keys',
      abilities: ['Creates databases and branches', 'Runs SQL'],
    ),
    ConnectorInfo(
      'linear',
      'Linear',
      'Issues and projects',
      Icons.linear_scale,
      Color(0xFF5E6AD2),
      logo: 'assets/logos/linear.png',
      url: 'https://mcp.linear.app/mcp',
      keyStyle: KeyStyle.bearer,
      keyHint: 'lin_api_…',
      keyHelpUrl: 'https://linear.app/settings/account/security',
      abilities: ['Creates and updates issues', 'Reads projects and cycles'],
    ),
    ConnectorInfo(
      'browser',
      'Browser',
      'Built-in browser for research and previews',
      Icons.public,
      Color(0xFF5EEAD4),
      kind: AccountKind.builtIn,
    ),
    ConnectorInfo(
      'wikipedia',
      'Wikipedia',
      'Search and read Wikipedia, no key needed',
      Icons.menu_book_rounded,
      Color(0xFFE5E5E5),
      logo: 'assets/logos/wikipedia.png',
      kind: AccountKind.builtIn,
      abilities: ['Searches Wikipedia in any language', 'Reads article summaries and full articles'],
    ),
  ];

  static ConnectorInfo? byId(String id) => all.where((c) => c.id == id).firstOrNull;

  static Future<ConnectorState> check(String id) async {
    final c = byId(id);
    if (c == null) return ConnectorState.disconnected;
    if (c.kind == AccountKind.builtIn) return ConnectorState.builtIn;
    try {
      final keys = _pauseKeys[id];
      if (keys != null) {
        if (SecretStore.instance.has(keys.first)) return ConnectorState.connected;
        if (SecretStore.instance.has('$pausedPrefix${keys.first}')) return ConnectorState.paused;
        return ConnectorState.disconnected;
      }
      final e = (await McpService.list()).where((e) => e.name == id).firstOrNull;
      if (e == null || e.config == null) return ConnectorState.disconnected;
      return e.enabled ? ConnectorState.connected : ConnectorState.paused;
    } catch (_) {
      return ConnectorState.disconnected;
    }
  }

  /// Accounts that are on right now (the composer shows their logos).
  static final connected = ValueNotifier<List<ConnectorInfo>>(const []);

  static Future<void> refreshConnected() async {
    final out = <ConnectorInfo>[];
    try {
      final mcps = {
        for (final e in await McpService.list())
          if (e.config != null) e.name: e.enabled,
      };
      for (final c in all) {
        if (c.kind == AccountKind.builtIn) continue;
        final keys = _pauseKeys[c.id];
        final on = keys != null ? SecretStore.instance.has(keys.first) : (mcps[c.id] ?? false);
        if (on) out.add(c);
      }
    } catch (_) {}
    connected.value = out;
  }

  static const pausedPrefix = 'PAUSED__';
  static const _pauseKeys = {
    'github': ['GH_TOKEN', 'GITHUB_TOKEN', 'GITHUB_USER'],
    'cloudflare': ['CLOUDFLARE_API_TOKEN', 'CLOUDFLARE_ACCOUNT_ID'],
    'modal': ['MODAL_TOKEN_ID', 'MODAL_TOKEN_SECRET'],
    'kaggle': ['KAGGLE_API_TOKEN'],
    'youtube': ['YOUTUBE_CLIENT_ID', 'YOUTUBE_CLIENT_SECRET'],
  };

  /// Turns an account off without forgetting its token; [resume] turns it
  /// back on with no token needed.
  static Future<void> pause(String id) async {
    final keys = _pauseKeys[id];
    if (keys != null) {
      for (final k in keys) {
        final v = SecretStore.instance.valueOf(k);
        if (v == null) continue;
        await SecretStore.instance.save('$pausedPrefix$k', v);
        await SecretStore.instance.delete(k);
      }
    }
    if (await McpService.exists(id)) await McpService.setEnabled(id, false);
    await refreshConnected();
  }

  static Future<void> resume(String id) async {
    final keys = _pauseKeys[id];
    if (keys != null) {
      for (final k in keys) {
        final v = SecretStore.instance.valueOf('$pausedPrefix$k');
        if (v == null) continue;
        await SecretStore.instance.save(k, v);
        await SecretStore.instance.delete('$pausedPrefix$k');
      }
    }
    if (await McpService.exists(id)) await McpService.setEnabled(id, true);
    await refreshConnected();
  }

  /// Connects (through the account sheet) or disconnects one account.
  static Future<void> toggle(BuildContext context, String id, bool connect) async {
    final c = byId(id);
    if (c == null || c.kind == AccountKind.builtIn) return;
    if (connect) {
      await showAccountConnectSheet(context, c);
      await refreshConnected();
      return;
    }
    for (final k in _pauseKeys[id] ?? const <String>[]) {
      await SecretStore.instance.delete('$pausedPrefix$k');
    }
    switch (id) {
      case 'github':
        await ConnectorActions.githubLogout();
      case 'cloudflare':
        await SecretStore.instance.delete('CLOUDFLARE_API_TOKEN');
        await SecretStore.instance.delete('CLOUDFLARE_ACCOUNT_ID');
      case 'modal':
        await SecretStore.instance.delete('MODAL_TOKEN_ID');
        await SecretStore.instance.delete('MODAL_TOKEN_SECRET');
      case 'kaggle':
        await SecretStore.instance.delete('KAGGLE_API_TOKEN');
      case 'youtube':
        await SecretStore.instance.delete('YOUTUBE_CLIENT_ID');
        await SecretStore.instance.delete('YOUTUBE_CLIENT_SECRET');
      default:
        await McpService.remove(id);
    }
    await refreshConnected();
  }

  /// Saves what the sheet collected. Throws a readable message on failure.
  static Future<String?> connect(ConnectorInfo c, String key, [String key2 = '']) async {
    if (c.kind == AccountKind.builtIn ||
        c.url == null && !const {'modal', 'kaggle', 'github', 'cloudflare', 'youtube'}.contains(c.id)) {
      return null;
    }
    final k = key.trim();
    switch (c.id) {
      case 'modal':
        final s2 = key2.trim();
        if (!k.startsWith('ak-') || !s2.startsWith('as-')) {
          throw 'The token ID starts with ak- and the secret with as-.';
        }
        await SecretStore.instance.save('MODAL_TOKEN_ID', k);
        await SecretStore.instance.save('MODAL_TOKEN_SECRET', s2);
        return null;
      case 'kaggle':
        if (k.length < 20) throw 'Paste the whole API token from kaggle.com > Settings > API.';
        try {
          final r = await http
              .get(
                Uri.parse('https://www.kaggle.com/api/v1/kernels/list?pageSize=1&mine=true'),
                headers: {'Authorization': 'Bearer $k'},
              )
              .timeout(const Duration(seconds: 15));
          if (r.statusCode == 401 || r.statusCode == 403) throw 'Kaggle did not accept this token. Make a new one.';
        } on String {
          rethrow;
        } catch (_) {
          // Offline or Kaggle busy: keep the token, it is checked on first use.
        }
        await SecretStore.instance.save('KAGGLE_API_TOKEN', k);
        return null;
      case 'youtube':
        final sec = key2.trim();
        if (!k.endsWith('.apps.googleusercontent.com')) throw 'The client ID ends with .apps.googleusercontent.com.';
        if (sec.length < 10) throw 'Paste the client secret too.';
        await SecretStore.instance.save('YOUTUBE_CLIENT_ID', k);
        await SecretStore.instance.save('YOUTUBE_CLIENT_SECRET', sec);
        return null;
      case 'github':
        return ConnectorActions.connectGithubToken(k);
      case 'cloudflare':
        return ConnectorActions.connectCloudflareToken(k);
    }
    var url = c.url!;
    final headers = <String, String>{};
    if (k.isNotEmpty) {
      switch (c.keyStyle) {
        case KeyStyle.bearer:
          headers['Authorization'] = 'Bearer $k';
        case KeyStyle.query:
          url =
              '$url${url.contains('?') ? '&' : '?'}${c.id == 'exa' ? 'exaApiKey' : 'tavilyApiKey'}=${Uri.encodeQueryComponent(k)}';
        case KeyStyle.path:
          url = url.replaceAll('{key}', Uri.encodeComponent(k));
        case KeyStyle.none:
          break;
      }
    }
    await McpService.add(c.id, McpService.remoteConfig(url, headers));
    return null;
  }

  static String label(ConnectorState s) => switch (s) {
    ConnectorState.checking => 'Checking…',
    ConnectorState.connected => 'Connected',
    ConnectorState.disconnected => 'Not connected',
    ConnectorState.paused => 'Turned off',
    ConnectorState.builtIn => 'Built in',
  };
}
