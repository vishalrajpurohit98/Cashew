import 'dart:convert';
import 'dart:ui';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Detected payments while Kharcha is closed or in the background.
//
// 1. A payment notification or bank SMS arrives. The Android side saves it
//    and, when the app isn't on screen, starts this code in a short
//    background task (kharchaBackgroundCallback, via home_widget).
// 2. The payment is read with the app's own parser. A trusted payee is added
//    right away ("Added ₹450 · Zomato → Food", with Undo). Anything else gets
//    "₹450 to Zomato" with Add (saves it with the suggested category),
//    Review (opens it in Kharcha) and Ignore.
// 3. Add, Ignore and Undo run in the notification library's own background
//    task (onPaymentNotificationAction), so the app doesn't open.
//
// The open app refreshes its screens on return (paymentCapture.dart).

const String paymentChannelId = "detected_payments";
const String _payloadKind = "kharchaPayment";

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();

bool _ready = false;

/// Sets up what the payment code needs, without any screens
Future<void> _initBackground() async {
  if (_ready) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  runningInBackground = true;
  sharedPreferences = await SharedPreferences.getInstance();
  try {
    appStateSettings = await getUserSettings();
  } catch (_) {
    appStateSettings =
        jsonDecode(sharedPreferences.getString("userSettings") ?? "{}");
  }
  database = await constructDb('db');
  try {
    await loadCurrencyJSON();
  } catch (_) {}
  await _notifications.initialize(
    InitializationSettings(
        android: AndroidInitializationSettings('notification_icon_android2')),
    onDidReceiveBackgroundNotificationResponse: onPaymentNotificationAction,
  );
  _ready = true;
}

/// Registered with home_widget by the app; the Android side calls it with
/// kharcha://captured when a payment arrives and the app isn't on screen
@pragma('vm:entry-point')
Future<void> kharchaBackgroundCallback(Uri? uri) async {
  if (uri?.host != "captured") return;
  try {
    await _initBackground();
    await scanForPayments(background: true);
    for (AddedPayment added in lastAutoAdded) await _notifyAdded(added);
    for (DetectedPayment payment in lastFoundPayments)
      await _notifyDetected(payment);
  } catch (e) {
    print("Background payment capture: " + e.toString());
  }
}

/// The app registers the background callback once it has started, so the
/// Android side knows it can hand payments over
Future<void> registerBackgroundCapture() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await HomeWidget.registerInteractivityCallback(kharchaBackgroundCallback);
  } catch (e) {
    print("Registering background capture: " + e.toString());
  }
}

int _notificationId(String paymentId) => paymentId.hashCode & 0x3fffffff;

String _money(double amount) {
  try {
    return "₹" +
        (amount == amount.roundToDouble()
            ? amount.toStringAsFixed(0)
            : amount.toStringAsFixed(2));
  } catch (_) {
    return amount.toString();
  }
}

AndroidNotificationDetails _details({
  required List<AndroidNotificationAction> actions,
  String? bigText,
  int? timeoutAfter,
}) =>
    AndroidNotificationDetails(
      paymentChannelId,
      "Detected payments",
      channelDescription:
          "A payment was found in a bank SMS or payment app notification",
      importance: Importance.high,
      priority: Priority.high,
      icon: 'notification_icon_android2',
      styleInformation:
          bigText == null ? null : BigTextStyleInformation(bigText),
      actions: actions,
      timeoutAfter: timeoutAfter,
    );

String _payload(Map<String, dynamic> data) =>
    jsonEncode({"kind": _payloadKind, ...data});

/// "₹450 refund from Zomato" with Apply / Review / Ignore
Future<void> _notifyRefund(DetectedPayment payment) async {
  Transaction? original = await findRefundOriginal(payment);
  String amount = _money(payment.amount);
  String what = payment.kind == "cashback" ? "cashback" : "refund";
  String who = payment.merchant ?? payment.source;
  String body = original == null
      ? "No matching payment found · tap to review"
      : "Takes it off your " +
          (original.name.trim().isEmpty ? "payment" : original.name.trim()) +
          " payment, so it isn't counted as income";
  await _notifications.show(
    _notificationId(payment.id),
    amount + " " + what + " from " + who,
    body,
    NotificationDetails(
      android: _details(
        bigText: body + "\n\n" + payment.text,
        actions: [
          if (original != null)
            AndroidNotificationAction("add", "Apply",
                showsUserInterface: false, cancelNotification: true),
          AndroidNotificationAction("review", "Review",
              showsUserInterface: true, cancelNotification: true),
          AndroidNotificationAction("ignore", "Ignore",
              showsUserInterface: false, cancelNotification: true),
        ],
      ),
    ),
    payload: _payload({"id": payment.id, "payment": payment.toJson()}),
  );
}

