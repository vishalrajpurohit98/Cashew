import 'dart:convert';
import 'dart:io';

import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/firebaseSync.dart';
import 'package:budget/struct/firebaseSyncConfig.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/syncPending.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/viewAllTransactionsButton.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/material.dart';

// Sign in to your own Firebase project. Sync runs automatically (see
// struct/syncPending.dart) and from the "Sync now" button.
class FirebaseSyncPage extends StatefulWidget {
  const FirebaseSyncPage({Key? key}) : super(key: key);

  @override
  State<FirebaseSyncPage> createState() => _FirebaseSyncPageState();
}

class _FirebaseSyncPageState extends State<FirebaseSyncPage> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showError(Object error) {
    openSnackbar(
      SnackbarMessage(
        title: "an-error-occured".tr(),
        description: firebaseErrorMessage(error),
        icon: appStateSettings["outlinedIcons"]
            ? Icons.warning_outlined
            : Icons.warning_rounded,
        timeout: Duration(milliseconds: 6000),
      ),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
    });
    try {
      await action();
    } catch (e) {
      print("Firebase sync page error: " + e.toString());
      _showError(e);
    }
    if (mounted)
      setState(() {
        _busy = false;
      });
    sidebarStateKey.currentState?.refreshState();
  }

  bool _checkFields() {
    if (_emailController.text.trim() == "" || _passwordController.text == "") {
      _showError(
          FirebaseSyncException("Enter your email address and password."));
      return false;
    }
    return true;
  }

  Future<void> _signIn() async {
    if (_checkFields() == false) return;
    await _run(() async {
      await firebaseSyncSignIn(_emailController.text, _passwordController.text);
      _passwordController.clear();
    });
  }

  Future<void> _createAccount() async {
    if (_checkFields() == false) return;
    await _run(() async {
      await firebaseSyncCreateAccount(
          _emailController.text, _passwordController.text);
      _passwordController.clear();
    });
  }

  Future<void> _resetPassword() async {
    if (_emailController.text.trim() == "") {
      _showError(FirebaseSyncException(
          "Enter your email address first, then press this again."));
      return;
    }
    await _run(() async {
      await firebaseSyncSendPasswordReset(_emailController.text);
      openSnackbar(
        SnackbarMessage(
          title: "Password reset email sent",
          description: _emailController.text.trim(),
          icon: appStateSettings["outlinedIcons"]
              ? Icons.mark_email_read_outlined
              : Icons.mark_email_read_rounded,
        ),
      );
    });
  }

  Future<void> _sync() async {
    if (_busy) return;
    setState(() {
      _busy = true;
    });
    await runFirebaseSyncWithFeedback(context);
    if (mounted)
      setState(() {
        _busy = false;
      });
  }

  Future<void> _signOut() async {
    dynamic result = await openPopup(
      context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.logout_outlined
          : Icons.logout_rounded,
      title: "logout".tr(),
      description:
          "Your data stays on this device. It just stops syncing until you sign in again.",
      onCancelLabel: "cancel".tr(),
      onCancel: () => popRoute(context, false),
      onSubmitLabel: "logout".tr(),
      onSubmit: () => popRoute(context, true),
    );
    if (result != true) return;
    await _run(() async {
      await firebaseSyncSignOut();
    });
  }

  Widget _paragraph(String text, {bool faint = true}) {
    return Padding(
      padding:
          const EdgeInsetsDirectional.symmetric(horizontal: 24, vertical: 6),
      child: TextFont(
        text: text,
        fontSize: 14,
        maxLines: 20,
        textAlign: TextAlign.center,
        textColor: faint ? getColor(context, "textLight") : null,
      ),
    );
  }

  // ---- First time setup: connect the app to your Firebase project ----

  Future<void> _connect(String googleServicesJson) async {
    await _run(() async {
      await setUpFirebaseSync(googleServicesJson);
      openSnackbar(
        SnackbarMessage(
          title: "Connected to " + (firebaseSyncProjectId ?? "Firebase"),
          description: "Now create your account or log in",
          icon: appStateSettings["outlinedIcons"]
              ? Icons.cloud_done_outlined
              : Icons.cloud_done_rounded,
        ),
      );
    });
  }

  Future<void> _chooseFile() async {
    if (_busy) return;
    String contents;
    try {
      // No file type filter: some file managers grey out .json files
      FilePickerResult? result =
          await FilePicker.platform.pickFiles(withData: true);
      if (result == null) return;
      List<int>? bytes = result.files.single.bytes;
      if (bytes == null && kIsWeb == false)
        bytes = await File(result.files.single.path ?? "").readAsBytes();
      if (bytes == null) throw FirebaseSyncException("Could not read the file");
      if (bytes.length > 1024 * 1024)
        throw FirebaseSyncException(
            "That file is too large to be a google-services.json file.");
      contents = utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      _showError(e);
      return;
    }
    await _connect(contents);
  }

  Future<void> _pasteFromClipboard() async {
    if (_busy) return;
    ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    String contents = data?.text ?? "";
    if (contents.trim() == "") {
      _showError(FirebaseSyncException(
          "The clipboard is empty. Copy the contents of google-services.json first."));
      return;
    }
    await _connect(contents);
  }

  Future<void> _removeSetup() async {
    dynamic result = await openPopup(
      context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.link_off_outlined
          : Icons.link_off_rounded,
      title: "Disconnect from Firebase?",
      description:
          "Nothing is deleted, on this device or in Firebase. To connect to a different project afterwards, close the app completely and open it again first.",
      onCancelLabel: "cancel".tr(),
      onCancel: () => popRoute(context, false),
      onSubmitLabel: "Disconnect",
      onSubmit: () => popRoute(context, true),
    );
    if (result != true) return;
    await _run(() async {
      await removeFirebaseSyncSetup();
    });
  }

  Widget _step(String number, String title, String detail, {Widget? action}) {
    return Padding(
      padding:
          const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).colorScheme.secondaryContainer,
            ),
            child: TextFont(
              text: number,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              textColor: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 3),
                  child: TextFont(
                    text: title,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    maxLines: 3,
                  ),
                ),
                SizedBox(height: 3),
                TextFont(
                  text: detail,
                  fontSize: 14,
                  maxLines: 20,
                  textColor: getColor(context, "textLight"),
                ),
                if (action != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 8),
                    child: action,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _notAvailable() {
    return [
      SizedBox(height: 6),
      _paragraph(
          "Sync uses your own free Firebase project. Set it up once, in a browser, then connect this app to it."),
      SizedBox(height: 6),
      _step(
        "1",
        "Create a Firebase project",
        "At console.firebase.google.com press Add project. Analytics is not needed and the free Spark plan is enough.",
        action: LowKeyButton(
          onTap: () => copyToClipboard("https://console.firebase.google.com"),
          text: "Copy link",
        ),
      ),
      _step(
        "2",
        "Turn on Email/Password sign-in",
        "Build > Authentication > Get started > Email/Password > Enable > Save.",
      ),
      _step(
        "3",
        "Create the database and protect it",
        "Build > Firestore Database > Create database > production mode. Then open its Rules tab, replace everything with the rules below, and press Publish.",
        action: LowKeyButton(
          onTap: () => copyToClipboard(firebaseSyncSecurityRules),
          text: "Copy rules",
        ),
      ),
      _step(
        "4",
        "Add an Android app and download its file",
        "Project settings (gear icon) > Your apps > Android. Use the package name below, register, and download google-services.json.",
        action: LowKeyButton(
          onTap: () => copyToClipboard("com.budget.tracker_app"),
          text: "Copy package name",
        ),
      ),
      _step(
        "5",
        "Connect this app",
        "Choose the google-services.json you downloaded. On other devices, use the same file.",
      ),
      SizedBox(height: 6),
      Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
        child: Button(
          label: "Choose google-services.json",
          icon: appStateSettings["outlinedIcons"]
              ? Icons.upload_file_outlined
              : Icons.upload_file_rounded,
          expandedLayout: true,
          disabled: _busy,
          onTap: _chooseFile,
        ),
      ),
      SizedBox(height: 10),
      Center(
        child: LowKeyButton(
          onTap: _pasteFromClipboard,
          text: "Paste its contents from the clipboard instead",
        ),
      ),
      SizedBox(height: 14),
      _paragraph(
          "Until then everything else works normally, and your data stays on this device."),
      SizedBox(height: 20),
    ];
  }

  Widget _projectFooter() {
    return Column(
      children: [
        SizedBox(height: 16),
        _paragraph("Firebase project: " + (firebaseSyncProjectId ?? "")),
        if (firebaseConfiguredAtBuildTime == false)
          Center(
            child: LowKeyButton(
              onTap: _removeSetup,
              text: "Disconnect from this project",
            ),
          ),
        SizedBox(height: 20),
      ],
    );
  }

  List<Widget> _signedOut() {
    return [
      SizedBox(height: 10),
      _paragraph(
          "Sign in to sync your data between devices through your own Firebase project."),
      SizedBox(height: 10),
      TextInput(
        labelText: "Email",
        controller: _emailController,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        textCapitalization: TextCapitalization.none,
        textInputAction: TextInputAction.next,
        icon: appStateSettings["outlinedIcons"]
            ? Icons.email_outlined
            : Icons.email_rounded,
      ),
      SizedBox(height: 10),
      TextInput(
        labelText: "Password",
        controller: _passwordController,
        obscureText: true,
        autocorrect: false,
        textCapitalization: TextCapitalization.none,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _signIn(),
        icon: appStateSettings["outlinedIcons"]
            ? Icons.lock_outlined
            : Icons.lock_rounded,
      ),
      SizedBox(height: 18),
      Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
        child: Button(
          label: "login".tr(),
          expandedLayout: true,
          disabled: _busy,
          onTap: _signIn,
        ),
      ),
      SizedBox(height: 10),
      Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
        child: Row(
          children: [
            Expanded(
              child: LowKeyButton(
                onTap: _createAccount,
                text: "Create account",
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: LowKeyButton(
                onTap: _resetPassword,
                text: "Forgot password",
              ),
            ),
          ],
        ),
      ),
      SizedBox(height: 14),
      _paragraph(
          "Use the same email and password on every device you want to keep in sync."),
      _projectFooter(),
    ];
  }

  List<Widget> _signedIn() {
    DateTime? lastSynced = getTimeLastSynced();
    return [
      Padding(
        padding: const EdgeInsetsDirectional.only(top: 24, bottom: 6),
        child: Icon(
          appStateSettings["outlinedIcons"]
              ? Icons.cloud_done_outlined
              : Icons.cloud_done_rounded,
          size: 60,
          color: Theme.of(context).colorScheme.secondary,
        ),
      ),
      _paragraph(firebaseSyncUser?.email ?? "", faint: false),
      _paragraph("synced".tr() +
          " " +
          (lastSynced == null ? "never".tr() : getTimeAgo(lastSynced)) +
          "  ·  " +
          getCurrentDeviceName()),
      SizedBox(height: 14),
      Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
        child: Button(
          label: _busy ? "Syncing..." : "Sync now",
          icon: appStateSettings["outlinedIcons"]
              ? Icons.sync_outlined
              : Icons.sync_rounded,
          expandedLayout: true,
          disabled: _busy,
          onTap: _sync,
        ),
      ),
      SizedBox(height: 10),
      SettingsContainerSwitch(
        title: "Sync automatically",
        description:
            "When the app opens, comes back from the background, and about 10 seconds after a change",
        icon: appStateSettings["outlinedIcons"]
            ? Icons.sync_lock_outlined
            : Icons.autorenew_rounded,
        initialValue: appStateSettings["autoSyncFirebase"] != false,
        onSwitched: (value) async {
          await updateSettings("autoSyncFirebase", value,
              updateGlobalState: false);
          if (value) autoSyncNow();
          setState(() {});
        },
      ),
      SizedBox(height: 6),
      _paragraph(appStateSettings["autoSyncFirebase"] != false
          ? "Each sync uploads this device's data and brings in what changed on your other devices. Sync now forces one straight away."
          : "Sync only runs when you press Sync now. Press it on the device you changed, then on the other one."),
      SizedBox(height: 20),
      Center(
        child: LowKeyButton(
          onTap: _signOut,
          text: "logout".tr(),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      horizontalPaddingConstrained: true,
      dragDownToDismiss: true,
      resizeToAvoidBottomInset: true,
      title: "sync".tr(),
      listWidgets: firebaseAvailable == false
          ? _notAvailable()
          : isSignedInToFirebaseSync
              ? _signedIn()
              : _signedOut(),
    );
  }
}
