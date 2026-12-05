import 'package:budget/struct/syncPending.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:budget/database/tables.dart' hide Transaction;
import 'package:budget/firebase_options.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/firebaseSyncConfig.dart';
import 'package:budget/struct/firebaseSyncTransport.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:budget/widgets/globalSnackbar.dart';
export 'package:budget/struct/firebaseSyncTransport.dart'
    show FirebaseSyncException;
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/walletEntry.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Sync through your own Firebase project (works on the free Spark plan)
//
// How it works
//  - You sign in with an email and password (Firebase Authentication).
//  - When you press "Sync now", this device uploads a compressed copy of its
//    database to Cloud Firestore, cut into chunks:
//        users/{uid}/devices/{deviceId}                 <- details of the copy
//        users/{uid}/devices/{deviceId}/chunks/{a_0000} <- the data
//  - It then downloads the copies of your other devices that changed since
//    the last sync and merges the changes into the local database (newest
//    change wins), using the same merge the app has always used.
//
// Nothing here runs on its own: no sync on launch, none after a change and
// none in the background. Firestore is only contacted from runFirebaseSync.
// ---------------------------------------------------------------------------

// The Google account features of the original app (Google Drive backups,
// Gmail scanning) need the original developer's Google project, so their
// entry points are hidden in this build.
const bool googleAccountFeaturesEnabled = false;

bool firebaseAvailable = false;
bool firebaseSyncRunning = false;

// True when the Firebase project came from a google-services.json that was
// built into the app, false when it was imported inside the app
bool firebaseConfiguredAtBuildTime = false;

// The Firebase project imported inside the app, if any
FirebaseSyncConfig? savedFirebaseSyncConfig;

// The imported project Firebase was started with in this run of the app.
// Firebase cannot switch projects while running, so this stays set even
// after disconnecting.
FirebaseSyncConfig? _activeFirebaseConfig;

FirebaseOptions _optionsFromConfig(FirebaseSyncConfig config) {
  return FirebaseOptions(
    apiKey: config.apiKey,
    appId: config.appId,
    projectId: config.projectId,
    messagingSenderId: config.messagingSenderId,
    storageBucket: config.storageBucket,
  );
}

void _firebaseReady() {
  // Do not keep a second copy of the data in Firestore's offline cache,
  // and never queue writes to be sent later on their own
  fs.FirebaseFirestore.instance.settings =
      const fs.Settings(persistenceEnabled: false);
  firebaseAvailable = true;
}

// Called once when the app starts. Connects to, in order of preference:
//  1. a Firebase project built into the app (google-services.json on Android,
//     firebase_options.dart on web and iOS), if there is one
//  2. the Firebase project imported inside the app (More > Sync)
// If there is neither, the app runs without sync until one is imported.
Future<void> initializeFirebase() async {
  try {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.iOS) {
      if (DefaultFirebaseOptions.isConfigured) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        firebaseConfiguredAtBuildTime = true;
      }
    } else {
      await Firebase.initializeApp();
      firebaseConfiguredAtBuildTime = true;
    }
  } catch (e) {
    print("No Firebase project is built into the app: " + e.toString());
    firebaseConfiguredAtBuildTime = false;
  }

  try {
    if (firebaseConfiguredAtBuildTime == false) {
      SharedPreferences preferences = await SharedPreferences.getInstance();
      savedFirebaseSyncConfig = FirebaseSyncConfig.decode(
          preferences.getString(firebaseSyncConfigKey));
      if (savedFirebaseSyncConfig == null) {
        print("No Firebase project has been set up for sync yet");
        return;
      }
      await Firebase.initializeApp(
        options: _optionsFromConfig(savedFirebaseSyncConfig!),
      );
      _activeFirebaseConfig = savedFirebaseSyncConfig;
    }
    _firebaseReady();
  } catch (e) {
    print("Firebase is not available: " + e.toString());
    firebaseAvailable = false;
  }
}

