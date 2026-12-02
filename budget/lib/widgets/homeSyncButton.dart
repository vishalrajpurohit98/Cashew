import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/firebaseSyncPage.dart';
import 'package:budget/struct/firebaseSync.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/struct/syncPending.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

// Sync button for the top of the home screen. Shows "Sync now" with a dot
// when this device has changes that haven't been synced.
class HomeSyncButton extends StatefulWidget {
  const HomeSyncButton({super.key});

  @override
  State<HomeSyncButton> createState() => _HomeSyncButtonState();
}

class _HomeSyncButtonState extends State<HomeSyncButton> {
  bool syncing = false;

  Future<void> _onTap() async {
    if (syncing) return;
    if (!isSignedInToFirebaseSync) {
      await pushRoute(context, FirebaseSyncPage());
      if (mounted) setState(() {});
      return;
    }
    setState(() => syncing = true);
    await runFirebaseSyncWithFeedback(context);
    if (mounted) setState(() => syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!firebaseAvailable) return SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: syncPendingNotifier,
      builder: (context, pending, _) {
        bool signedIn = isSignedInToFirebaseSync;
        bool attention = pending || !signedIn;
        ColorScheme scheme = Theme.of(context).colorScheme;
        Color background =
            attention ? scheme.primary : getColor(context, "lightDarkAccent");
        Color foreground = attention
            ? scheme.onPrimary
            : getColor(context, "black").withOpacity(0.75);
        DateTime? lastSynced = getTimeLastSynced();
        String label = syncing
            ? "Syncing…"
            : !signedIn
                ? "Set up sync"
                : pending
                    ? "Sync now"
                    : "Synced";
        String tooltip = !signedIn
            ? "Sync is not set up"
            : (pending ? "Changes waiting to sync. " : "") +
                "Last synced " +
                (lastSynced == null ? "never" : getTimeAgo(lastSynced));

        return Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: Tappable(
              color: background,
              borderRadius: 30,
              onTap: _onTap,
              onLongPress: () => pushRoute(context, FirebaseSyncPage()),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    syncing
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: foreground),
                          )
                        : Icon(
                            pending
                                ? Icons.sync_rounded
                                : signedIn
                                    ? (appStateSettings["outlinedIcons"]
                                        ? Icons.cloud_done_outlined
                                        : Icons.cloud_done_rounded)
                                    : Icons.cloud_off_rounded,
                            size: 18,
                            color: foreground,
                          ),
                    SizedBox(width: 6),
                    TextFont(
                      text: label,
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      textColor: foreground,
                    ),
                    if (pending && signedIn && !syncing) ...[
                      SizedBox(width: 6),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: getColor(context, "warningOrange"),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
