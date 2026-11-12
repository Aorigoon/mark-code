/// OpenAI-compatible chat completions adapter.
///
/// Ye ek adapter 80% providers cover karta hai: OpenRouter, Groq, DeepSeek,
/// Together, Fireworks, xAI, Mistral, Moonshot, Cerebras, Ollama (local),
/// aur koi bhi endpoint jo `/chat/completions` bolta hai.
///
/// Sirf `dart:io` use karta hai — koi nayi dependency nahi.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'provider.dart';

/// SSE `data:` line ko parse karta hai. Test ke liye alag function hai.
Map<String, Object?>? parseSseDataLine(String line) {
  final trimmed = line.trim();
  if (!trimmed.startsWith('data:')) return null;
  final data = trimmed.substring(5).trim();
  if (data.isEmpty || data == '[DONE]') return null;
  try {
    final decoded = jsonDecode(data);
    return decoded is Map<String, Object?> ? decoded : null;
  } catch (_) {
    return null;
  }
}

class OpenAICompatibleProvider implements ChatProvider {
  @override
  final String id;
  @override
  final String label;
  final String baseUrl; // e.g. https://openrouter.ai/api/v1
  final String apiKey; // memory me hi rehti hai, kabhi log nahi hoti
  final Map<String, String> extraHeaders;

  OpenAICompatibleProvider({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.apiKey,
    this.extraHeaders = const {},
  });

  @override
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) async* {
    final client = HttpClient();
    try {
      final uri = Uri.parse('$baseUrl/chat/completions');
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      extraHeaders.forEach((k, v) => req.headers.set(k, v));
      final body = <String, Object?>{
        'model': model,
        'messages': messages.map((m) => m.toJson()).toList(),
        'temperature': temperature,
        'stream': true,
      };
      if (tools.isNotEmpty) {
        body['tools'] = tools.map((t) => t.toJson()).toList();
        body['tool_choice'] = 'auto';
      }
      if (maxTokens != null) body['max_tokens'] = maxTokens;
      req.add(utf8.encode(jsonEncode(body)));

      final resp = await req.close();
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        final text = await resp.transform(utf8.decoder).join();
        throw ProviderAuthException(
            'Key reject hui ($id, ${resp.statusCode}). ${_errorHint(text)}');
      }
      if (resp.statusCode == 429) {
        final retry = resp.headers.value('retry-after');
        throw ProviderRateLimitException(
          'Rate limit ($id). ${retry != null ? '$retry s baad dobara koshish karein.' : ''}',
          retry != null
              ? Duration(seconds: int.tryParse(retry) ?? 60)
              : null,
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final text = await resp.transform(utf8.decoder).join();
        throw ProviderException(
            '$label error ${resp.statusCode}: ${_errorHint(text)}',
            resp.statusCode);
      }

      // Streaming tool calls tukron me aati hain — index ke hisab se joro.
      final pendingCalls = <int, _PartialCall>{};
      String? finishReason;
      final lines = resp
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        final chunk = parseSseDataLine(line);
        if (chunk == null) continue;
        final choices = chunk['choices'] as List?;
        if (choices == null || choices.isEmpty) continue;
        final choice = choices.first as Map<String, Object?>;
        final delta = choice['delta'] as Map<String, Object?>?;
        if (delta == null) continue;
        final fr = choice['finish_reason'] as String?;
        if (fr != null) finishReason = fr;
        final text = delta['content'] as String?;
        if (text != null && text.isNotEmpty) {
          yield ChatDelta(text: text);
        }
        final toolCalls = delta['tool_calls'] as List?;
        if (toolCalls != null) {
          for (final raw in toolCalls) {
            final tc = raw as Map<String, Object?>;
            final index = (tc['index'] as num?)?.toInt() ?? 0;
            final fn = tc['function'] as Map<String, Object?>?;
            final partial = pendingCalls.putIfAbsent(index, _PartialCall.new);
            if (tc['id'] is String) partial.id = tc['id'] as String;
            if (fn != null) {
              if (fn['name'] is String) {
                partial.name = fn['name'] as String;
              }
              if (fn['arguments'] is String) {
                partial.arguments.write(fn['arguments'] as String);
              }
            }
          }
        }
      }
      for (final p in pendingCalls.values) {
        if (p.name != null && p.name!.isNotEmpty) {
          yield ChatDelta(
            toolCall: ToolCall(
              id: p.id ?? 'call_${DateTime.now().microsecondsSinceEpoch}',
              name: p.name!,
              argumentsJson: p.arguments.toString(),
            ),
          );
        }
      }
      if (finishReason != null) {
        yield ChatDelta(finishReason: finishReason);
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<ChatCompletion> chat({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) async {
    // Base class ka default (stream par bana) hi use hota hai.
    final buf = StringBuffer();
    final calls = <String, ToolCall>{};
    String? finish;
    await for (final d in chatStream(
      model: model,
      messages: messages,
      tools: tools,
      temperature: temperature,
      maxTokens: maxTokens,
    )) {
      if (d.text != null) buf.write(d.text);
      if (d.toolCall != null) calls[d.toolCall!.id] = d.toolCall!;
      finish = d.finishReason ?? finish;
    }
    return ChatCompletion(
      text: buf.toString(),
      toolCalls: calls.values.toList(),
      finishReason: finish,
    );
  }

  String _errorHint(String body) {
    try {
      final decoded = jsonDecode(body);
      final err = (decoded as Map<String, Object?>)['error'];
      if (err is Map<String, Object?>) {
        return (err['message'] as String?) ?? body;
      }
    } catch (_) {}
    return body.length > 300 ? '${body.substring(0, 300)}…' : body;
  }
}

class _PartialCall {
  String? id;
  String? name;
  final arguments = StringBuffer();
}