// Connects the app to the Firebase project described by a google-services.json
// file and remembers it. Throws FirebaseSyncConfigException or
// FirebaseSyncException with a readable message if that is not possible.
Future<void> setUpFirebaseSync(String googleServicesJson) async {
  if (firebaseAvailable)
    throw FirebaseSyncException(
        "Sync is already set up. Remove the current setup first.");
  FirebaseSyncConfig config = FirebaseSyncConfig.fromGoogleServicesJson(
    googleServicesJson,
    packageName: "com.budget.tracker_app",
  );
  try {
    // Do not ask Firebase which apps exist here: on the web that fails until
    // the first app has been created
    if (_activeFirebaseConfig == null) {
      await Firebase.initializeApp(options: _optionsFromConfig(config));
      _activeFirebaseConfig = config;
    } else if (_activeFirebaseConfig!.projectId != config.projectId ||
        _activeFirebaseConfig!.appId != config.appId) {
      // A different project was connected earlier in this run of the app.
      // Firebase cannot switch projects while running, so save and restart.
      SharedPreferences preferences = await SharedPreferences.getInstance();
      await preferences.setString(firebaseSyncConfigKey, config.encode());
      throw FirebaseSyncException(
          "Saved. Close the app completely and open it again to finish.");
    }
  } on FirebaseSyncException {
    rethrow;
  } catch (e) {
    print("Could not connect to Firebase: " + e.toString());
    throw FirebaseSyncException(
        "Could not connect to this Firebase project: " + e.toString());
  }
  SharedPreferences preferences = await SharedPreferences.getInstance();
  await preferences.setString(firebaseSyncConfigKey, config.encode());
  savedFirebaseSyncConfig = config;
  _firebaseReady();
}

// Forgets the Firebase project imported inside the app. Data on this device
// and in Firebase is left alone. Sync stays off until a project is imported
// again; the app has to be restarted before a different one can be used.
Future<void> removeFirebaseSyncSetup() async {
  if (firebaseConfiguredAtBuildTime)
    throw FirebaseSyncException(
        "This Firebase project is built into the app and cannot be removed here.");
  try {
    if (firebaseAvailable) await FirebaseAuth.instance.signOut();
  } catch (e) {
    print("Could not sign out: " + e.toString());
  }
  SharedPreferences preferences = await SharedPreferences.getInstance();
  await preferences.remove(firebaseSyncConfigKey);
  savedFirebaseSyncConfig = null;
  firebaseAvailable = false;
}

String? get firebaseSyncProjectId {
  if (firebaseAvailable == false) return null;
  if (_activeFirebaseConfig != null) return _activeFirebaseConfig!.projectId;
  try {
    return Firebase.app().options.projectId;
  } catch (e) {
    return null;
  }
}

class FirebaseSyncResult {
  FirebaseSyncResult({
    required this.uploaded,
    required this.devicesMerged,
    required this.changesApplied,
    required this.warnings,
  });
  final bool uploaded;
  final int devicesMerged;
  final int changesApplied;
  final List<String> warnings;
}

User? get firebaseSyncUser {
  if (firebaseAvailable == false) return null;
  try {
    return FirebaseAuth.instance.currentUser;
  } catch (e) {
    return null;
  }
}

bool get isSignedInToFirebaseSync => firebaseSyncUser != null;

Future<void> firebaseSyncSignIn(String email, String password) async {
  _throwIfUnavailable();
  await FirebaseAuth.instance
      .signInWithEmailAndPassword(email: email.trim(), password: password)
      .timeout(syncNetworkTimeout);
}

Future<void> firebaseSyncCreateAccount(String email, String password) async {
  _throwIfUnavailable();
  await FirebaseAuth.instance
      .createUserWithEmailAndPassword(email: email.trim(), password: password)
      .timeout(syncNetworkTimeout);
}

Future<void> firebaseSyncSendPasswordReset(String email) async {
  _throwIfUnavailable();
  await FirebaseAuth.instance
      .sendPasswordResetEmail(email: email.trim())
      .timeout(syncNetworkTimeout);
}

Future<void> firebaseSyncSignOut() async {
  _throwIfUnavailable();
  await FirebaseAuth.instance.signOut();
}

void _throwIfUnavailable() {
  if (firebaseAvailable == false)
    throw FirebaseSyncException(
        "Sync is not set up yet. Open More > Sync and import your google-services.json.");
}

