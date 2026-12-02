import 'dart:async';

import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/aiAssistant/browserSpeech/browserSpeech.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

// Voice for the AI assistant: speech to text with the phone's (or browser's)
// own speech recognition, and spoken replies with its text to speech.
//
// Listening always ends: when the user stops talking, when Stop is pressed,
// on any error, if the microphone never starts, and after a hard time limit.

class _ListenSession {
  final Completer<String?> done = Completer();
  String heard = "";
  bool started = false;

  void finish() {
    if (!done.isCompleted)
      done.complete(heard.trim() == "" ? null : heard.trim());
  }

  void fail(Object error) {
    if (!done.isCompleted) done.completeError(error);
  }
}

class AiVoice {
  static final SpeechToText _speech = SpeechToText();
  static final FlutterTts _tts = FlutterTts();
  static bool _speechReady = false;
  static bool _ttsReady = false;
  static _ListenSession? _session;

  static Future<bool> _initSpeech() async {
    if (_speechReady) return true;
    try {
      _speechReady = await _speech
          .initialize(
            onStatus: (status) => _handleStatus(status),
            onError: (error) => _handleError(error.errorMsg),
          )
          .timeout(Duration(seconds: 8), onTimeout: () => false);
    } catch (e) {
      print("Speech recognition could not start: " + e.toString());
      _speechReady = false;
    }
    return _speechReady;
  }

  static void _handleStatus(String status) {
    _ListenSession? session = _session;
    if (session == null) return;
    if (status == SpeechToText.listeningStatus) {
      session.started = true;
      return;
    }
    // An "ended" status before this attempt started belongs to the previous one
    if (!session.started) return;
    if (status == SpeechToText.doneStatus ||
        status == SpeechToText.notListeningStatus ||
        status == "doneNoResult") {
      // The final words can arrive just after the status changes
      Future.delayed(Duration(milliseconds: 400), session.finish);
    }
  }

  static void _handleError(String error) {
    _ListenSession? session = _session;
    if (session == null) return;
    AiException? problem = _problemFor(error);
    if (problem == null) {
      session.finish();
    } else {
      session.fail(problem);
    }
  }

  /// What to tell the user about a speech error; null means just stop
  static AiException? _problemFor(String error) {
    String lower = error.toLowerCase();
    if (lower.contains("no_match") ||
        lower.contains("no-speech") ||
        lower.contains("speech_timeout") ||
        lower.contains("aborted")) {
      return null;
    } else if (lower.contains("permission") || lower.contains("not-allowed")) {
      return (AiException(
          "Microphone access is blocked. Allow the microphone for Cashew and try again."));
    } else if (lower.contains("audio-capture") ||
        lower.contains("error_audio")) {
      return (AiException(
          "No microphone was found, or another app is using it."));
    } else if (lower.contains("network") || lower.contains("server")) {
      return (AiException(kIsWeb
          ? "Your browser's speech service could not be reached. Voice input works best in Chrome or Edge."
          : "Google's speech service could not be reached. Check your internet connection."));
    } else if (lower.contains("not supported") ||
        lower.contains("not_supported") ||
        lower.contains("language")) {
      return (AiException(
          "Voice input in this language isn't supported here. Change the voice language in AI settings."));
    } else {
      return (AiException("Voice input stopped (" + error + ")"));
    }
  }

  static String? get _localeId {
    String locale = AiSettings.voiceLocale;
    if (locale == "") return null;
    // Browsers expect "en-IN", Android's recogniser accepts "en_IN"
    return kIsWeb ? locale.replaceAll("_", "-") : locale;
  }

  static bool get isListening => _session != null;

