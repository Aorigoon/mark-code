/// Tool-call validation — ghalat call kabhi execute nahi hoti.
///
/// Model aksar ghalat JSON, missing params ya ghalat types bhejta hai.
/// Validator har call ko tool ki JSON Schema se check karta hai; ghalat
/// ho to call reject karke model ko repair hint wapas bheja jata hai,
/// taake wo khud theek karke dobara koshish kare.
library;

import 'dart:convert';

import '../providers/provider.dart';

class ValidationResult {
  final bool valid;
  final List<String> errors;
  final Map<String, Object?>? args;

  const ValidationResult.valid(this.args)
      : valid = true,
        errors = const [];
  const ValidationResult.invalid(this.errors)
      : valid = false,
        args = null;

  /// Model ko wapas bhejne wala repair message.
  String get repairHint {
    if (valid) return '';
    return 'Tool call invalid hai, execute nahi hui. Ghaltiyan:\n'
        '${errors.map((e) => '- $e').join('\n')}\n'
        'Call dobara bhejo, sahi arguments ke saath.';
  }
}

class ToolCallValidator {
  const ToolCallValidator._();

  static ValidationResult validate(
    ToolCall call,
    Map<String, ToolDefinition> knownTools,
  ) {
    final def = knownTools[call.name];
    if (def == null) {
      return ValidationResult.invalid([
        'Unknown tool: "${call.name}". Available: ${knownTools.keys.join(', ')}',
      ]);
    }
    Map<String, Object?> args;
    try {
      final decoded = jsonDecode(call.argumentsJson);
      if (decoded is! Map<String, Object?>) {
        return const ValidationResult.invalid(
          ['Arguments ek JSON object hone chahiye.'],
        );
      }
      args = decoded;
    } catch (e) {
      return ValidationResult.invalid(['Arguments valid JSON nahi: $e']);
    }

    final errors = <String>[];
    final schema = def.parameters;
    final properties = schema['properties'] as Map<String, Object?>? ?? {};
    final required = (schema['required'] as List?)?.cast<String>() ?? [];
    for (final key in required) {
      if (!args.containsKey(key) || args[key] == null) {
        errors.add('Missing required param: "$key".');
      }
    }
    for (final entry in args.entries) {
      final prop = properties[entry.key];
      if (prop is! Map<String, Object?>) continue; // unknown param: ignore
      final expected = prop['type'] as String?;
      if (expected != null && !_matchesType(entry.value, expected)) {
        errors.add(
          'Param "${entry.key}" $expected hona chahiye, '
          '${entry.value.runtimeType} mila.',
        );
      }
    }
    if (errors.isNotEmpty) return ValidationResult.invalid(errors);
    return ValidationResult.valid(args);
  }

  static bool _matchesType(Object? value, String type) {
    switch (type) {
      case 'string':
        return value is String;
      case 'integer':
        return value is int;
      case 'number':
        return value is num;
      case 'boolean':
        return value is bool;
      case 'array':
        return value is List;
      case 'object':
        return value is Map;
      default:
        return true;
    }
  }

  /// Path workspace ke andar hai ya bahar — `..` traversal rokti hai.
  static bool isPathInsideWorkspace(String workspaceDir, String path) {
    final w = _normalize(workspaceDir);
    final p = _normalize(
      path.startsWith('/') ? path : '$w/$path',
    );
    return p == w || p.startsWith('$w/');
  }

  static String _normalize(String path) {
    final parts = <String>[];
    for (final seg in path.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(seg);
      }
    }
    return '/${parts.join('/')}';
  }
}
