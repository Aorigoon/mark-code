import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/widgets/glass.dart';

import 'copilot_login.dart';
import 'custom_provider.dart';
import 'disabled_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand_logos.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../shell/glass_search_bar.dart';
import '../../../services/opencode/models/models.dart';
import '../../agent/state/agent_controller.dart';

/// AI providers: shows the cached list instantly, refreshes in the background.
/// Each row is a name and a light "Connect"; tapping opens the connect page.
class ProvidersScreen extends StatefulWidget {
  const ProvidersScreen({super.key});

  @override
  State<ProvidersScreen> createState() => _ProvidersScreenState();
}

const _cacheKey = 'providers.catalog.v1';
const _popular = [
  'openai',
  'anthropic',
  'google',
  'openrouter',
  'deepseek',
  'mistral',
  'groq',
  'xai',
  'opencode',
  'github-copilot',
  'perplexity',
  'togetherai',
  'fireworks-ai',
  'cerebras',
];

const _keyLinks = {
  'openai': 'https://platform.openai.com/api-keys',
  'anthropic': 'https://console.anthropic.com/settings/keys',
  'google': 'https://aistudio.google.com/apikey',
  'openrouter': 'https://openrouter.ai/keys',
  'deepseek': 'https://platform.deepseek.com/api_keys',
  'mistral': 'https://console.mistral.ai/api-keys',
  'groq': 'https://console.groq.com/keys',
  'xai': 'https://console.x.ai',
  'opencode': 'https://opencode.ai/zen',
  'perplexity': 'https://www.perplexity.ai/settings/api',
};

class _ProvidersScreenState extends State<ProvidersScreen> {
  final _agent = AgentController.instance;
  OcProviderCatalog? _cat;
  bool _loading = true;
  String? _error;
  String _query = '';
  final _search = TextEditingController();
  List<CustomProvider> _custom = const [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    CustomProviders.list().then((c) {
      if (mounted) setState(() => _custom = c);
    });
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    if (cached != null && _cat == null) {
      try {
        if (mounted) setState(() => _cat = OcProviderCatalog.fromJson(jsonDecode(cached)));
      } catch (_) {}
    }
    try {
      final raw = await _agent.client.allProvidersRaw();
      await prefs.setString(_cacheKey, jsonEncode(raw));
      if (mounted) {
        setState(() {
          _cat = OcProviderCatalog.fromJson(raw);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _cat == null ? 'The engine is starting. Try again in a moment.' : null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _rank(OcProvider p, Set<String> connected) {
    if (connected.contains(p.id)) return -1;
    final i = _popular.indexOf(p.id);
    return i < 0 ? 1000 : i;
  }

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    final q = _query.trim().toLowerCase();
    final list = cat == null
        ? const <OcProvider>[]
        : (cat.providers.where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.id.contains(q)).toList()
            ..sort((a, b) {
              final r = _rank(a, cat.connected).compareTo(_rank(b, cat.connected));
              return r != 0 ? r : a.name.compareTo(b.name);
            }));
    return MuiPage(
      title: 'Providers',
      actions: [
        if (_loading && cat != null)
          const SizedBox(
            width: 42,
            child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
          ),
      ],
      // Search (~80%) and a separate "+ Add" pill, like the Skills page.
      bottomBar: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: GlassSearchBar(
            controller: _search,
            hint: 'Search providers',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        SafeArea(
          top: false,
          left: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
            child: Tooltip(
              message: 'Add a custom provider',
              child: GlassPillButton(
                icon: Icons.add_rounded,
                label: 'Add',
                compact: true,
                onTap: () async {
                  if (await showCustomProviderPage(context, takenIds: {...?_cat?.providers.map((p) => p.id)})) _load();
                },
              ),
            ),
          ),
        ),
      ]),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      empty: cat == null
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error ?? 'No providers', style: TextStyle(color: AppColors.textSecondary)),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () {
                            setState(() => _loading = true);
                            _load();
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
            )
          : list.isEmpty
          ? EmptyHint(icon: Icons.search_off_rounded, text: 'No providers match "${_query.trim()}"')
          : null,
      children: [
        if (cat != null && list.isNotEmpty)
          SheetCard(
            children: [
              for (final p in list)
                SheetRow(
                  leading: LetterLogo(p.name, size: 28, asset: brandLogo(p.id)),
                  title: p.name,
                  subtitle: cat.connected.contains(p.id)
                      ? (DisabledProviders.ids.value.contains(p.id) ? 'Off, models hidden' : 'Connected')
                      : null,
                  trailing: cat.connected.contains(p.id)
                      ? Switch(
                          value: !DisabledProviders.ids.value.contains(p.id),
                          onChanged: (v) async {
                            await DisabledProviders.set(p.id, v);
                            if (mounted) setState(() {});
                          },
                        )
                      : Text('Connect', style: TextStyle(fontSize: 15, color: AppColors.textTertiary)),
                  onTap: () async {
                    final custom = _custom.where((c) => c.id == p.id).firstOrNull;
                    if (custom != null) {
                      if (await showCustomProviderPage(context, existing: custom)) _load();
                      return;
                    }
                    final changed = await showProviderConnectSheet(context, p, cat.connected.contains(p.id));
                    if (changed == true) _load();
                  },
                ),
            ],
          ),
      ],
    );
  }
}

