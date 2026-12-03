// Not on the web: the speech_to_text plugin is used instead
class BrowserSpeech {
  static bool get supported => false;
  static void start({
    String? lang,
    bool continuous = false,
    required void Function() onStarted,
    required void Function(String words) onWords,
    required void Function() onEnd,
    required void Function(String code) onError,
  }) {}
  static void stop() {}
  static void abort() {}
}
