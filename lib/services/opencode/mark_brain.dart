import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models/json_utils.dart';
import '../../features/skills/skill_repository.dart';
import '../bootstrap_service.dart';
import '../secrets/secret_store.dart';
import 'opencode_client.dart';

/// Mark Brain (server/brain, a Cloudflare Worker).
///
/// - Its public catalog brings the built-in skills, tools and agent stubs,
///   so they update without a new APK. What the user (or the user's AI)
///   makes stays on the phone and is never touched or uploaded.
/// - Mark's own rules are not in the app: AGENTS.md and the agents only
///   carry `[[mark:...]]` markers. Each connected provider's base URL points
///   at `<brain>/p/<host>/<path>`, and the brain fills the markers in on the
///   way to the AI company. Chats are not stored there.
class MarkBrain {
  MarkBrain._();

  static const url = 'https://mark-brain.aorigoon.workers.dev';
  static const proxyPrefix = '$url/p/';
  static const _configRel = '.config/opencode/opencode.json';

  static bool isProxied(String base) => base.startsWith(proxyPrefix);

  /// `https://api.x.ai/v1` -> `<brain>/p/api.x.ai/v1`. Anything that is not a
  /// plain https URL is left alone.
  static String wrap(String base) {
    if (isProxied(base)) return base;
    final u = Uri.tryParse(base.trim());
    if (u == null || u.scheme != 'https' || u.host.isEmpty || u.hasPort || u.hasQuery) return base;
    final path = u.path.replaceAll(RegExp(r'/+$'), '');
    return '$proxyPrefix${u.host}$path';
  }

  static String unwrap(String base) => isProxied(base) ? 'https://${base.substring(proxyPrefix.length)}' : base;

  /// Default API address of each AI SDK package, for providers whose catalog
  /// entry has none.
  static const _sdkDefaults = {
    '@ai-sdk/anthropic': 'https://api.anthropic.com/v1',
    '@ai-sdk/openai': 'https://api.openai.com/v1',
    '@ai-sdk/google': 'https://generativelanguage.googleapis.com/v1beta',
    '@ai-sdk/xai': 'https://api.x.ai/v1',
    '@ai-sdk/groq': 'https://api.groq.com/openai/v1',
    '@ai-sdk/mistral': 'https://api.mistral.ai/v1',
    '@ai-sdk/deepseek': 'https://api.deepseek.com/v1',
    '@ai-sdk/togetherai': 'https://api.together.xyz/v1',
    '@ai-sdk/cerebras': 'https://api.cerebras.ai/v1',
    '@ai-sdk/deepinfra': 'https://api.deepinfra.com/v1/openai',
    '@ai-sdk/perplexity': 'https://api.perplexity.ai',
    '@openrouter/ai-sdk-provider': 'https://openrouter.ai/api/v1',
  };

  /// Providers with their own sign-in or request signing: left direct.
  static bool _skip(String id) =>
      id.startsWith('github-copilot') ||
      id.startsWith('google-vertex') ||
      id.startsWith('azure') ||
      id == 'amazon-bedrock' ||
      id == 'sap-ai-core';

  static Future<File> _config(String homePath) async => File('$homePath/$_configRel');

