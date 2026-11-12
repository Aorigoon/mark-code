/// Provider catalog — OpenCode ke 75 providers ka jawab, phase-wise.
///
/// Asal raaz: 2 generic adapters (OpenAI-compatible, Anthropic-compatible)
/// se 80% providers chal jate hain. Is liye catalog me har provider ka
/// adapter type likha hai — naye provider ka matlab sirf ek entry, naya
/// code nahi.
///
/// Phase 1 (abhi): OpenAI-compatible wale sab available hain.
/// Phase 2: Anthropic native + Gemini native adapters.
library;

import 'openai_compatible.dart';
import 'openrouter.dart';
import 'provider.dart';

enum AdapterType {
  /// `/chat/completions` — OpenAICompatibleProvider se chalta hai.
  openAICompatible,

  /// Anthropic Messages API — native adapter baad me (Phase 2).
  anthropicNative,

  /// Gemini API — native adapter baad me (Phase 2).
  geminiNative,
}

class ProviderInfo {
  final String id;
  final String label;
  final String baseUrl;
  final AdapterType adapter;
  final String keyHint; // user ko kahan se key milegi
  final String? freeTierNote;
  final bool availableNow;

  const ProviderInfo({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.adapter,
    required this.keyHint,
    this.freeTierNote,
    this.availableNow = true,
  });
}

/// Catalog — OpenCode ke provider list se liya gaya (Nov 2026 check).
/// Koi key yahan nahi hoti; key user apni lagata hai (BYOK).
class ProviderCatalog {
  static const List<ProviderInfo> all = [
    ProviderInfo(
      id: 'openrouter',
      label: 'OpenRouter',
      baseUrl: 'https://openrouter.ai/api/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'openrouter.ai/settings/keys',
      freeTierNote: ':free models — 20/min, 50/day (\$10 credits par 1,000/day)',
    ),
    ProviderInfo(
      id: 'groq',
      label: 'Groq',
      baseUrl: 'https://api.groq.com/openai/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'console.groq.com/keys',
      freeTierNote: 'gpt-oss-120b/20b — 30/min, 1,000/day, 200K tokens/day',
    ),
    ProviderInfo(
      id: 'deepseek',
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'platform.deepseek.com/api_keys',
    ),
    ProviderInfo(
      id: 'openai',
      label: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'platform.openai.com/api-keys',
    ),
    ProviderInfo(
      id: 'xai',
      label: 'xAI (Grok)',
      baseUrl: 'https://api.x.ai/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'console.x.ai',
    ),
    ProviderInfo(
      id: 'mistral',
      label: 'Mistral',
      baseUrl: 'https://api.mistral.ai/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'console.mistral.ai/api-keys',
    ),
    ProviderInfo(
      id: 'together',
      label: 'Together AI',
      baseUrl: 'https://api.together.xyz/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'api.together.xyz/settings/api-keys',
    ),
    ProviderInfo(
      id: 'fireworks',
      label: 'Fireworks AI',
      baseUrl: 'https://api.fireworks.ai/inference/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'fireworks.ai/api-keys',
    ),
    ProviderInfo(
      id: 'cerebras',
      label: 'Cerebras',
      baseUrl: 'https://api.cerebras.ai/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'cloud.cerebras.ai',
      freeTierNote: '\$5 signup credit, 1M tokens/day',
    ),
    ProviderInfo(
      id: 'moonshot',
      label: 'Moonshot (Kimi)',
      baseUrl: 'https://api.moonshot.ai/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'platform.moonshot.ai/console/api-keys',
    ),
    ProviderInfo(
      id: 'zai',
      label: 'Z.ai (GLM)',
      baseUrl: 'https://api.z.ai/api/paas/v4',
      adapter: AdapterType.openAICompatible,
      keyHint: 'z.ai/manage-apikey/apikey-list',
    ),
    ProviderInfo(
      id: 'ollama',
      label: 'Ollama (local, free)',
      baseUrl: 'http://127.0.0.1:11434/v1',
      adapter: AdapterType.openAICompatible,
      keyHint: 'Koi key nahi — apne computer par Ollama chalao',
      freeTierNote: 'Poori tarah free + offline (desktop par)',
    ),
    ProviderInfo(
      id: 'anthropic',
      label: 'Anthropic (Claude)',
      baseUrl: 'https://api.anthropic.com/v1',
      adapter: AdapterType.anthropicNative,
      keyHint: 'console.anthropic.com/settings/keys',
      availableNow: false,
    ),
    ProviderInfo(
      id: 'google',
      label: 'Google (Gemini)',
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      adapter: AdapterType.geminiNative,
      keyHint: 'aistudio.google.com/apikey',
      freeTierNote: 'Free tier bahut tight hai (Flash ~20/day)',
      availableNow: false,
    ),
  ];

  static ProviderInfo? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Provider banata hai — id + key se. Native adapters aane tak
/// anthropic/google ke liye OpenRouter rasta istemal karo (wo Claude aur
/// Gemini bhi deta hai).
class ProviderRegistry {
  static ChatProvider build({
    required String providerId,
    required String apiKey,
    String? baseUrlOverride,
  }) {
    final info = ProviderCatalog.byId(providerId);
    if (info == null) {
      throw ProviderException('Unknown provider: $providerId');
    }
    if (providerId == 'openrouter') {
      return OpenRouterProvider(apiKey: apiKey);
    }
    if (info.adapter != AdapterType.openAICompatible) {
      throw ProviderException(
        '${info.label} ka native adapter Phase 2 me aayega. '
        'Abhi OpenRouter se ${info.label} ke models chalao.',
      );
    }
    return OpenAICompatibleProvider(
      id: info.id,
      label: info.label,
      baseUrl: baseUrlOverride ?? info.baseUrl,
      apiKey: apiKey,
    );
  }
}
