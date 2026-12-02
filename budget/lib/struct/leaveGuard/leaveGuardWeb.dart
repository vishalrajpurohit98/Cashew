import 'dart:html' as html;

bool _installed = false;

/// The browser shows its own "Leave site?" dialog; it does not allow custom text
void installLeaveGuard(
    {required bool Function() shouldWarn, required String message}) {
  if (_installed) return;
  _installed = true;
  html.window.onBeforeUnload.listen((event) {
    if (!shouldWarn()) return;
    event.preventDefault();
    if (event is html.BeforeUnloadEvent) event.returnValue = message;
  });
}
