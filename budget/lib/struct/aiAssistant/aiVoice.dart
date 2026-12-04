import 'package:budget/struct/languageMap.dart';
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
// Phones stop recognising after a second or two of silence, which cuts people
// off mid-sentence. So one listening session is made of "rounds": whenever the
// recogniser stops by itself, a new round starts and the words are joined up.
// The session ends only when:
//   - Stop is pressed,
//   - there has been [pauseFor] of silence after the person spoke,
//   - nothing at all was said for [_waitForSpeech],
//   - [listenFor] has passed in total,
//   - or an error that a restart can't fix.

const Duration _waitForSpeech = Duration(seconds: 10);
const int _maxRounds = 40;

class _ListenSession {
  _ListenSession({required this.listenFor, required this.pauseFor});
  final Duration listenFor;
  final Duration pauseFor;
  final Completer<String?> done = Completer();
  final DateTime startedAt = DateTime.now();
  DateTime? lastWordsAt;
  // Words from each round, in order (late results update their own round)
  final List<String> rounds = [];
  int round = -1;
  bool roundActive = false;
  bool started = false;
  bool restarting = false;
  // Stop was pressed: don't start another round
  bool stopping = false;
  Timer? clock;

  bool get isDone => done.isCompleted;

  String get heard =>
      rounds.where((r) => r.trim() != "").map((r) => r.trim()).join(" ");

  int newRound() {
    rounds.add("");
    round = rounds.length - 1;
    return round;
  }

  void setWords(int forRound, String words) {
    if (forRound < 0 || forRound >= rounds.length) return;
    if (words.trim() != "" && words.trim() != rounds[forRound].trim())
      lastWordsAt = DateTime.now();
    rounds[forRound] = words;
  }

  /// Should the session end now because of silence or the time limit?
  bool get timeIsUp {
    DateTime now = DateTime.now();
    if (now.difference(startedAt) >= listenFor) return true;
    if (heard == "") return now.difference(startedAt) >= _waitForSpeech;
    return lastWordsAt != null && now.difference(lastWordsAt!) >= pauseFor;
  }

  void finish() {
    clock?.cancel();
    if (!done.isCompleted)
      done.complete(heard.trim() == "" ? null : heard.trim());
  }

  void fail(Object error) {
    clock?.cancel();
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
    if (session == null || session.isDone) return;
    if (status == SpeechToText.listeningStatus) {
      session.started = true;
      session.roundActive = true;
      return;
    }
    // An "ended" status before this round started belongs to an earlier one
    if (!session.roundActive) return;
    if (status == SpeechToText.doneStatus ||
        status == SpeechToText.notListeningStatus ||
        status == "doneNoResult") {
      session.roundActive = false;
      _roundEnded(session);
    }
  }

  static void _handleError(String error) {
    _ListenSession? session = _session;
    if (session == null || session.isDone) return;
    AiException? problem = _problemFor(error);
    if (problem == null) {
      // Silence or a busy recogniser: just carry on with a new round
      session.roundActive = false;
      _roundEnded(session, delay: Duration(milliseconds: 400));
    } else {
      session.fail(problem);
    }
  }

  /// The recogniser stopped by itself: start another round unless it's time
  /// to finish
  static void _roundEnded(_ListenSession session,
      {Duration delay = const Duration(milliseconds: 200)}) {
    if (session.isDone || session.restarting || session.stopping) return;
    session.restarting = true;
    Future.delayed(delay, () {
      session.restarting = false;
      if (session.isDone || _session != session || session.stopping) return;
      if (session.timeIsUp || session.rounds.length >= _maxRounds) {
        session.finish();
        return;
      }
      _startRound(session);
    });
  }

