import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase configuration for YOUR OWN Firebase project.
///
/// Android does not use this file: it reads `android/app/google-services.json`
/// (download it from the Firebase console, see SETUP.md).
///
/// Fill in [web] and/or [ios] only if you build for those platforms. The
/// values are in the Firebase console under Project settings > Your apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are only used on web and iOS.',
        );
    }
  }

  /// Whether the options for the current platform have been filled in
  static bool get isConfigured {
    if (kIsWeb) return web.apiKey != '' && web.projectId != '';
    if (defaultTargetPlatform == TargetPlatform.iOS)
      return ios.apiKey != '' && ios.projectId != '';
    return false;
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: '',
    appId: '',
    messagingSenderId: '',
    projectId: '',
    authDomain: '',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: '',
    appId: '',
    messagingSenderId: '',
    projectId: '',
    iosClientId: '',
    iosBundleId: '',
  );
}
