import 'package:budget/struct/languageMap.dart';
import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/firebaseSync.dart';
import 'package:budget/struct/leaveGuard/leaveGuard.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';

// Keeps track of whether this device has changes that have not been synced.
// With "Sync automatically" on (the default) the app syncs on open, when it
// comes back from the background and ~10 s after the last change. If that
// fails (offline) or it is off, the app reminds you: a dot on the home screen
// sync button, a warning before leaving, and a notification when the app is
// left in the background with unsynced changes.

final ValueNotifier<bool> syncPendingNotifier = ValueNotifier(false);
StreamSubscription? _changes;
DateTime _ignoreChangesUntil = DateTime(0);
bool _reminderShown = false;
const int _reminderNotificationId = 4242;

/// Whether to remind the user: there are changes and sync is set up
bool get shouldWarnAboutPendingSync =>
    syncPendingNotifier.value && isSignedInToFirebaseSync;

void startTrackingSyncPending() {
  if (_changes != null) return;
  syncPendingNotifier.value = sharedPreferences.getBool("syncPending") ?? false;
  // Every table reports once when first watched: those aren't changes
  _ignoreChangesUntil = DateTime.now().add(Duration(seconds: 5));
  _changes = database.watchAllForAutoSync().listen((_) {
    if (firebaseSyncRunning) return;
    if (DateTime.now().isBefore(_ignoreChangesUntil)) return;
    if (appStateSettings["previewDemo"] == true) return;
    _setPending(true);
    _scheduleAutoSync(Duration(seconds: 10));
  });
  // Bring in other devices' changes shortly after opening
  _scheduleAutoSync(Duration(seconds: 6));
  installLeaveGuard(
    shouldWarn: () => shouldWarnAboutPendingSync,
    message: "You have changes that are not synced yet.",
  );
}

/// Call after a successful sync
void markSyncPendingCleared() {
  // Writing the changes from other devices also triggers the watchers
  _ignoreChangesUntil = DateTime.now().add(Duration(seconds: 3));
  _setPending(false);
  _reminderShown = false;
  _cancelReminder();
}

void _setPending(bool pending) {
  if (syncPendingNotifier.value == pending) return;
  syncPendingNotifier.value = pending;
  sharedPreferences.setBool("syncPending", pending);
}

bool get autoSyncEnabled =>
    appStateSettings["autoSyncFirebase"] != false &&
    appStateSettings["previewDemo"] != true;

Timer? _autoSyncTimer;
DateTime _lastAutoSync = DateTime(0);

void _scheduleAutoSync(Duration delay) {
  if (!autoSyncEnabled) return;
  _autoSyncTimer?.cancel();
  _autoSyncTimer = Timer(delay, autoSyncNow);
}

/// A quiet sync: no message unless changes arrived from other devices.
/// If it fails (offline, signed out) the change stays pending.
Future<void> autoSyncNow() async {
  _autoSyncTimer?.cancel();
  if (!autoSyncEnabled || !isSignedInToFirebaseSync || firebaseSyncRunning)
    return;
  BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  _lastAutoSync = DateTime.now();
  try {
    FirebaseSyncResult result = await runFirebaseSync(context);
    if (result.changesApplied > 0)
      openSnackbar(SnackbarMessage(
        title: "Synced",
        description: result.changesApplied.toString() +
            (result.changesApplied == 1 ? " change" : " changes") +
            " from your other devices",
        icon: Icons.cloud_done_rounded,
      ));
  } catch (e) {
    print("Automatic sync: " + e.toString());
  }
}

/// Coming back to the app: sync if it has been a couple of minutes
void autoSyncOnResume() {
  if (DateTime.now().difference(_lastAutoSync) > Duration(minutes: 2) ||
      syncPendingNotifier.value) _scheduleAutoSync(Duration(seconds: 1));
}

/// When the app goes to the background with unsynced changes (Android)
Future<void> remindAboutPendingSyncInBackground() async {
  if (syncPendingNotifier.value && autoSyncEnabled) await autoSyncNow();
  if (kIsWeb || !shouldWarnAboutPendingSync || _reminderShown) return;
  _reminderShown = true;
  try {
    await flutterLocalNotificationsPlugin.show(
      _reminderNotificationId,
      "Changes not synced",
      "Open " + globalAppName + " and tap Sync so your other devices get them.",
      NotificationDetails(
        android: AndroidNotificationDetails(
          'syncReminders',
          'Sync reminders',
          channelDescription: 'Reminds you when changes have not been synced',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
      payload: "syncPending",
    );
  } catch (e) {
    print("Could not show the sync reminder: " + e.toString());
  }
}

Future<void> _cancelReminder() async {
  if (kIsWeb) return;
  try {
    await flutterLocalNotificationsPlugin.cancel(_reminderNotificationId);
  } catch (_) {}
}

/// Asks before leaving the app with unsynced changes. Returns true to leave.
Future<bool> confirmLeavingWithPendingSync(BuildContext context,
    {required Future<bool> Function() syncNow}) async {
  if (!shouldWarnAboutPendingSync) return true;
  String? choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.sync_problem_rounded),
      title: Text("Sync pending"),
      content: Text(
          "Some changes on this device haven't been synced yet. Sync now so your other devices get them?"),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop("leave"),
            child: Text("Leave anyway")),
        TextButton(
            onPressed: () => Navigator.of(context).pop("stay"),
            child: Text("Stay")),
        FilledButton(
            onPressed: () => Navigator.of(context).pop("sync"),
            child: Text("Sync now")),
      ],
    ),
  );
  if (choice == "sync") {
    await syncNow();
    return false;
  }
  return choice == "leave";
}
