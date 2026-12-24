/// App builder — single prompt se poori app.
///
/// Pipeline (Hark jaisa one-shot build, lekin apne engine par):
///   brief -> plan -> scaffold + build (agent loop) -> verify loop
///   -> fail ho to fix karke dobara -> done
///
/// Design tokens har step par lage hote hain, is liye output ki design
/// consistent rehti hai.
library;

import 'dart:async';
import 'dart:convert';

import '../design/app_builder_prompt.dart';
import '../design/design_tokens.dart';
import '../engine_config.dart';
import '../loop/agent_loop.dart';
import '../loop/state_machine.dart';
import '../loop/strict_rules.dart';
import '../memory/engine_memory.dart';
import '../providers/model_listing.dart';
import '../providers/provider.dart';
import '../providers/registry.dart';
import '../tools/builtin_tools.dart';
import '../tools/tool.dart';
import '../verify/verify_loop.dart';

class DesignBrief {
  final String appName;
  final String tagline;
  final List<String> screens;
  final String navigation;
  final List<String> features;

  const DesignBrief({
    required this.appName,
    required this.tagline,
    required this.screens,
    required this.navigation,
    required this.features,
  });

  factory DesignBrief.fromJson(Map<String, Object?> json) => DesignBrief(
    appName: json['appName'] as String? ?? 'App',
    tagline: json['tagline'] as String? ?? '',
    screens:
        (json['screens'] as List?)?.map((e) => e.toString()).toList() ?? [],
    navigation: json['navigation'] as String? ?? 'bottom-nav',
    features:
        (json['features'] as List?)?.map((e) => e.toString()).toList() ?? [],
  );
}

class AppBuildResult {
  final bool success;
  final DesignBrief? brief;
  final String summary;
  final VerifyReport? verifyReport;
  final int stepsUsed;

  /// Build loop ne ask_user se sawal poochha aur user ke jawab ka
  /// intezar hai — verify nahi chali, ye error NAHI hai.
  final bool awaitingUser;

  const AppBuildResult({
    required this.success,
    this.brief,
    required this.summary,
    this.verifyReport,
    required this.stepsUsed,
    this.awaitingUser = false,
  });
}

class AppBuilder {
  final EngineConfig config;
  final Future<String?> Function(String providerId) keyProvider;
  final Future<ToolContext> Function(String workspaceDir) contextFactory;

  const AppBuilder({
    required this.config,
    required this.keyProvider,
    required this.contextFactory,
  });