  /// What to tell the user about a speech error; null means it's harmless
  static AiException? _problemFor(String error) {
    String lower = error.toLowerCase();
    if (lower.contains("no_match") ||
        lower.contains("no-speech") ||
        lower.contains("speech_timeout") ||
        lower.contains("aborted") ||
        lower.contains("busy") ||
        lower.contains("error_client")) {
      return null;
    } else if (lower.contains("permission") || lower.contains("not-allowed")) {
      return (AiException(
          "Microphone access is blocked. Allow the microphone for " +
              globalAppName +
              " and try again."));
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

  static void Function(String words)? _onPartial;

  static void _startRound(_ListenSession session) {
    int round = session.newRound();
    session.roundActive = false;
    if (kIsWeb) {
      try {
        BrowserSpeech.start(
          lang: _localeId,
          // Keep listening through pauses; we decide when to stop
          continuous: true,
          onStarted: () {
            session.started = true;
            session.roundActive = true;
          },
          onWords: (words) {
            if (session.isDone) return;
            session.started = true;
            session.setWords(round, words);
            _onPartial?.call(session.heard);
          },
          onEnd: () {
            session.roundActive = false;
            _roundEnded(session);
          },
          onError: (code) {
            AiException? problem = _problemFor(code);
            if (problem != null) session.fail(problem);
            // harmless errors are followed by onEnd, which starts a new round
          },
        );
      } catch (e) {
        BrowserSpeech.abort();
        if (session.started) {
          _roundEnded(session, delay: Duration(milliseconds: 500));
        } else {
          session.fail(AiException(
              "The microphone didn't start. Reload the page and try again."));
        }
      }
      return;
    }

    Duration left =
        session.listenFor - DateTime.now().difference(session.startedAt);
    if (left < Duration(seconds: 1)) left = Duration(seconds: 1);
    _speech
        .listen(
          onResult: (SpeechRecognitionResult result) {
            if (_session != session || session.isDone) return;
            session.started = true;
            session.setWords(round, result.recognizedWords);
            _onPartial?.call(session.heard);
          },
          listenFor: left,
          // Our own clock decides when a pause is long enough
          pauseFor: Duration(seconds: 30),
          localeId: _localeId,
          listenOptions: SpeechListenOptions(
            partialResults: true,
            cancelOnError: false,
            listenMode: ListenMode.dictation,
          ),
        )
        .timeout(Duration(seconds: 5))
        .catchError((e) {
      if (session.isDone) return;
      if (!session.started) {
        session.fail(AiException(
            "The microphone didn't start. Close other apps using it and try again."));
      } else {
        _roundEnded(session, delay: Duration(milliseconds: 500));
      }
    });
  }

  /// Listens until the person has finished: [pauseFor] of silence after they
  /// spoke, Stop, or [listenFor] in total. Returns what was said, or null if
  /// nothing was heard. [onPartial] gets the words as they are recognised.
  static Future<String?> listenOnce({
    Duration listenFor = const Duration(seconds: 60),
    Duration pauseFor = const Duration(seconds: 4),
    void Function(String words)? onPartial,
  }) async {
    if (kIsWeb) {
      if (!BrowserSpeech.supported)
        throw AiException(
            "Voice input isn't available in this browser. Try Chrome or Edge, and allow the microphone.");
    } else if (!await _initSpeech()) {
      throw AiException(
          "Voice input isn't available. Allow microphone access for " +
              globalAppName +
              " and make sure the Google app (speech services) is installed and enabled.");
    }

    // Never wait on the speech engine: if it hangs, listening still starts
    unawaited(stopSpeaking());
    _session?.finish();
    if (kIsWeb) {
      BrowserSpeech.abort();
    } else {
      await _cancelEngine();
    }

    _ListenSession session =
        _ListenSession(listenFor: listenFor, pauseFor: pauseFor);
    _session = session;
    _onPartial = onPartial;
    Timer? watchdog;
    try {
      _startRound(session);

      // Ends the session on silence or the time limit
      session.clock = Timer.periodic(Duration(milliseconds: 250), (_) {
        if (session.timeIsUp) {
          session.stopping = true;
          session.finish();
        }
      });

      // If the microphone never reports that it is listening, give up
      watchdog = Timer(Duration(seconds: 7), () {
        if (!session.started && session.heard == "") {
          session.fail(AiException(kIsWeb
              ? "The microphone didn't start listening. Allow the microphone for this site, then try again."
              : "The microphone didn't start listening. Check that " +
                  globalAppName +
                  " may use the microphone, then try again."));
        }
      });

      return await session.done.future.timeout(
        listenFor + Duration(seconds: 3),
        onTimeout: () =>
            session.heard.trim() == "" ? null : session.heard.trim(),
      );
    } finally {
      watchdog?.cancel();
      session.clock?.cancel();
      if (_session == session) {
        _session = null;
        _onPartial = null;
      }
      if (kIsWeb) {
        BrowserSpeech.abort();
      } else {
        _stopEngine();
      }
    }
  }

  /// Stops listening now and keeps whatever was heard so far
  static Future<void> stopListening() async {
    _ListenSession? session = _session;
    session?.stopping = true;
    // Give the last words a moment to arrive
    if (kIsWeb) {
      BrowserSpeech.stop();
    } else {
      await _stopEngine();
    }
    await Future.delayed(Duration(milliseconds: 300));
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
