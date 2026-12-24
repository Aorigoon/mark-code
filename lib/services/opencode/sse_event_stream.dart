import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models/models.dart';

/// One parsed Server-Sent Events frame.
class SseFrame {
  final String? event;
  final String data;
  final String? id;
  const SseFrame({this.event, required this.data, this.id});
}

/// Minimal spec-compliant SSE parser (data/event/id fields, comments ignored).
class SseParser {
  SseParser._();

  static Stream<SseFrame> parse(Stream<List<int>> bytes) async* {
    String? event;
    String? id;
    final data = StringBuffer();
    var hasData = false;
    await for (final line in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (hasData) yield SseFrame(event: event, data: data.toString(), id: id);
        event = null;
        data.clear();
        hasData = false;
        continue;
      }
      if (line.startsWith(':')) continue;
      final i = line.indexOf(':');
      final field = i < 0 ? line : line.substring(0, i);
      var value = i < 0 ? '' : line.substring(i + 1);
      if (value.startsWith(' ')) value = value.substring(1);
      switch (field) {
        case 'data':
          if (hasData) data.write('\n');
          data.write(value);
          hasData = true;
        case 'event':
          event = value;
        case 'id':
          id = value;
      }
    }
  }
}

enum SseState { idle, connecting, connected, reconnecting }

/// Long-lived subscription to `GET /event` with exponential-backoff reconnect.
class SseEventStream {
  final Uri Function() uriBuilder;
  final _controller = StreamController<OcEvent>.broadcast();
  final state = ValueNotifier<SseState>(SseState.idle);

  http.Client? _client;
  bool _running = false;
  int _generation = 0;

  SseEventStream(this.uriBuilder);

  Stream<OcEvent> get events => _controller.stream;

  void start() {
    if (_running) return;
    _running = true;
    _loop(++_generation);
  }

  void stop() {
    _running = false;
    _generation++;
    _client?.close();
    _client = null;
    state.value = SseState.idle;
  }

  /// Drop the current connection and reconnect immediately (e.g. base url changed).
  void restart() {
    stop();
    start();
  }

  Future<void> _loop(int gen) async {
    var backoff = const Duration(milliseconds: 500);
    while (_running && gen == _generation) {
      state.value = state.value == SseState.connected ? SseState.reconnecting : SseState.connecting;
      final client = http.Client();
      _client = client;
      try {
        final req = http.Request('GET', uriBuilder())
          ..headers['Accept'] = 'text/event-stream'
          ..headers['Cache-Control'] = 'no-cache';
        final res = await client.send(req).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) throw StateError('SSE HTTP ${res.statusCode}');
        state.value = SseState.connected;
        backoff = const Duration(milliseconds: 500);
        // Heartbeat har 15s aata hai; 40s khaamoshi = connection chup-chaap
        // mar gaya (phone sleep / half-open socket). Timeout par reconnect
        // hota hai aur resync jawab screen par le aata hai — pehle stream
        // hamesha ke liye latki rehti thi aur Working atka rehta tha.
        await for (final frame in SseParser.parse(
            res.stream.timeout(const Duration(seconds: 40)))) {
          if (gen != _generation) break;
          try {
            final event = OcEvent.fromJson(jsonDecode(frame.data));
            if (event.type.isNotEmpty) _controller.add(event);
          } catch (_) {
            // Ignore malformed frames; keep the stream alive.
          }
        }
      } catch (_) {
        // Connection failed or dropped — fall through to backoff.
      } finally {
        client.close();
      }
      if (!_running || gen != _generation) break;
      state.value = SseState.reconnecting;
      await Future.delayed(backoff);
      backoff = Duration(milliseconds: min(backoff.inMilliseconds * 2, 10000));
    }
  }

  void dispose() {
    stop();
    _controller.close();
    state.dispose();
  }
}
