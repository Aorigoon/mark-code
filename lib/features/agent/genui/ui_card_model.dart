import 'dart:convert';

import '../../../services/opencode/models/models.dart';

/// Generative-UI card convention (see assets/opencode/ui_card.ts and README):
/// `{"ui_card": 1, "type": "...", "title": "...", "description"?, "url"?, "path"?, "provider"?}`
enum UiCardType { connectGithub, connectCloudflare, addApiKey, openPreview, installApk, info }

class UiCardModel {
  final UiCardType type;
  final String title;
  final String? description;
  final String? url;
  final String? path;
  final String? provider;

  const UiCardModel({required this.type, required this.title, this.description, this.url, this.path, this.provider});

  static UiCardType? _type(String s) => switch (s) {
    'connect_github' => UiCardType.connectGithub,
    'connect_cloudflare' => UiCardType.connectCloudflare,
    'add_api_key' => UiCardType.addApiKey,
    'open_preview' => UiCardType.openPreview,
    'install_apk' => UiCardType.installApk,
    'info' => UiCardType.info,
    _ => null,
  };

  static UiCardModel? fromJson(Object? raw) {
    final j = asJson(raw);
    final type = _type(asString(j['type']));
    if (type == null) return null;
    return UiCardModel(
      type: type,
      title: asString(j['title'], 'Action'),
      description: asStringOrNull(j['description']),
      url: asStringOrNull(j['url']),
      path: asStringOrNull(j['path']),
      provider: asStringOrNull(j['provider']),
    );
  }

  /// Parses a tool output string; falls back to the tool input args.
  static UiCardModel? fromToolPart(OcToolPart part) {
    if (part.status != ToolStatus.completed) return null;
    try {
      final card = fromJson(jsonDecode(part.output ?? ''));
      if (card != null) return card;
    } catch (_) {}
    return fromJson(part.input);
  }

  static final _fence = RegExp(r'```ui_card\s*\n([\s\S]*?)\n```');

  /// Splits markdown into plain segments and inline ```ui_card fenced cards.
  static List<({String text, UiCardModel? card})> splitFences(String text) {
    final out = <({String text, UiCardModel? card})>[];
    var last = 0;
    for (final m in _fence.allMatches(text)) {
      UiCardModel? card;
      try {
        card = fromJson(jsonDecode(m.group(1)!));
      } catch (_) {}
      if (card == null) continue;
      out.add((text: text.substring(last, m.start), card: null));
      out.add((text: '', card: card));
      last = m.end;
    }
    out.add((text: text.substring(last), card: null));
    return out.where((s) => s.card != null || s.text.isNotEmpty).toList().ifEmpty(text);
  }
}

extension on List<({String text, UiCardModel? card})> {
  List<({String text, UiCardModel? card})> ifEmpty(String text) => isEmpty ? [(text: text, card: null)] : this;
}
