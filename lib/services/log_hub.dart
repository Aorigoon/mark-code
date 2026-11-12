import 'package:flutter/foundation.dart';

import '../core/brand.dart';

/// A bounded, listenable buffer of log lines.
class LogBuffer extends ChangeNotifier {
  final String name;
  final int maxLines;
  final List<String> _lines = [];

  /// Rewrites the engine's name to Mark (the engine's own log).
  final bool rebrand;

  LogBuffer(this.name, {this.maxLines = 3000, this.rebrand = false});

  List<String> get lines => List.unmodifiable(_lines);
  int get length => _lines.length;

  static final _ansi = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]');

  void add(String text) {
    var clean = text.replaceAll(_ansi, '').replaceAll('\r', '');
    if (rebrand) clean = brandLog(clean);
    for (final line in clean.split('\n')) {
      if (line.trim().isEmpty) continue;
      _lines.add(line);
    }
    if (_lines.length > maxLines) _lines.removeRange(0, _lines.length - maxLines);
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    notifyListeners();
  }

  String get text => _lines.join('\n');
}

/// Named log channels shown in the Logs screen.
class LogHub {
  LogHub._();
  static final instance = LogHub._();

  static const serverChannel = 'server';
  static const devChannel = 'dev';
  static const buildChannel = 'build';

  final Map<String, LogBuffer> _channels = {};

  LogBuffer channel(String name) =>
      _channels.putIfAbsent(name, () => LogBuffer(name, rebrand: name == serverChannel));

  LogBuffer get server => channel(serverChannel);
  LogBuffer get dev => channel(devChannel);
  LogBuffer get build => channel(buildChannel);
}