  /// Ek prompt se app banao.
  Future<AppBuildResult> runBrief(
    String prompt, {
    String platform = 'flutter', // 'flutter' | 'react-web'
    EngineMemory? memory,
    void Function(AgentEvent event)? onEvent,
    // Chat se call ho to session ka workspace + history + cancel milta hai.
    String? workspaceDir,
    List<ChatMessage>? historyPrefix,
    bool Function()? isCancelled,
    CompactionHandler? onCompact,
    String? sessionId,
    // Project ki AGENTS.md hidayat — normal chat ki tarah app-build me
    // bhi system prompt me jati hai (pehle yahan gir jati thi).
    String? projectInstructions,
  }) async {
    final phases = PhaseController();
    final apiKey = await keyProvider(config.providerId);
    if (apiKey == null || apiKey.isEmpty) {
      return const AppBuildResult(
        success: false,
        summary: 'API key nahi mili. Pehle provider ki key lagao (BYOK).',
        stepsUsed: 0,
      );
    }
    final provider = ProviderRegistry.build(
      providerId: config.providerId,
      apiKey: apiKey,
    );
    final tokens = MarkDesignTokens.forTheme('neutral');
    final ctx = (await contextFactory(
      workspaceDir ?? config.workspaceDir,
    )).copyWith(sessionId: sessionId);
    var totalSteps = 0;

    // 1. BRIEF — chhote model se bhi chal sakta hai.
    phases.transitionTo(EnginePhase.plan);
    onEvent?.call(AgentPhaseEvent(EnginePhase.plan));
    DesignBrief brief;
    try {
      final briefCompletion = await provider.chat(
        model: config.smallModel ?? config.model,
        messages: [
          const ChatMessage.system(
            'You write short JSON design briefs for apps. '
            'Reply with ONLY valid JSON, no markdown.',
          ),
          ChatMessage.user(
            'App idea: $prompt\n'
            'JSON format: {"appName": "...", "tagline": "...", '
            '"screens": ["...", "..."], "navigation": "bottom-nav", '
            '"features": ["...", "..."]}',
          ),
        ],
        temperature: 0.3,
      ).timeout(
        const Duration(seconds: 120),
        onTimeout: () => throw TimeoutException(
          'Brief call par 120 second me jawab nahi aaya '
          '(model: ${config.smallModel ?? config.model}).',
        ),
      );
      brief = DesignBrief.fromJson(_extractJson(briefCompletion.text));
    } on ProviderAuthException catch (e) {
      // Key reject = build bhi wohi key se fail hogi. Default brief ka
      // jhoot aur doosri call dono band — ek saaf error, build ruk gayi.
      return AppBuildResult(
        success: false,
        summary:
            'Provider key reject hui — build shuru nahi hui. $e\n'
            'Settings > Providers me sahi (poori) key lagao, phir '
            'prompt dobara bhejo. Model list key ke baghair bhi aa jati hai, list dikhna key sahi hone ka saboot nahi.',
        stepsUsed: 0,
      );
    } catch (e) {
      // Khamoshi nahi: wajah UI par dikhao, phir default brief se aage.
      onEvent?.call(
        AgentTextEvent(
          '(Design brief call fail hui: $e — default brief se build '
          'jaari hai.)\n\n',
        ),
      );
      brief = DesignBrief(
        appName: 'App',
        tagline: prompt,
        screens: const ['Home'],
        navigation: 'bottom-nav',
        features: const [],
      );
    }

    // 2. BUILD — agent loop, app-builder prompt ke saath.
    final systemPrompt = Constitution.buildSystemPrompt(
      agentIdentity: buildAppBuilderSystemPrompt(
        platform: platform,
        tokens: tokens,
      ),
      currentGoal:
          'Build "${brief.appName}": ${brief.tagline}\n'
          'Screens: ${brief.screens.join(', ')}\n'
          'Navigation: ${brief.navigation}\n'
          'Features: ${brief.features.join(', ')}',
      projectMemory: memory?.buildBlock(),
      projectInstructions: projectInstructions,
    );
    final loop = AgentLoop(
      provider: provider,
      model: config.model,
      fallbackModels: config.providerId == 'openrouter'
          ? openRouterFreeFallbacks
          : const [],
      tools: defaultTools(),
      toolContext: ctx,
      providerFactory: () =>
          ProviderRegistry.build(providerId: config.providerId, apiKey: apiKey),
      phases: phases,
      maxSteps: config.maxSteps,
      contextBudgetTokens: config.contextBudgetTokens,
      maxOutputTokens: config.maxOutputTokens,
      isCancelled: isCancelled,
      onCompact: onCompact,
      // System prompt me pehle se hai; loop ko alag se is liye ke
      // chunk reminder + subagents tak bhi MD hidayat jaye.
      // Verify gate yahan band hai — neeche AppBuilder ka apna
      // verify loop hai, do dafa nahi chalana.
      projectInstructions: projectInstructions,
    );
    final buildResult = await loop.run(
      systemPrompt: systemPrompt,
      history: [
        ...?historyPrefix,
        ChatMessage.user(
          'Build this app now: "$prompt"\n'
          'Design brief: ${brief.appName} — ${brief.tagline}. '
          'Screens: ${brief.screens.join(', ')}.',
        ),
      ],
      onEvent: onEvent,
    );
    totalSteps += buildResult.stepsUsed;
    if (buildResult.finishReason == 'error') {
      return AppBuildResult(
        success: false,
        brief: brief,
        summary:
            'Build me error: ${buildResult.text.trim().isEmpty ? 'provider se jawab nahi aaya.' : buildResult.text}',
        stepsUsed: totalSteps,
      );
    }
    // Model ne ask_user se sawal poochha — user ke jawab ka intezar
    // hai, abhi kuch bana nahi. Verify chalane ka matlab nahi (files
    // hain hi nahi) — seedha wapas, error samajh kar nahi.
    if (buildResult.finishReason == 'waiting_user') {
      return AppBuildResult(
        success: false,
        brief: brief,
        summary: '',
        stepsUsed: totalSteps,
        awaitingUser: true,
      );
    }

    // 3. VERIFY LOOP — fail ho to fix karke dobara.
    phases.transitionTo(EnginePhase.verify);
    onEvent?.call(AgentPhaseEvent(EnginePhase.verify));
    final verify = VerifyLoop(
      checks: await _checksFor(platform, ctx),
      maxAttempts: config.maxVerifyAttempts,
    );
    VerifyReport? report;
    for (var attempt = 1; attempt <= config.maxVerifyAttempts; attempt++) {
      report = await verify.runOnce(ctx, attempt: attempt);
      if (report.passed) break;
      // Aakhri attempt ke baad fix round nahi — fix ke baad verify
      // dobara chal hi nahi sakta tha, report purani fail rehti thi
      // aur summary jhoot bolti thi.
      if (attempt >= config.maxVerifyAttempts) break;
      // Fix round — failure report agent ko wapas.
      phases.transitionTo(EnginePhase.execute);
      final fix = await loop.run(
        systemPrompt: systemPrompt,
        history: [
          ChatMessage.user(
            'Verify fail hui. In ghaltiyon ko theek karo, kuch aur mat badlo:\n'
            '${report.failureReport}',
          ),
        ],
        onEvent: onEvent,
      );
      totalSteps += fix.stepsUsed;
      phases.transitionTo(EnginePhase.verify);
    }

    final ok = report?.passed ?? false;
    if (ok) phases.transitionTo(EnginePhase.done);
    // Summary me asal checks ke naam — toolchain na ho to sirf file
    // checks chale hote hain, "analyze + test pass" jhoot hota tha.
    final checkNames =
        report?.lastOutcomes.map((o) => o.summary).join(', ') ?? '';
    return AppBuildResult(
      success: ok,
      brief: brief,
      summary: ok
          ? '"${brief.appName}" ban gayi — engine verify pass '
                '($checkNames). Screens: ${brief.screens.join(', ')}.'
          : '"${brief.appName}" bani lekin verify fail hai '
                '(${config.maxVerifyAttempts} attempts ke baad). '
                '${report?.failureReport ?? ''}',
      verifyReport: report,
      stepsUsed: totalSteps,
    );
  }