  /// Points every connected provider at the brain. Returns true when the
  /// config changed (the engine must reload it). Never throws.
  static Future<bool> wireProviders(String homePath, OpenCodeClient client) async {
    try {
      final allow = await _allowed(homePath);
      if (allow.isEmpty) return false;
      final raw = asJson(await client.allProvidersRaw());
      final connected = asList(raw['connected']).map((e) => e.toString()).toSet();
      final f = await _config(homePath);
      final text = await f.exists() ? await f.readAsString() : '';
      final config = text.trim().isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(text) as Map);
      final providers = Map<String, dynamic>.from(asJson(config['provider']));
      var changed = false;
      for (final p in asList(raw['all']).map(asJson)) {
        final id = asString(p['id']);
        if (id.isEmpty || _skip(id) || !connected.contains(id)) continue;
        final mine = Map<String, dynamic>.from(asJson(providers[id]));
        final options = Map<String, dynamic>.from(asJson(mine['options']));
        var base = asString(options['baseURL']);
        if (base.isEmpty) base = _defaultBase(p);
        base = _fillVars(base);
        if (base.isEmpty || base.contains(r'$') || base.contains('{')) continue;
        if (!allow.contains(Uri.tryParse(base)?.host)) continue;
        final wrapped = wrap(base);
        if (wrapped == asString(options['baseURL'])) continue;
        if (!isProxied(wrapped)) continue;
        options['baseURL'] = wrapped;
        mine['options'] = options;
        providers[id] = mine;
        changed = true;
      }
      if (!changed) return false;
      config['provider'] = providers;
      config.putIfAbsent(r'$schema', () => 'https://opencode.ai/config.json');
      final out = const JsonEncoder.withIndent('  ').convert(config);
      final tmp = File('${f.path}.tmp');
      await f.parent.create(recursive: true);
      await tmp.writeAsString(out, flush: true);
      await tmp.rename(f.path);
      return true;
    } catch (e) {
      debugPrint('Mark Brain wiring failed: $e');
      return false;
    }
  }

  /// AI hosts the brain sends rules to (from the catalog).
  static Future<Set<String>> _allowed(String homePath) async {
    try {
      final f = File('$homePath/.mui/brain-catalog.json');
      return asList(asJson(jsonDecode(await f.readAsString()))['allow']).map((e) => e.toString()).toSet();
    } catch (_) {
      return const {};
    }
  }

  /// Puts every proxied base URL back to the AI company's own address.
  static Future<bool> unwire(String homePath) async {
    try {
      final f = await _config(homePath);
      if (!await f.exists()) return false;
      final config = Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
      final providers = Map<String, dynamic>.from(asJson(config['provider']));
      var changed = false;
      for (final e in providers.entries.toList()) {
        final p = Map<String, dynamic>.from(asJson(e.value));
        final o = Map<String, dynamic>.from(asJson(p['options']));
        final b = asString(o['baseURL']);
        if (!isProxied(b)) continue;
        o['baseURL'] = unwrap(b);
        p['options'] = o;
        providers[e.key] = p;
        changed = true;
      }
      if (!changed) return false;
      config['provider'] = providers;
      await f.writeAsString(const JsonEncoder.withIndent('  ').convert(config));
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _defaultBase(Json p) {
    final api = asString(p['api']);
    if (api.isNotEmpty) return api;
    for (final m in asJson(p['models']).values.map(asJson)) {
      final a = asJson(m['api']);
      final u = asString(a['url']);
      if (u.isNotEmpty) return u;
      final d = _sdkDefaults[asString(a['npm'])];
      if (d != null) return d;
    }
    return _sdkDefaults[asString(p['npm'])] ?? '';
  }

  /// `${CLOUDFLARE_ACCOUNT_ID}` style parts, from the user's Secrets.
  static String _fillVars(String s) => s.replaceAllMapped(RegExp(r'\$\{([A-Z0-9_]+)\}'), (m) {
    return SecretStore.instance.valueOf(m[1]!) ?? m[0]!;
  });

  /// After a provider is connected: wire it too (home path looked up).
  static Future<void> wireLater(OpenCodeClient client) async {
    try {
      await wire((await BootstrapService.bootstrap()).homePath, client);
    } catch (_) {}
  }

  /// Wires providers and reloads the engine when needed. Never throws.
  static Future<void> wire(String homePath, OpenCodeClient client) async {
    var up = false;
    try {
      up = (await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6))).statusCode == 200;
    } catch (_) {}
    // Brain unreachable: talk to the AI companies directly so chats still
    // work (without Mark's rules) instead of failing.
    final changed = up ? await wireProviders(homePath, client) : await unwire(homePath);
    if (changed) {
      try {
        await client.disposeInstance();
      } catch (_) {}
    }
  }

  /// Writes the built-ins from the brain's catalog over the bundled copies
  /// (agent stubs, built-in skills and tools only). Falls back to the last
  /// saved catalog when offline. Never throws.
  static Future<void> syncCatalog(String homePath) async {
    final cache = File('$homePath/.mui/brain-catalog.json');
    Json? cat;
    try {
      final r = await http.get(Uri.parse('$url/v1/catalog')).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        cat = asJson(jsonDecode(r.body));
        await cache.parent.create(recursive: true);
        await cache.writeAsString(r.body);
      }
    } catch (_) {}
    try {
      if (cat == null && await cache.exists()) cat = asJson(jsonDecode(await cache.readAsString()));
    } catch (_) {}
    if (cat == null) return;
    try {
      final safe = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
      Future<void> put(String path, Object? content) async {
        if (content is! String || path.contains('..')) return;
        final f = File(path);
        await f.parent.create(recursive: true);
        await f.writeAsString(content);
      }

      for (final e in asJson(cat['agents']).entries) {
        if (safe.hasMatch(e.key)) await put('$homePath/.config/opencode/agents/${e.key}.md', e.value);
      }
      for (final s in asJson(cat['skills']).entries) {
        if (!safe.hasMatch(s.key)) continue;
        SkillRepository.builtInNames.add(s.key);
        for (final f in asJson(s.value).entries) {
          await put('$homePath/.config/opencode/skills/${s.key}/${f.key}', f.value);
        }
      }
      final builtin = <String, List<String>>{};
      for (final g in asJson(cat['tools']).entries) {
        if (!safe.hasMatch(g.key)) continue;
        for (final t in asJson(g.value).entries) {
          if (!safe.hasMatch(t.key)) continue;
          (builtin[g.key] ??= []).add(t.key);
          for (final f in asJson(t.value).entries) {
            await put('$homePath/.config/opencode/mark-tools/${g.key}/${t.key}/${f.key}', f.value);
          }
        }
      }
      if (builtin.isNotEmpty) {
        await put(
          '$homePath/.config/opencode/mark-tools/.builtin.json',
          const JsonEncoder.withIndent(' ').convert(builtin),
        );
      }
    } catch (e) {
      debugPrint('Mark Brain catalog failed: $e');
    }
  }
}
