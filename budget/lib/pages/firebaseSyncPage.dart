import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/firebaseSync.dart';
import 'package:budget/struct/settings.dart';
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
import 'package:flutter/material.dart';

// Sign in to your own Firebase project and sync by hand.
// Sync only ever runs when the "Sync now" button is pressed.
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

  List<Widget> _notAvailable() {
    return [
      Padding(
        padding: const EdgeInsetsDirectional.only(top: 30, bottom: 10),
        child: Icon(
          appStateSettings["outlinedIcons"]
              ? Icons.cloud_off_outlined
              : Icons.cloud_off_rounded,
          size: 60,
          color: Theme.of(context).colorScheme.secondary,
        ),
      ),
      _paragraph("Sync is not set up in this build", faint: false),
      _paragraph(
          "This copy of the app was built without a Firebase project. Add your google-services.json and build again - the steps are in SETUP.md in the repository."),
      _paragraph(
          "Everything else works normally, and your data is stored on this device."),
    ];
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
      SizedBox(height: 14),
      _paragraph(
          "Sync only runs when you press this button. It uploads this device's data and brings in what changed on your other devices."),
      _paragraph(
          "To move a change from one device to another: press Sync now on the device you changed, then on the other one."),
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
