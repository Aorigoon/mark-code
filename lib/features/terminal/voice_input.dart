import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Speech-to-text dictation shared by the terminal (and reusable elsewhere).
///
/// `start` streams partial transcripts to [onText]; the final transcript is
/// delivered with `isFinal = true`. Listening stops automatically after a
/// pause, or when [stop] is called.
class VoiceInput extends ChangeNotifier {
  VoiceInput({SpeechToText? speech}) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;
  bool _ready = false;
  bool _listening = false;
  double _level = 0;
  String? lastError;

  bool get isListening => _listening;

  /// Normalized 0..1 microphone level while listening (for a small pulse).
  double get level => _level;

  Future<bool> _init() async {
    if (_ready) return true;
    try {
      _ready = await _speech.initialize(
        onStatus: (status) {
          final listening = status == SpeechToText.listeningStatus;
          if (listening != _listening) {
            _listening = listening;
            if (!listening) _level = 0;
            notifyListeners();
          }
        },
        onError: (SpeechRecognitionError e) {
          lastError = _friendly(e.errorMsg);
          _listening = false;
          _level = 0;
          notifyListeners();
        },
      );
    } catch (e) {
      lastError = 'Speech recognition is not available on this device';
      _ready = false;
    }
    return _ready;
  }

  /// Starts dictation. Returns false (and sets [lastError]) when the
  /// microphone permission is denied or no recognizer is installed.
  Future<bool> start(void Function(String text, bool isFinal) onText) async {
    lastError = null;
    if (!await _init()) {
      lastError ??= 'Microphone permission denied or no speech service installed';
      notifyListeners();
      return false;
    }
    if (_speech.isListening) await _speech.stop();
    await _speech.listen(
      onResult: (SpeechRecognitionResult r) => onText(r.recognizedWords, r.finalResult),
      onSoundLevelChange: (db) {
        // Android reports roughly -2..10 dB.
        _level = ((db + 2) / 12).clamp(0.0, 1.0);
        notifyListeners();
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        pauseFor: const Duration(seconds: 4),
        listenFor: const Duration(seconds: 60),
      ),
    );
    _listening = true;
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    if (_speech.isListening) await _speech.stop();
    _listening = false;
    _level = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _speech.cancel();
    super.dispose();
  }

  static String _friendly(String code) => switch (code) {
    'error_no_match' || 'error_speech_timeout' => 'Didn\'t catch that. Tap the mic and try again.',
    'error_permission' || 'error_insufficient_permissions' => 'Microphone permission is needed for voice input',
    'error_network' || 'error_network_timeout' => 'Voice input needs a network connection',
    'error_busy' => 'The speech service is busy. Try again in a moment.',
    _ => 'Voice input error ($code)',
  };
}
