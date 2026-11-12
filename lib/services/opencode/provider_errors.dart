/// Turns a raw provider error from OpenCode into a sentence the user can act
/// on. OpenCode passes upstream errors through as-is: "Upstream request
/// failed: Endpoint is unavailable." comes from the OpenCode Zen / Go gateway
/// (HTTP 503) when the picked model's upstream is down or a keyless/free model
/// is throttled; OpenCode then retries the same call over and over.
String friendlyProviderError(String raw) {
  final t = raw.trim();
  final l = t.toLowerCase();
  if (l.contains('pick another model') || l.contains('settings, providers')) return t; // already friendly
  if (l.contains('endpoint is unavailable') || l.contains('upstream request failed')) {
    return 'The model\'s provider is unavailable right now ("${_clip(t)}"). '
        'This comes from the OpenCode Zen/Go service, not from Mark. Pick another model, '
        'or connect your own provider key in Settings, Providers.';
  }
  if (l.contains('model not found') || l.contains('modelnotfound') || l.contains('model_not_supported') ||
      l.contains('requested model is not supported') || l.contains('unknown model')) {
    return 'This model isn\'t available for your account ("${_clip(t)}"). Pick another model.';
  }
  if (l.contains('rate limit') || l.contains('429') || l.contains('too many requests')) {
    return 'The provider is rate limiting requests ("${_clip(t)}"). Wait a moment or pick another model.';
  }
  if (l.contains('401') || l.contains('unauthorized') || l.contains('invalid api key') || l.contains('authentication')) {
    return 'The provider rejected the key ("${_clip(t)}"). Reconnect it in Settings, Providers.';
  }
  return t;
}

/// True for errors OpenCode keeps retrying that will not fix themselves soon.
bool isProviderOutage(String raw) {
  final l = raw.toLowerCase();
  return l.contains('endpoint is unavailable') || l.contains('upstream request failed');
}

String _clip(String s) => s.length > 140 ? '${s.substring(0, 140)}…' : s;
