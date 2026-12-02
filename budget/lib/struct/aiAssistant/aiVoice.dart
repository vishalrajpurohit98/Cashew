import 'dart:async';

import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

// Voice for the AI assistant: speech to text with the phone's own speech
// recognition, and spoken replies with the phone's text to speech.

class AiVoice {
  static final SpeechToText _speech = SpeechToText();
  static final FlutterTts _tts = FlutterTts();
  static bool _speechReady = false;
  static bool _ttsReady = false;

  // The listen currently waiting for a result, if any
  static void Function(String status)? _onStatus;
  static void Function(String error)? _onError;

  static bool get isListening => _speech.isListening;

  static Future<bool> _initSpeech() async {
    if (_speechReady) return true;
    _speechReady = await _speech.initialize(
      onStatus: (status) => _onStatus?.call(status),
      onError: (error) => _onError?.call(error.errorMsg),
    );
    return _speechReady;
  }

  static String? get _localeId {
    String locale = AiSettings.voiceLocale;
    return locale == "" ? null : locale;
  }

  /// Listens until the user stops talking. Returns what was said, or null if
  /// nothing was heard. [onPartial] gets the words as they are recognised.
  static Future<String?> listenOnce({
    Duration listenFor = const Duration(seconds: 20),
    Duration pauseFor = const Duration(seconds: 3),
    void Function(String words)? onPartial,
  }) async {
    if (!await _initSpeech())
      throw AiException(
          "Speech recognition is not available. Allow microphone access for Cashew, and make sure Google's speech services are installed.");
    await stopSpeaking();
    if (_speech.isListening) await _speech.stop();

    Completer<String?> done = Completer();
    String heard = "";
    void finish() {
      if (!done.isCompleted)
        done.complete(heard.trim() == "" ? null : heard.trim());
    }

    _onStatus = (status) {
      if (status == SpeechToText.doneStatus ||
          status == SpeechToText.notListeningStatus) {
        // The final result can arrive just after the status changes
        Future.delayed(Duration(milliseconds: 400), finish);
      }
    };
    _onError = (error) {
      if (error.contains("no_match") || error.contains("speech_timeout")) {
        finish();
      } else if (!done.isCompleted) {
        done.completeError(AiException(error.contains("permission")
            ? "Microphone permission is needed for voice input"
            : "Voice input stopped: " + error));
      }
    };

    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        heard = result.recognizedWords;
        onPartial?.call(heard);
        if (result.finalResult) finish();
      },
      listenFor: listenFor,
      pauseFor: pauseFor,
      localeId: _localeId,
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
      ),
    );
    return done.future.timeout(listenFor + Duration(seconds: 5),
        onTimeout: () => heard.trim() == "" ? null : heard.trim());
  }

  static Future<void> stopListening() async {
    if (_speech.isListening) await _speech.stop();
  }

  static Future<void> speak(String text) async {
    if (text.trim() == "") return;
    try {
      if (!_ttsReady) {
        await _tts.awaitSpeakCompletion(true);
        _ttsReady = true;
      }
      await _tts
          .setLanguage(AiSettings.voiceLocale == "hi_IN" ? "hi-IN" : "en-IN");
      await _tts.speak(text);
    } catch (e) {
      print("Text to speech failed: " + e.toString());
    }
  }

  static Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
