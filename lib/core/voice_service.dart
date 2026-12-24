import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../l10n/app_strings.dart';
import '../security/banking_blocker.dart';

/// Manages on-device STT and TTS for Bengali (`bn-IN`), Hindi (`hi-IN`), and
/// English (`en-IN`). Never speaks text containing OTP / PIN / CVV / MPIN.
class VoiceService {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _sttInitialized = false;
  bool _ttsConfigured = false;
  bool _isListening = false;

  bool get isListening => _isListening;

  Future<bool> initStt() async {
    if (_sttInitialized) return true;
    _sttInitialized = await _stt.initialize(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          _isListening = false;
        }
      },
      onError: (_) {
        _isListening = false;
      },
    );
    return _sttInitialized;
  }

  Future<void> configureTts(AppLanguage language) async {
    try {
      if (!_ttsConfigured) {
        await _tts.setSpeechRate(0.5);
        await _tts.setPitch(1.0);
        await _tts.setVolume(1.0);
        _ttsConfigured = true;
      }
      await _tts.setLanguage(language.sttLocale);
    } catch (_) {
      try {
        await _tts.setLanguage('en-IN');
      } catch (_) {
        // Plugin unavailable (e.g. headless test runner).
      }
    }
  }

  Future<void> startListening({
    required AppLanguage language,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    final ready = await initStt();
    if (!ready) return;
    await stopSpeaking();
    _isListening = true;
    await _stt.listen(
      onResult: (result) {
        onResult(result.recognizedWords, result.finalResult);
        if (result.finalResult) {
          _isListening = false;
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: language.sttLocale,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(seconds: 20),
      ),
    );
  }

  Future<void> stopListening() async {
    _isListening = false;
    if (_sttInitialized) {
      try {
        await _stt.stop();
      } catch (_) {
        // Ignore platform teardown errors.
      }
    }
  }

  /// Speaks a concise reply (trimmed to 2 sentences by default for low latency).
  /// Drops speech entirely if sensitive OTP/PIN/CVV/MPIN text is detected.
  Future<bool> speak(
    String text, {
    required AppLanguage language,
    bool concise = true,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return false;
    if (BankingBlocker.containsSensitiveText(clean).sensitive) {
      return false;
    }

    await configureTts(language);
    final toSpeak = concise ? _trimToTwoSentences(clean) : clean;
    try {
      await _tts.speak(toSpeak);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {
      // Ignore when plugin isn't bound (e.g. tests).
    }
  }

  String _trimToTwoSentences(String text) {
    final parts = text.split(RegExp(r'(?<=[.!?।])\s+'));
    if (parts.length <= 2) return text;
    return '${parts[0]} ${parts[1]}'.trim();
  }
}
