/// Provider abstraction — har LLM provider is interface se baat karta hai.
///
/// BYOK model: key user ki hoti hai, engine sirf us key se provider ki API
/// ko request bhejta hai. Koi key kabhi log nahi hoti, kabhi code me
/// hardcode nahi hoti.
library;

/// Ek chat message — OpenAI-style roles.
class ChatMessage {
  final String role; // system | user | assistant | tool
  final String? content;
  final String? toolCallId; // role == tool ke liye
  final List<ToolCall>? toolCalls; // assistant ke liye

  const ChatMessage({
    required this.role,
    this.content,
    this.toolCallId,
    this.toolCalls,
  });

  const ChatMessage.system(String text) : this(role: 'system', content: text);
  const ChatMessage.user(String text) : this(role: 'user', content: text);

  ChatMessage.assistant(String text, [List<ToolCall>? calls])
    : this(role: 'assistant', content: text, toolCalls: calls);

  Map<String, Object?> toJson() {
    final m = <String, Object?>{'role': role};
    if (content != null) m['content'] = content;
    if (toolCallId != null) m['tool_call_id'] = toolCallId;
    if (toolCalls != null && toolCalls!.isNotEmpty) {
      m['tool_calls'] = toolCalls!.map((t) => t.toJson()).toList();
    }
    return m;
  }
}

/// Model ki taraf se tool call.
class ToolCall {
  final String id;
  final String name;
  final String
  argumentsJson; // raw JSON string (streaming me tukron me aata hai)

  const ToolCall({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'type': 'function',
    'function': {'name': name, 'arguments': argumentsJson},
  };
}

/// Tool ki definition — model ko di jati hai (JSON Schema style).
class ToolDefinition {
  final String name;
  final String description;
  final Map<String, Object?> parameters; // JSON Schema object

  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  Map<String, Object?> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

/// Streaming delta — text ka tukra ya tool-call ka tukra.
class ChatDelta {
  final String? text;
  final ToolCall? toolCall; // partial bhi ho sakta hai (arguments adhure)
  final String? finishReason; // stop | tool_calls | length | null
  /// Reasoning model ki soch (`reasoning_content` delta) — jawab nahi,
  /// UI me "thinking" block me dikhti hai.
  final String? reasoning;

  const ChatDelta({
    this.text,
    this.toolCall,
    this.finishReason,
    this.reasoning,
  });
}

/// Poora (non-streaming) jawab.
class ChatCompletion {
  final String text;
  final List<ToolCall> toolCalls;
  final String? finishReason;
  final int? inputTokens;
  final int? outputTokens;

  const ChatCompletion({
    required this.text,
    required this.toolCalls,
    this.finishReason,
    this.inputTokens,
    this.outputTokens,
  });
}

class ProviderException implements Exception {
  final String message;
  final int? statusCode;
  const ProviderException(this.message, [this.statusCode]);
  @override
  String toString() => 'ProviderException($statusCode): $message';
}

class ProviderAuthException extends ProviderException {
  const ProviderAuthException(String message) : super(message, 401);
}

class ProviderRateLimitException extends ProviderException {
  final Duration? retryAfter;
  const ProviderRateLimitException(String message, [this.retryAfter])
    : super(message, 429);
}

/// Kisi bhi LLM provider ka contract.
abstract class ChatProvider {
  String get id; // 'openrouter', 'groq', ...
  String get label;

  /// Chal rahi stream ko zabardasti band karo (abort). Default kuch nahi
  /// karta — HTTP wale providers apna client band karte hain, jis se
  /// stream foran khatam ho jati hai.
  void cancelActive() {}

  /// Streaming chat — agent loop isi ko use karta hai.
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  });

  /// Ek dafa ka (non-streaming) chat — chhote kaam (summarize, brief) ke liye.
  Future<ChatCompletion> chat({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) async {
    final buf = StringBuffer();
    final calls = <String, ToolCall>{};
    String? finish;
    int? inTok, outTok;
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
      inputTokens: inTok,
      outputTokens: outTok,
    );
  }
}

/// Token ka rough andaza (context budget ke liye) — 1 token ~= 4 chars.
int estimateTokens(String text) => (text.length / 4).ceil();
