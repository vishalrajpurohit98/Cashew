// Warns before the browser tab is closed or reloaded (web only)
export 'leaveGuardStub.dart' if (dart.library.html) 'leaveGuardWeb.dart';