  /// Verify checks — toolchain maujood ho to asli build/analyze, warna
  /// file-structure checks (phone par flutter/node aksar nahi hote;
  /// build ke dauran model ne install kar liya ho to `which` use pakar
  /// lega kyunke ye check build ke BAAD chalta hai).
  Future<List<VerifyCheck>> _checksFor(String platform, ToolContext ctx) async {
    // Asal checks pehle (detectVerifyChecks — build ke BAAD chalta
    // hai, model ne toolchain install kiya ho to pakra jata hai).
    final detected = await detectVerifyChecks(ctx);
    if (detected.isNotEmpty) return detected;
    // Toolchain nahi — kam se kam structure check, lekin summary
    // inhi ke naam legi, analyze/test pass ka dawa nahi hoga.
    if (platform == 'flutter') {
      return const [
        FileExistsCheck('pubspec', 'pubspec.yaml'),
        FileExistsCheck('entry', 'lib/main.dart'),
      ];
    }
    return const [
      FileExistsCheck('package.json', 'package.json'),
      FileExistsCheck('entry', 'index.html'),
    ];
  }

  /// Model ke jawab se JSON nikalo (markdown fences ke saath bhi).
  static Map<String, Object?> _extractJson(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return {};
    try {
      final decoded = jsonDecode(text.substring(start, end + 1));
      return decoded is Map<String, Object?> ? decoded : {};
    } catch (_) {
      return {};
    }
  }
}
