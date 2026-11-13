/// Engine configuration — provider, model, limits.
///
/// API key is class me kabhi save nahi hoti: key secure storage me
/// rehti hai aur sirf run ke waqt memory me aati hai. [toJson] me key
/// shaamil nahi hoti — kabhi.
library;

class EngineConfig {
  /// Provider id — 'openrouter', 'groq', ... (ProviderCatalog dekho).
  final String providerId;

  /// Model id — 'openrouter/free', 'openai/gpt-oss-120b', ...
  final String model;

  /// Chhote kaam (summarize, brief) ke liye sasta model. Null ho to
  /// [model] hi use hota hai.
  final String? smallModel;

  final int maxSteps;
  final int maxVerifyAttempts;
  final int contextBudgetTokens;

  /// Model ki output limit (catalog se) — null ho to provider default.
  final int? maxOutputTokens;
  final double temperature;
  final String workspaceDir;

  /// Design system — 'astryx' (default) ya 'none'.
  final String designSystem;

  const EngineConfig({
    this.providerId = 'openrouter',
    this.model = 'openrouter/free',
    this.smallModel,
    this.maxSteps = 25,
    this.maxVerifyAttempts = 3,
    this.contextBudgetTokens = 100000,
    this.maxOutputTokens,
    this.temperature = 0.2,
    required this.workspaceDir,
    this.designSystem = 'astryx',
  });

  EngineConfig copyWith({
    String? providerId,
    String? model,
    String? smallModel,
    int? maxSteps,
    int? maxVerifyAttempts,
    int? contextBudgetTokens,
    int? maxOutputTokens,
    double? temperature,
    String? workspaceDir,
    String? designSystem,
  }) {
    return EngineConfig(
      providerId: providerId ?? this.providerId,
      model: model ?? this.model,
      smallModel: smallModel ?? this.smallModel,
      maxSteps: maxSteps ?? this.maxSteps,
      maxVerifyAttempts: maxVerifyAttempts ?? this.maxVerifyAttempts,
      contextBudgetTokens: contextBudgetTokens ?? this.contextBudgetTokens,
      maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
      temperature: temperature ?? this.temperature,
      workspaceDir: workspaceDir ?? this.workspaceDir,
      designSystem: designSystem ?? this.designSystem,
    );
  }

  /// Key shaamil NAHI hoti — jaan-boojh kar.
  Map<String, Object?> toJson() => {
        'providerId': providerId,
        'model': model,
        'smallModel': smallModel,
        'maxSteps': maxSteps,
        'maxVerifyAttempts': maxVerifyAttempts,
        'contextBudgetTokens': contextBudgetTokens,
        'temperature': temperature,
        'workspaceDir': workspaceDir,
        'designSystem': designSystem,
      };

  factory EngineConfig.fromJson(Map<String, Object?> json) => EngineConfig(
        providerId: json['providerId'] as String? ?? 'openrouter',
        model: json['model'] as String? ?? 'openrouter/free',
        smallModel: json['smallModel'] as String?,
        maxSteps: (json['maxSteps'] as num?)?.toInt() ?? 25,
        maxVerifyAttempts:
            (json['maxVerifyAttempts'] as num?)?.toInt() ?? 3,
        contextBudgetTokens:
            (json['contextBudgetTokens'] as num?)?.toInt() ?? 100000,
        temperature: (json['temperature'] as num?)?.toDouble() ?? 0.2,
        workspaceDir: json['workspaceDir'] as String? ?? '',
        designSystem: json['designSystem'] as String? ?? 'astryx',
      );
}
