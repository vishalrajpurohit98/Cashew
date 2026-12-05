// Kharcha has no paid features. The original app's paywall screens, store
// purchases and donation links were removed; these small stand-ins keep the
// screens that used to check for "Pro" working, and always allow.

import 'package:budget/database/tables.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:flutter/material.dart';

bool hidePremiumPopup() => true;

Future<bool> premiumPopupPushRoute(BuildContext context) async => true;

Future<bool> premiumPopupBudgets(BuildContext context) async => true;

Future<bool> premiumPopupObjectives(BuildContext context,
        {required ObjectiveType objectiveType}) async =>
    true;

Future<bool> premiumPopupPastBudgets(BuildContext context) async => true;

Future<bool> premiumPopupAddTransaction(BuildContext context) async => true;

/// Used to wrap features that were paid; now it just runs [actionAfter]
class LockedFeature extends StatelessWidget {
  const LockedFeature(
      {required this.child, this.actionAfter, this.showLock = false, Key? key})
      : super(key: key);
  final Widget child;
  final Function? actionAfter;
  final bool showLock;

  @override
  Widget build(BuildContext context) {
    return Tappable(
      onTap: () {
        if (actionAfter != null) actionAfter!();
      },
      borderRadius: 20,
      color: Colors.transparent,
      child: IgnorePointer(child: child),
    );
  }
}

/// Used to fade out paid features; now it shows them as they are
class FadeOutAndLockFeature extends StatelessWidget {
  const FadeOutAndLockFeature({
    required this.child,
    this.actionAfter,
    this.hasInitiallyDismissed = false,
    this.fadeOutQuick = false,
    super.key,
  });
  final Widget child;
  final VoidCallback? actionAfter;
  final bool hasInitiallyDismissed;
  final bool fadeOutQuick;

  @override
  Widget build(BuildContext context) => child;
}
