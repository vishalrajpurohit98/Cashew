import 'dart:async';
import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/creditCardBilling.dart';
import 'package:budget/struct/creditCards.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:provider/provider.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

// A notification when a credit card passes 80%, 90% and 100% of its limit.
// Each level is announced once; after a payment brings usage back under
// 80%, crossing it again warns again.

/// 80, 90 or 100 for how much of the limit is used; null below 80%
int? cardAlertLevel(double usedFraction) {
  if (usedFraction >= 1) return 100;
  if (usedFraction >= 0.9) return 90;
  if (usedFraction >= 0.8) return 80;
  return null;
}

/// Warn when the level went up since the last warning
bool shouldWarnCard(int? lastWarned, int? now) =>
    now != null && (lastWarned == null || now > lastWarned);

StreamSubscription? _changes;
Timer? _debounce;

void startCardLimitAlerts() {
  if (_changes != null) return;
  _changes = database.watchAllForAutoSync().listen((_) {
    _debounce?.cancel();
    _debounce = Timer(Duration(seconds: 2), checkCardLimits);
  });
}

Map<String, dynamic> _lastWarned() {
  try {
    return Map<String, dynamic>.from(
        jsonDecode(appStateSettings["cardLimitAlerts"] ?? "{}"));
  } catch (_) {
    return {};
  }
}

Future<void> checkCardLimits() async {
  if (appStateSettings["cardLimitAlertsEnabled"] == false) return;
  if (appStateSettings["previewDemo"] == true) return;
  Map<String, dynamic> warned = _lastWarned();
  bool changed = false;
  List<TransactionWallet> wallets = await database.getAllWallets();
  for (TransactionWallet card in wallets.where(isCreditCard)) {
    CreditCardStatus status;
    try {
      status = await watchCreditCardStatus(card).first;
    } catch (_) {
      continue;
    }
    if (status.creditLimit <= 0) continue;
    int? level = cardAlertLevel(status.usedFraction);
    int? before = warned[card.walletPk] as int?;
    if (level == null) {
      if (before != null) {
        warned.remove(card.walletPk);
        changed = true;
      }
      continue;
    }
    if (shouldWarnCard(before, level)) {
      warned[card.walletPk] = level;
      changed = true;
      await _warn(card, status, level);
    }
  }
  if (changed) {
    await updateSettings("cardLimitAlerts", jsonEncode(warned),
        updateGlobalState: false);
  }
}

Future<void> _warn(
    TransactionWallet card, CreditCardStatus status, int level) async {
  String money(double amount) => convertToMoney(
        Provider.of<AllWallets>(navigatorKey.currentContext!, listen: false),
        amount,
        currencyKey: card.currency,
        decimals: card.decimals,
      );
  String title;
  String body;
  try {
    title = level >= 100
        ? card.name + ": limit reached"
        : card.name + ": " + level.toString() + "% of limit used";
    body = "Used " +
        money(status.totalOwed) +
        " of " +
        money(status.creditLimit) +
        (status.availableLimit > 0
            ? ". " + money(status.availableLimit) + " left."
            : ".");
  } catch (_) {
    title = card.name + ": " + level.toString() + "% of limit used";
    body = "Check the card in the app.";
  }
  if (kIsWeb) {
    openSnackbar(SnackbarMessage(
      title: title,
      description: body,
      icon: Icons.credit_card_rounded,
      timeout: Duration(seconds: 6),
    ));
    return;
  }
  try {
    await flutterLocalNotificationsPlugin.show(
      // One notification per card, replaced as the level rises
      5000 + card.walletPk.hashCode.abs() % 1000,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'cardLimitAlerts',
          'Credit card limit',
          channelDescription:
              'Warns when a credit card passes 80%, 90% and 100% of its limit',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: "cardLimit:" + card.walletPk,
    );
  } catch (e) {
    print("Could not show the card limit warning: " + e.toString());
  }
}