/// Opens the provider's API key sheet; true when a key was saved.
Future<bool> showProviderConnectSheet(BuildContext context, OcProvider p, bool connected) async {
  // Copilot needs GitHub's device sign-in; personal access tokens are rejected.
  if (isCopilotProvider(p.id)) return showCopilotLoginSheet(context);
  // The shared sheet surface; the sheet lays out its own top, the grab bar sits over it.
  final ok = await showSmokedSheet<bool>(context, handle: false, builder: (_) => ProviderConnectScreen(provider: p, connected: connected));
  return ok ?? false;
}

/// One provider sheet: logo, API key field, link to get a key, Connect.
class ProviderConnectScreen extends StatefulWidget {
  final OcProvider provider;
  final bool connected;
  const ProviderConnectScreen({super.key, required this.provider, required this.connected});

  @override
  State<ProviderConnectScreen> createState() => _ProviderConnectScreenState();
}

class _ProviderConnectScreenState extends State<ProviderConnectScreen> {
  final _key = TextEditingController();
  bool _hidden = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final k = _key.text.trim();
    if (k.isEmpty) {
      setState(() => _error = 'Paste your API key first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final agent = AgentController.instance;
    try {
      await agent.client.setApiKey(widget.provider.id, k);
      await agent.refreshCatalog();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = 'Could not save the key: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final link = _keyLinks[p.id];
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 10, 22, 18 + safe),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            const SizedBox(height: 22),
            Center(
              child: Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: SheetLook.card(context),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: SheetLook.hairline(), width: 0.7),
                  boxShadow: SheetLook.cardShadow(),
                ),
                child: LetterLogo(p.name, size: 42, asset: brandLogo(p.id)),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              p.name,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              textAlign: TextAlign.center,
              widget.connected
                  ? 'Connected. Paste a new key to replace it.'
                  : 'Paste your ${p.name} API key to use its models in Mark.',
              style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            // Connector-card status: connected hai ya nahi, saaf pill me.
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.ink.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: SheetLook.hairline(), width: 0.7),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.connected ? AppColors.success : AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.connected ? 'Connected' : 'Not connected',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  if (p.id == 'openrouter') ...[
                    const SizedBox(width: 8),
                    Text('Free models only',
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 18),
            SheetPanel(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${p.name} API key',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  TextField(
              controller: _key,
              obscureText: _hidden,
              autofocus: !widget.connected,
              decoration: InputDecoration(
                hintText: 'API key',
                suffixIcon: IconButton(
                  icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
            ),
            if (link != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Get API key'),
                ),
              ),
                ]),
              ),
            ),
            if (p.id == 'openrouter') ...[
              const SizedBox(height: 10),
              Text(
                'Sirf free models select honge — paid models list me nahi aate.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _connect,
                child: Text(_saving ? 'Connecting…' : 'Connect'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
