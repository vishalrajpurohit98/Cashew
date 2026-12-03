import 'dart:html' as html;
import 'dart:js_util' as js_util;

// The browser's own speech recognition, with a fresh recogniser for every
// attempt. Reusing one recogniser fails with "recognition has already
// started" when the previous attempt hasn't fully closed, and its late
// "ended" event would cut the new attempt short.
class BrowserSpeech {
  static html.SpeechRecognition? _current;

  static bool get supported => html.SpeechRecognition.supported;

  static void start({
    String? lang,
    bool continuous = false,
    required void Function() onStarted,
    required void Function(String words) onWords,
    required void Function() onEnd,
    required void Function(String code) onError,
  }) {
    abort();
    html.SpeechRecognition recogniser = html.SpeechRecognition();
    _current = recogniser;
    bool isCurrent() => identical(_current, recogniser);

    recogniser.continuous = continuous;
    recogniser.interimResults = true;
    recogniser.maxAlternatives = 1;
    if (lang != null) recogniser.lang = lang;

    recogniser.onStart.listen((_) {
      if (isCurrent()) onStarted();
    });
    recogniser.onResult.listen((event) {
      if (!isCurrent()) return;
      List<String> parts = [];
      for (dynamic result in event.results ?? []) {
        try {
          dynamic alternative = js_util.callMethod(result, 'item', [0]);
          String? transcript =
              js_util.getProperty(alternative, 'transcript') as String?;
          if (transcript != null && transcript.trim() != "")
            parts.add(transcript.trim());
        } catch (_) {}
      }
      onWords(parts.join(" "));
    });
    recogniser.onError.listen((event) {
      if (isCurrent()) onError(event.error ?? "unknown");
    });
    recogniser.onEnd.listen((_) {
      if (!isCurrent()) return;
      _current = null;
      onEnd();
    });
    recogniser.start();
  }

  /// Stops listening and keeps what was heard
  static void stop() {
    try {
      _current?.stop();
    } catch (_) {}
  }

  /// Stops listening and drops the attempt; its events are ignored
  static void abort() {
    html.SpeechRecognition? old = _current;
    _current = null;
    try {
      old?.abort();
    } catch (_) {}
  }
}