String firebaseErrorMessage(Object error) {
  if (error is FirebaseSyncException) return error.message;
  if (error is TimeoutException)
    return "The connection timed out. Check your internet connection and try again.";
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case "invalid-email":
        return "That email address is not valid.";
      case "user-disabled":
        return "This account has been disabled.";
      case "user-not-found":
      case "wrong-password":
      case "invalid-credential":
      case "INVALID_LOGIN_CREDENTIALS":
        return "Wrong email or password.";
      case "email-already-in-use":
        return "An account with this email already exists. Sign in instead.";
      case "weak-password":
        return "Choose a password with at least 6 characters.";
      case "operation-not-allowed":
        return "Email/Password sign-in is not enabled in your Firebase project (Authentication > Sign-in method).";
      case "network-request-failed":
        return "No internet connection.";
      case "too-many-requests":
        return "Too many attempts. Try again in a few minutes.";
    }
    return error.message ?? error.code;
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case "permission-denied":
        return "Firestore refused access. Publish the security rules from firestore.rules in your Firebase project.";
      case "unavailable":
        return "Could not reach Firebase. Check your internet connection and try again.";
      case "resource-exhausted":
        return "Your Firebase project has used up its free quota for today. Try again tomorrow.";
      case "not-found":
        return "Cloud Firestore has not been created in your Firebase project yet (Build > Firestore Database > Create database).";
    }
    return error.message ?? error.code;
  }
  return error.toString();
}

// Each Firebase account has its own record of when it last merged a device,
// so signing in with another account starts from scratch
String _lastSyncedKey(String uid, String deviceId) {
  return "firebase:" + uid + ":" + deviceId;
}

// The one and only place that talks to Firestore. Called by the Sync now
// button and by the automatic sync (see syncPending.dart).
Future<FirebaseSyncResult> runFirebaseSync(BuildContext context) async {
  _throwIfUnavailable();
  User? user = firebaseSyncUser;
  if (user == null) throw FirebaseSyncException("Sign in to sync");
  if (firebaseSyncRunning)
    throw FirebaseSyncException("A sync is already running");
  if (appStateSettings["previewDemo"] == true)
    throw FirebaseSyncException("Sync is not available in the demo");

  firebaseSyncRunning = true;
  try {
    DateTime syncStarted = DateTime.now();
    fs.CollectionReference<Map<String, dynamic>> devices = fs
        .FirebaseFirestore.instance
        .collection("users")
        .doc(user.uid)
        .collection("devices");

    loadingProgressKey.currentState?.setProgressPercentage(0);

    fs.QuerySnapshot<Map<String, dynamic>> deviceList = await devices
        .get(const fs.GetOptions(source: fs.Source.server))
        .timeout(syncNetworkTimeout);

    Map<String, dynamic>? ownDetails;
    List<fs.QueryDocumentSnapshot<Map<String, dynamic>>> otherDevices = [];
    for (fs.QueryDocumentSnapshot<Map<String, dynamic>> device
        in deviceList.docs) {
      if (device.id == clientID)
        ownDetails = device.data();
      else
        otherDevices.add(device);
    }

    // 1. Upload this device's data
    // The time is taken before the database is read: anything changed after
    // this moment is picked up the next time this device uploads
    DateTime snapshotTime = DateTime.now();
    DBFileInfo dbFileInfo = await getCurrentDBFileInfo();
    bool uploaded = await uploadSnapshot(
      devices.doc(clientID),
      ownDetails,
      dbBytes: Uint8List.fromList(List<int>.from(dbFileInfo.dbFileBytes)),
      snapshotTime: snapshotTime,
      deviceName: getCurrentDeviceName(),
      schemaVersion: schemaVersionGlobal,
      onProgress: (fraction) => loadingProgressKey.currentState
          ?.setProgressPercentage(0.5 * fraction),
    );
    loadingProgressKey.currentState?.setProgressPercentage(0.5);

    // 2. Download what changed on the other devices
    List<SyncLog> syncLogs = [];
    Map<String, DateTime> devicesMerged = {};
    List<String> warnings = [];
    int deviceIndex = 0;
    for (fs.QueryDocumentSnapshot<Map<String, dynamic>> device
        in otherDevices) {
      deviceIndex++;
      Map<String, dynamic> details = device.data();
      String deviceName = (details["name"] ?? device.id).toString();
      String lastSyncedKey = _lastSyncedKey(user.uid, device.id);
      DateTime lastSynced = await getDateOfLastSyncedWithClient(lastSyncedKey);
      DateTime updatedAt = syncDateFromMillis(details["updatedAt"]);

      if (hasLiveSnapshot(details) && updatedAt.isAfter(lastSynced)) {
        try {
          Uint8List snapshot =
              await downloadSnapshot(devices.doc(device.id), details);
          syncLogs
              .addAll(await collectSyncLogsFromSnapshot(snapshot, lastSynced));
          devicesMerged[lastSyncedKey] = updatedAt;
        } catch (e) {
          print("Firebase sync: could not read " +
              device.id +
              ": " +
              e.toString());
          if (e is FirebaseSyncException) {
            warnings.add(deviceName + ": " + e.message);
          } else if (e is FirebaseException || e is TimeoutException) {
            // A network or permission problem, no point in continuing
            rethrow;
          } else if (syncIntOrZero(details["schemaVersion"]) >
              schemaVersionGlobal) {
            warnings.add(deviceName +
                ": uses a newer version of the app, update this device to sync with it");
          } else {
            warnings.add(deviceName + ": " + e.toString());
          }
        }
      }
      loadingProgressKey.currentState?.setProgressPercentage(
          0.5 + 0.45 * deviceIndex / otherDevices.length);
    }

    // 3. Merge into the local database
    if (syncLogs.isNotEmpty) await database.processSyncLogs(syncLogs);
    for (String key in devicesMerged.keys) {
      await setDateOfLastSyncedWithClient(key, devicesMerged[key]!);
    }

    try {
      await database.getWalletInstance(appStateSettings["selectedWalletPk"]);
    } catch (e) {
      print("Selected wallet not found: " + e.toString());
      await setPrimaryWallet((await database.getAllWallets())[0].walletPk);
    }

    await updateSettings(
      "lastSynced",
      syncStarted.toString(),
      pagesNeedingRefresh: [],
      updateGlobalState: getIsFullScreen(context) ? true : false,
    );

    markSyncPendingCleared();
    return FirebaseSyncResult(
      uploaded: uploaded,
      devicesMerged: devicesMerged.length,
      changesApplied: syncLogs.length,
      warnings: warnings,
    );
  } finally {
    firebaseSyncRunning = false;
    loadingProgressKey.currentState?.setProgressPercentage(1);
  }
}