  /// Listens until the user stops talking. Returns what was said, or null if
  /// nothing was heard. [onPartial] gets the words as they are recognised.
  static Future<String?> listenOnce({
    Duration listenFor = const Duration(seconds: 20),
    Duration pauseFor = const Duration(seconds: 3),
    void Function(String words)? onPartial,
  }) async {
    if (kIsWeb)
      return _listenInBrowser(listenFor: listenFor, onPartial: onPartial);
    if (!await _initSpeech())
      throw AiException(kIsWeb
          ? "Voice input isn't available in this browser. Try Chrome or Edge, and allow the microphone."
          : "Voice input isn't available. Allow microphone access for Cashew and make sure the Google app (speech services) is installed and enabled.");

    // Never wait on the speech engine: if it hangs, listening still starts
    unawaited(stopSpeaking());
    await _cancelEngine();

    _ListenSession session = _ListenSession();
    _session = session;
    Timer? watchdog;
    try {
      // listen() returns nothing useful in this plugin version; a timeout
      // means the recogniser never answered
      bool started = true;
      try {
        await _speech
            .listen(
              onResult: (SpeechRecognitionResult result) {
                if (_session != session) return;
                session.started = true;
                session.heard = result.recognizedWords;
                onPartial?.call(session.heard);
                if (result.finalResult) session.finish();
              },
              listenFor: listenFor,
              pauseFor: pauseFor,
              localeId: _localeId,
              listenOptions: SpeechListenOptions(
                partialResults: true,
                cancelOnError: true,
                listenMode: ListenMode.dictation,
              ),
            )
            .timeout(Duration(seconds: 5));
      } on TimeoutException {
        started = false;
      } catch (e) {
        throw AiException("The microphone didn't start: " + e.toString());
      }
      if (started == false && !session.done.isCompleted) {
        throw AiException(
            "The microphone didn't start. Close other apps using it and try again.");
      }

      // If the microphone never reports that it is listening, give up
      watchdog = Timer(Duration(seconds: 7), () {
        if (!session.started && session.heard == "") {
          _cancelEngine();
          session.fail(AiException(
              "The microphone didn't start listening. Check that Cashew may use the microphone, then try again."));
        }
      });

      return await session.done.future.timeout(
        listenFor + Duration(seconds: 3),
        onTimeout: () {
          _stopEngine();
          return session.heard.trim() == "" ? null : session.heard.trim();
        },
      );
    } finally {
      watchdog?.cancel();
      if (_session == session) _session = null;
      _stopEngine();
    }
  }

  static Future<String?> _listenInBrowser({
    required Duration listenFor,
    void Function(String words)? onPartial,
  }) async {
    if (!BrowserSpeech.supported)
      throw AiException(
          "Voice input isn't available in this browser. Try Chrome or Edge, and allow the microphone.");
    unawaited(stopSpeaking());
    _ListenSession? previous = _session;
    previous?.finish();

    _ListenSession session = _ListenSession();
    _session = session;
    Timer? watchdog;
    try {
      try {
        BrowserSpeech.start(
          lang: _localeId,
          onStarted: () => session.started = true,
          onWords: (words) {
            session.started = true;
            session.heard = words;
            onPartial?.call(words);
          },
          // The browser stops by itself after a short pause in speech
          onEnd: () =>
              Future.delayed(Duration(milliseconds: 150), session.finish),
          onError: (code) {
            AiException? problem = _problemFor(code);
            if (problem == null) {
              session.finish();
            } else {
              session.fail(problem);
            }
          },
        );
      } catch (e) {
        BrowserSpeech.abort();
        throw AiException(
            "The microphone didn't start. Reload the page and try again.");
      }

      watchdog = Timer(Duration(seconds: 7), () {
        if (!session.started && session.heard == "") {
          BrowserSpeech.abort();
          session.fail(AiException(
              "The microphone didn't start listening. Allow the microphone for this site, then try again."));
        }
      });

      return await session.done.future.timeout(
        listenFor + Duration(seconds: 2),
        onTimeout: () {
          BrowserSpeech.stop();
          return session.heard.trim() == "" ? null : session.heard.trim();
        },
      );
    } finally {
      watchdog?.cancel();
      if (_session == session) {
        _session = null;
        BrowserSpeech.abort();
      }
    }
  }

  /// Stops listening now and keeps whatever was heard so far
  static Future<void> stopListening() async {
    _ListenSession? session = _session;
    if (kIsWeb) {
      BrowserSpeech.stop();
    } else {
      await _stopEngine();
    }
    session?.finish();
  }

  static Future<void> _stopEngine() async {
    try {
      await _speech.stop().timeout(Duration(seconds: 1));
    } catch (_) {}
  }

  static Future<void> _cancelEngine() async {
    try {
      if (_speech.isListening)
        await _speech.cancel().timeout(Duration(seconds: 1));
    } catch (_) {}
  }

  static Future<void> speak(String text) async {
    if (text.trim() == "") return;
    try {
      if (!_ttsReady) {
        await _tts.awaitSpeakCompletion(true).timeout(Duration(seconds: 3));
        _ttsReady = true;
      }
      await _tts
          .setLanguage(AiSettings.voiceLocale == "hi_IN" ? "hi-IN" : "en-IN")
          .timeout(Duration(seconds: 3));
      // Long replies are cut short rather than blocking the conversation
      await _tts.speak(text).timeout(Duration(seconds: 25));
    } catch (e) {
      print("Text to speech failed: " + e.toString());
    }
  }

  static Future<void> stopSpeaking() async {
    try {
      await _tts.stop().timeout(Duration(milliseconds: 800));
    } catch (_) {}
  }
}
