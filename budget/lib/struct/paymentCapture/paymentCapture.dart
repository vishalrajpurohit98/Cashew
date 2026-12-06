import 'dart:async';
import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// Payments found in bank SMS and UPI app notifications, waiting for the
// person to confirm them. Everything stays on the phone.

const MethodChannel _channel = MethodChannel("kharcha/capture");

bool get paymentCaptureSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Payments waiting to be added or dismissed, newest first
final ValueNotifier<List<DetectedPayment>> pendingPayments = ValueNotifier([]);

bool get captureSmsEnabled => appStateSettings["captureSms"] == true;
bool get captureNotificationsEnabled =>
    appStateSettings["captureNotifications"] == true;

Future<bool> hasSmsPermission() async {
  if (!paymentCaptureSupported) return false;
  try {
    return await _channel.invokeMethod<bool>("hasSmsPermission") ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> requestSmsPermission() async {
  if (!paymentCaptureSupported) return false;
  try {
    return await _channel.invokeMethod<bool>("requestSmsPermission") ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> hasNotificationAccess() async {
  if (!paymentCaptureSupported) return false;
  try {
    return await _channel.invokeMethod<bool>("hasNotificationAccess") ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> openNotificationAccessSettings() async {
  try {
    await _channel.invokeMethod("openNotificationAccess");
  } catch (_) {}
}

void _savePending() {
  sharedPreferences.setString("capturePending",
      jsonEncode(pendingPayments.value.map((p) => p.toJson()).toList()));
}

void _loadPending() {
  try {
    List<dynamic> raw =
        jsonDecode(sharedPreferences.getString("capturePending") ?? "[]");
    pendingPayments.value = [
      for (dynamic item in raw)
        DetectedPayment.fromJson(Map<String, dynamic>.from(item))
    ];
  } catch (_) {
    pendingPayments.value = [];
  }
}

Set<String> _seen() =>
    (sharedPreferences.getStringList("captureSeen") ?? []).toSet();

void _remember(Iterable<String> ids) {
  List<String> seen = sharedPreferences.getStringList("captureSeen") ?? [];
  seen.insertAll(0, ids.where((id) => !seen.contains(id)));
  if (seen.length > 2000) seen = seen.sublist(0, 2000);
  sharedPreferences.setStringList("captureSeen", seen);
}

bool _scanning = false;

/// Payments found by the latest scan (for the "payment detected" popup)
List<DetectedPayment> lastFoundPayments = [];

/// The same id for an SMS whether it was caught as it arrived or read from
/// the inbox later, so it is offered once (FNV-1a of the text)
String smsId(String body) {
  int hash = 0x811c9dc5;
  for (int unit in body.trim().codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return "sms:" + hash.toRadixString(16);
}

bool get captureAlertsEnabled => appStateSettings["captureAlerts"] != false;

/// Tells the Android side what to do as payments arrive: alert, and whether
/// to catch bank SMS live
Future<void> syncCaptureOptions() async {
  if (!paymentCaptureSupported) return;
  try {
    await _channel.invokeMethod("setCaptureOptions", {
      "alerts": captureAlertsEnabled,
      "smsLive": captureSmsEnabled,
    });
  } catch (e) {
    print("Capture options: " + e.toString());
  }
}

/// Looks for new payments; returns how many new ones were found
Future<int> scanForPayments() async {
  if (!paymentCaptureSupported || _scanning) return 0;
  if (!captureSmsEnabled && !captureNotificationsEnabled) return 0;
  _scanning = true;
  try {
    Set<String> seen = _seen();
    List<DetectedPayment> found = [];
    List<String> scannedIds = [];

    if (captureSmsEnabled && await hasSmsPermission()) {
      int now = DateTime.now().millisecondsSinceEpoch;
      int since = sharedPreferences.getInt("captureLastSms") ??
          DateTime.now().subtract(Duration(days: 7)).millisecondsSinceEpoch;
      List<dynamic> messages = await _channel.invokeMethod<List<dynamic>>(
              "readSms", {"since": since, "limit": 400}) ??
          [];
      for (dynamic message in messages) {
        Map map = Map.from(message);
        String id = smsId(map["body"] ?? "");
        if (seen.contains(id)) continue;
        scannedIds.add(id);
        if (!looksLikeBankSender(map["address"] ?? "")) continue;
        DetectedPayment? payment = parsePaymentMessage(
          text: map["body"] ?? "",
          time: DateTime.fromMillisecondsSinceEpoch(map["date"]),
          source: "SMS",
          id: id,
        );
        if (payment != null) found.add(payment);
      }
      sharedPreferences.setInt("captureLastSms", now);
    }

    // Live SMS are saved in the same file as notifications
    if (captureNotificationsEnabled || captureSmsEnabled) {
      List<dynamic> lines =
          await _channel.invokeMethod<List<dynamic>>("readNotifications") ?? [];
      for (dynamic line in lines) {
        try {
          Map<String, dynamic> item = jsonDecode(line.toString());
          // A bank SMS caught as it arrived (SmsCaptureReceiver)
          bool isSms = item["app"] == "sms";
          if (isSms ? !captureSmsEnabled : !captureNotificationsEnabled)
            continue;
          String id = isSms
              ? smsId(item["text"] ?? "")
              : "n:" + (item["key"] ?? "").toString();
          if (seen.contains(id)) continue;
          scannedIds.add(id);
          DetectedPayment? payment = parsePaymentMessage(
            title: isSms ? "" : item["title"] ?? "",
            text: item["text"] ?? "",
            time: DateTime.fromMillisecondsSinceEpoch(item["time"]),
            source:
                isSms ? "SMS" : captureAppNames[item["app"]] ?? "Payment app",
            id: id,
          );
          if (payment != null) found.add(payment);
        } catch (_) {}
      }
      await _channel.invokeMethod("clearNotifications");
    }

    _remember(scannedIds);
    // They're in the app now: clear their "payment detected" notifications
    _channel.invokeMethod("cancelPaymentAlerts").catchError((_) {});
    _channel.invokeMethod("readIgnored").catchError((_) {});
    lastFoundPayments = [];
    if (found.isEmpty) return 0;
    Set<String> before = pendingPayments.value.map((p) => p.id).toSet();
    pendingPayments.value =
        mergeDuplicates([...pendingPayments.value, ...found]);
    _savePending();
    lastFoundPayments =
        pendingPayments.value.where((p) => !before.contains(p.id)).toList();
    return lastFoundPayments.length;
  } catch (e) {
    print("Payment scan failed: " + e.toString());
    return 0;
  } finally {
    _scanning = false;
  }
}

class _ResumeWatcher with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) scanForPayments();
  }
}

_ResumeWatcher? _watcher;

/// Loads waiting payments and scans now and whenever the app is reopened
/// Called by MainActivity when a payment arrives while the app is open
Future<void> Function(List<DetectedPayment> found)? onPaymentsCaptured;

void startPaymentCapture() {
  if (!paymentCaptureSupported) return;
  _loadPending();
  syncCaptureOptions();
  _channel.setMethodCallHandler((call) async {
    if (call.method == "captured") {
      int count = await scanForPayments();
      if (count > 0) await onPaymentsCaptured?.call(lastFoundPayments);
    }
  });
  if (_watcher == null) {
    _watcher = _ResumeWatcher();
    WidgetsBinding.instance.addObserver(_watcher!);
  }
  Future.delayed(Duration(seconds: 3), scanForPayments);
}

/// A message handed to the app (e.g. by an automation app): if it's a
/// payment, it joins the list waiting for review. Works on any platform.
Future<bool> addMessageForReview(String text, {DateTime? time}) async {
  if (pendingPayments.value.isEmpty) _loadPendingSafe();
  DetectedPayment? payment = parsePaymentMessage(
    text: text,
    time: time ?? DateTime.now(),
    source: "Shared message",
    id: "link:" +
        text.hashCode.toString() +
        ":" +
        (time ?? DateTime.now()).millisecondsSinceEpoch.toString(),
  );
  if (payment == null) return false;
  pendingPayments.value = mergeDuplicates([...pendingPayments.value, payment]);
  _savePending();
  return true;
}

void _loadPendingSafe() {
  try {
    _loadPending();
  } catch (_) {}
}

void dismissPayment(DetectedPayment payment) {
  pendingPayments.value =
      pendingPayments.value.where((p) => p.id != payment.id).toList();
  _savePending();
}

void dismissAllPayments() {
  pendingPayments.value = [];
  _savePending();
}

// ----- Suggestions -----

Map<String, String> _accountMap() {
  try {
    return Map<String, String>.from(
        jsonDecode(appStateSettings["captureAccountMap"] ?? "{}"));
  } catch (_) {
    return {};
  }
}

/// The account a payment most likely came from: the one picked before for
/// the same digits, else an account named after the bank
TransactionWallet? suggestWallet(
    DetectedPayment payment, List<TransactionWallet> wallets) {
  if (payment.accountDigits != null) {
    String? pk = _accountMap()[payment.accountDigits];
    TransactionWallet? remembered =
        wallets.where((w) => w.walletPk == pk).firstOrNull;
    if (remembered != null) return remembered;
  }
  String? bank = payment.bank?.toLowerCase();
  if (bank != null) {
    bool isCard =
        RegExp(r"\bcard\b", caseSensitive: false).hasMatch(payment.text);
    List<TransactionWallet> named =
        wallets.where((w) => w.name.toLowerCase().contains(bank)).toList();
    if (named.isNotEmpty) {
      return named.firstWhere(
          (w) => w.name.toLowerCase().contains("card") == isCard,
          orElse: () => named.first);
    }
  }
  return null;
}

/// The category for a payee: an auto-category rule, else the category used
/// last time for the same title
Future<TransactionCategory?> suggestCategory(String? merchant) async {
  if (merchant == null || merchant.trim().isEmpty) return null;
  String? pk = await categoryFromRules(merchant);
  if (pk == null) {
    List<Transaction> previous = await (database.select(database.transactions)
          ..where((t) => t.name.collate(Collate.noCase).equals(merchant.trim()))
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
          ..limit(1))
        .get();
    if (previous.isNotEmpty)
      pk = previous.first.subCategoryFk ?? previous.first.categoryFk;
  }
  if (pk == null) return null;
  try {
    return await database.getCategoryInstance(pk);
  } catch (_) {
    return null;
  }
}

/// Auto-category rules are the saved titles (Settings > Auto-category
/// rules): "Zomato" -> Dining. Returns the category (or subcategory) key.
Future<String?> categoryFromRules(String text) async {
  List<TransactionAssociatedTitle> titles =
      await database.getAllAssociatedTitles();
  return matchCategoryRule(text, [
    for (TransactionAssociatedTitle t in titles)
      (word: t.title, categoryPk: t.categoryFk, exact: t.isExactMatch)
  ]);
}

/// Adds the payment as a transaction and remembers the choices
Future<void> addDetectedPayment(
  DetectedPayment payment, {
  required String title,
  required TransactionCategory category,
  required TransactionWallet wallet,
  bool rememberRule = false,
}) async {
  TransactionCategory main = category;
  TransactionCategory? sub;
  if (category.mainCategoryPk != null) {
    sub = category;
    main = await database.getCategoryInstance(category.mainCategoryPk!);
  }
  await database.createOrUpdateTransaction(
    Transaction(
      transactionPk: "-1",
      name: title.trim(),
      amount: payment.amount.abs() * (payment.isDebit ? -1 : 1),
      note: "",
      categoryFk: main.categoryPk,
      subCategoryFk: sub?.categoryPk,
      walletFk: wallet.walletPk,
      dateCreated: payment.time,
      income: !payment.isDebit,
      paid: true,
      skipPaid: false,
    ),
    insert: true,
  );
  if (payment.accountDigits != null) {
    Map<String, String> map = _accountMap();
    map[payment.accountDigits!] = wallet.walletPk;
    await updateSettings("captureAccountMap", jsonEncode(map),
        updateGlobalState: false);
  }
  if (rememberRule && title.trim().isNotEmpty) {
    await addAssociatedTitles(title.trim(), category);
  }
  dismissPayment(payment);
}