// Runs a sync and tells the user how it went. Returns true if it worked.
Future<bool> runFirebaseSyncWithFeedback(BuildContext context) async {
  if (firebaseSyncRunning) return false;
  loadingIndeterminateKey.currentState?.setVisibility(true);
  try {
    FirebaseSyncResult result = await runFirebaseSync(context);
    String description = result.changesApplied == 0
        ? "Everything is up to date"
        : result.changesApplied.toString() +
            (result.changesApplied == 1 ? " change" : " changes") +
            " received from " +
            result.devicesMerged.toString() +
            (result.devicesMerged == 1 ? " device" : " devices");
    if (result.warnings.isNotEmpty)
      description = description + "\n" + result.warnings.join("\n");
    openSnackbar(
      SnackbarMessage(
        title: "synced".tr(),
        description: description,
        icon: result.warnings.isNotEmpty
            ? (appStateSettings["outlinedIcons"]
                ? Icons.sync_problem_outlined
                : Icons.sync_problem_rounded)
            : (appStateSettings["outlinedIcons"]
                ? Icons.cloud_done_outlined
                : Icons.cloud_done_rounded),
        timeout:
            Duration(milliseconds: result.warnings.isNotEmpty ? 7000 : 3500),
      ),
    );
    return true;
  } catch (e) {
    print("Firebase sync failed: " + e.toString());
    openSnackbar(
      SnackbarMessage(
        title: "syncing-failed".tr(),
        description: firebaseErrorMessage(e),
        icon: appStateSettings["outlinedIcons"]
            ? Icons.sync_problem_outlined
            : Icons.sync_problem_rounded,
        timeout: Duration(milliseconds: 7000),
      ),
    );
    return false;
  } finally {
    loadingIndeterminateKey.currentState?.setVisibility(false);
  }
}