/// "₹450 to Zomato" with Add / Review / Ignore
Future<void> _notifyDetected(DetectedPayment payment) async {
  if (payment.isRefund) return _notifyRefund(payment);
  TransactionCategory? category = await suggestCategory(payment.merchant);
  String amount = _money(payment.amount);
  String who = payment.merchant ?? payment.bank ?? payment.source;
  String title = payment.isDebit
      ? amount + " paid to " + who
      : amount + " received from " + who;
  String body = category == null
      ? "Tap to choose a category"
      : category.name + "? Tap Add to save it";
  await _notifications.show(
    _notificationId(payment.id),
    title,
    body,
    NotificationDetails(
      android: _details(
        bigText: body + "\n\n" + payment.text,
        actions: [
          if (category != null)
            AndroidNotificationAction("add", "Add",
                showsUserInterface: false, cancelNotification: true),
          AndroidNotificationAction("review", "Review",
              showsUserInterface: true, cancelNotification: true),
          AndroidNotificationAction("ignore", "Ignore",
              showsUserInterface: false, cancelNotification: true),
        ],
      ),
    ),
    payload: _payload({"id": payment.id, "payment": payment.toJson()}),
  );
}

/// "Added ₹450 · Zomato → Food" with Undo
Future<void> _notifyAdded(AddedPayment added, {bool fromButton = false}) async {
  DetectedPayment payment = added.payment;
  String who = payment.merchant ?? payment.source;
  String title = "Added " + _money(payment.amount) + " · " + who;
  String body = added.becameTrusted
      ? added.categoryName +
          ". " +
          who +
          " is now trusted: their next payments are added automatically."
      : fromButton
          ? added.categoryName
          : added.categoryName + " · added automatically (trusted payee)";
  await _notifications.show(
    _notificationId(payment.id),
    title,
    body,
    NotificationDetails(
      android: _details(
        bigText: body,
        // Clears itself after a minute; the transaction stays
        timeoutAfter: 60000,
        actions: [
          AndroidNotificationAction("undo", "Undo",
              showsUserInterface: false, cancelNotification: true),
        ],
      ),
    ),
    payload: _payload({
      "id": payment.id,
      "payment": payment.toJson(),
      "transactionPk": added.transactionPk,
    }),
  );
}

/// Whether a notification belongs to a detected payment
bool isPaymentNotificationPayload(String? payload) {
  if (payload == null || !payload.startsWith("{")) return false;
  try {
    return jsonDecode(payload)["kind"] == _payloadKind;
  } catch (_) {
    return false;
  }
}

/// Add, Ignore or Undo on a payment notification. The notification library
/// runs this in its own background task, even when the app is open.
@pragma('vm:entry-point')
Future<void> onPaymentNotificationAction(NotificationResponse response) async {
  if (!isPaymentNotificationPayload(response.payload)) return;
  try {
    await _initBackground();
    await handlePaymentNotificationAction(response);
  } catch (e) {
    print("Payment notification action: " + e.toString());
  }
}

Future<void> handlePaymentNotificationAction(
    NotificationResponse response) async {
  Map<String, dynamic> data = jsonDecode(response.payload!);
  DetectedPayment payment =
      DetectedPayment.fromJson(Map<String, dynamic>.from(data["payment"]));
  await reloadPendingPayments();
  switch (response.actionId) {
    case "add" when payment.isRefund:
      Transaction? original = await findRefundOriginal(payment);
      if (original == null) return;
      await applyRefund(payment, original);
      await sharedPreferences.setBool("captureChangedInBackground", true);
      break;
    case "add":
      TransactionCategory? category = await suggestCategory(payment.merchant);
      TransactionWallet? wallet = await walletForPayment(payment);
      if (category == null || wallet == null) return;
      AddedPayment added = await addDetectedPayment(
        payment,
        title: payment.merchant ?? "",
        category: category,
        wallet: wallet,
      );
      await sharedPreferences.setBool("captureChangedInBackground", true);
      await _notifyAdded(added, fromButton: true);
      break;
    case "ignore":
      dismissPayment(payment);
      break;
    case "undo":
      await undoAddedPayment(payment, data["transactionPk"]);
      await sharedPreferences.setBool("captureChangedInBackground", true);
      break;
  }
}
