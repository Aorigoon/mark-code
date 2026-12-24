/// Mark Engine — Mark Code ka apna AI coding agent engine.
///
/// OpenCode ki jagah, Dart me in-process chalne wala halka engine.
/// Koi alag binary download nahi, koi alag server process nahi.
///
/// Design (docs/mark-engine-plan.md dekho):
/// - [AgentLoop]: prompt -> tool calls -> execute -> observe, strict rules
///   ke saath.
/// - [PhaseController]: plan -> execute -> verify -> done state machine.
/// - Providers: OpenAI-compatible adapter (OpenRouter, Groq, DeepSeek...),
///   BYOK — key user ki, Mark ko inference ka $0.
/// - [VerifyLoop]: har change ke baad analyze/test/build, fail ho to fix
///   karke dobara — jab tak pass na ho ya max attempts khatam na hon.
/// - [AppBuilder]: single prompt se app — design tokens + plan + build +
///   visual verify loop.
/// - [MarkEngineServer]: OpenCode-compatible HTTP+SSE server, taake
///   mark-app ka maujooda Flutter client bina change ke is engine se
///   baat kar sake (127.0.0.1:4096).
library;

export 'app_builder/app_builder.dart';
export 'design/app_builder_prompt.dart';
export 'design/design_tokens.dart';
export 'engine_config.dart';
export 'loop/agent_loop.dart';
export 'loop/tool_hooks.dart';
export 'plugins/plugin_loader.dart';
export 'loop/state_machine.dart';
export 'loop/strict_rules.dart';
export 'loop/tool_call_validator.dart';
export 'memory/engine_memory.dart';
export 'providers/openai_compatible.dart';
export 'providers/openrouter.dart';
export 'providers/provider.dart';
export 'providers/registry.dart';
export 'server/compat_server.dart';
export 'tools/bash_policy.dart';
export 'tools/builtin_tools.dart';
export 'tools/checkpoint.dart';
export 'tools/command_runner.dart';
export 'tools/tool.dart';
export 'verify/verify_loop.dart';
