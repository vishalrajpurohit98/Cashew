import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/billParser.dart';
import 'package:budget/struct/paymentCapture/bills.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/paymentCapture/trustedPayees.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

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

/// True in the background task that handles payments while the app is closed
/// (backgroundCapture.dart): no screens, no SMS inbox, no MainActivity
bool runningInBackground = false;

/// Payments added automatically by the latest scan (trusted payees)
List<AddedPayment> lastAutoAdded = [];

class AddedPayment {
  AddedPayment({
    required this.payment,
    required this.transactionPk,
    required this.categoryName,
    this.becameTrusted = false,
  });
  final DetectedPayment payment;
  final String? transactionPk;
  final String categoryName;

  /// This add made the payee trusted
  final bool becameTrusted;
}

// The Android side saves payment notifications and live bank SMS in this
// file (CaptureStore in CaptureAlerts.kt). It is renamed before reading, so
// a payment arriving meanwhile goes into a new file and isn't lost; the
// renamed file is deleted only after its payments are safely stored.
Future<File?> _capturedFile(String name) async {
  try {
    Directory dir = await getApplicationSupportDirectory();
    return File(dir.path + "/" + name);
  } catch (_) {
    return null;
  }
}

Future<List<String>> _takeCapturedLines() async {
  File? file = await _capturedFile("payment_notifications.jsonl");
  File? taken = await _capturedFile("payment_notifications.taken.jsonl");
  if (file == null || taken == null) return [];
  if (await file.exists()) {
    if (await taken.exists()) {
      await taken.writeAsString(await file.readAsString(),
          mode: FileMode.append);
      await file.delete();
    } else {
      await file.rename(taken.path);
    }
  }
  if (!await taken.exists()) return [];
  return (await taken.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
}

Future<void> _finishCapturedLines() async {
  File? taken = await _capturedFile("payment_notifications.taken.jsonl");
  if (taken != null && await taken.exists()) await taken.delete();
}

List<DetectedBill> _foundBills = [];
List<({String? digits, String? name, double? amount})> _paidBillMessages = [];

/// A bill reminder or a "bill paid" message: noted, and not read as a
/// payment. Returns true if it was one of those.
bool _readBill(String text, DateTime time, String id, {String sender = ""}) {
  DetectedBill? bill =
      parseBillMessage(text: text, time: time, id: id, sender: sender);
  if (bill != null) {
    _foundBills.add(bill);
    return true;
  }
  var paid = parseBillPaid(text);
  if (paid != null) {
    _paidBillMessages.add(paid);
    return true;
  }
  return false;
}

/// Looks through the last [days] days of SMS for bills (Bills page)
Future<int> scanInboxForBills({int days = 60}) async {
  if (!paymentCaptureSupported || !await hasSmsPermission()) return 0;
  List<dynamic> messages =
      await _channel.invokeMethod<List<dynamic>>("readSms", {
            "since": DateTime.now()
                .subtract(Duration(days: days))
                .millisecondsSinceEpoch,
            "limit": 1500,
          }) ??
          [];
  _foundBills = [];
  _paidBillMessages = [];
  for (dynamic message in messages) {
    Map map = Map.from(message);
    if (!looksLikeBankSender(map["address"] ?? "")) continue;
    _readBill(
        map["body"] ?? "",
        DateTime.fromMillisecondsSinceEpoch(map["date"]),
        smsId(map["body"] ?? ""),
        sender: map["address"] ?? "");
  }
  int added = await storeBills(_foundBills);
  await markPaidBills(paidMessages: _paidBillMessages);
  _foundBills = [];
  _paidBillMessages = [];
  await scheduleBillReminders();
  return added;
}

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

/// Set once the app has registered the background task
bool backgroundCaptureReady = false;

/// Tells the Android side what to do as payments arrive: alert, and whether
/// to catch bank SMS live
Future<void> syncCaptureOptions() async {
  if (!paymentCaptureSupported) return;
  try {
    await _channel.invokeMethod("setCaptureOptions", {
      "alerts": captureAlertsEnabled,
      "smsLive": captureSmsEnabled,
      // The background task (backgroundCapture.dart) is registered
      "background": backgroundCaptureReady,
    });
  } catch (e) {
    print("Capture options: " + e.toString());
  }
}

/// Looks for new payments; returns how many new ones were found (to review
/// in [lastFoundPayments], added automatically in [lastAutoAdded])
Future<int> scanForPayments({bool background = false}) async {
  if (!paymentCaptureSupported || _scanning) return 0;
  if (!captureSmsEnabled && !captureNotificationsEnabled) return 0;
  _scanning = true;
  lastFoundPayments = [];
  lastAutoAdded = [];
  try {
    // The background task may have changed these meanwhile
    await sharedPreferences.reload();
    _loadPending();
    Set<String> seen = _seen();
    List<DetectedPayment> found = [];
    List<String> scannedIds = [];

    if (!background && captureSmsEnabled && await hasSmsPermission()) {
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
        if (_readBill(map["body"] ?? "",
            DateTime.fromMillisecondsSinceEpoch(map["date"]), id,
            sender: map["address"] ?? "")) continue;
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
      List<String> lines = await _takeCapturedLines();
      for (String line in lines) {
        try {
          Map<String, dynamic> item = jsonDecode(line);
          // A bank SMS caught as it arrived (SmsCaptureReceiver)
          bool isSms = item["app"] == "sms";
          if (isSms ? !captureSmsEnabled : !captureNotificationsEnabled)
            continue;
          String id = isSms
              ? smsId(item["text"] ?? "")
              : "n:" + (item["key"] ?? "").toString();
          if (seen.contains(id)) continue;
          scannedIds.add(id);
          if (_readBill(item["text"] ?? "",
              DateTime.fromMillisecondsSinceEpoch(item["time"]), id,
              sender: item["title"] ?? "")) continue;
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
    }

    _remember(scannedIds);
    // Bills: store new ones, mark paid ones, and update reminders
    await storeBills(_foundBills);
    await markPaidBills(payments: found, paidMessages: _paidBillMessages);
    _foundBills = [];
    _paidBillMessages = [];
    if (!background) scheduleBillReminders();
    if (!background) {
      // They're in the app now: clear the Android side's own alerts
      _channel.invokeMethod("cancelPaymentAlerts").catchError((_) {});
      _channel.invokeMethod("readIgnored").catchError((_) {});
    }
    if (found.isEmpty) {
      await _finishCapturedLines();
      return 0;
    }
    Set<String> before = pendingPayments.value.map((p) => p.id).toSet();
    pendingPayments.value =
        mergeDuplicates([...pendingPayments.value, ...found]);
    _savePending();
    await _finishCapturedLines();
    List<DetectedPayment> newOnes =
        pendingPayments.value.where((p) => !before.contains(p.id)).toList();

    // Trusted payees are added right away
    for (DetectedPayment payment in newOnes) {
      // Refunds always ask first
      if (payment.isRefund) continue;
      TrustedPayee? payee = trustedPayeeFor(payment.merchant);
      if (payee == null) continue;
      AddedPayment? added = await _addForTrustedPayee(payment, payee);
      if (added != null) lastAutoAdded.add(added);
    }
    Set<String> autoIds = lastAutoAdded.map((a) => a.payment.id).toSet();
    lastFoundPayments = newOnes.where((p) => !autoIds.contains(p.id)).toList();
    if (background && lastAutoAdded.isNotEmpty)
      await sharedPreferences.setBool("captureChangedInBackground", true);
    return newOnes.length;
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
    if (state == AppLifecycleState.resumed) _scanOnResume();
  }
}

Future<void> _scanOnResume() async {
  int count = await scanForPayments();
  // Payments added in the background (a notification's Add, or a trusted
  // payee) went through a second database connection: refresh the screens
  if (sharedPreferences.getBool("captureChangedInBackground") == true) {
    await sharedPreferences.setBool("captureChangedInBackground", false);
    database.markTablesUpdated([database.transactions]);
  }
  if (count > 0 && lastAutoAdded.isNotEmpty)
    await onPaymentsAutoAdded?.call(lastAutoAdded);
}

/// Shows what was added automatically (set by the app's screens)
Future<void> Function(List<AddedPayment> added)? onPaymentsAutoAdded;

_ResumeWatcher? _watcher;

/// Loads waiting payments and scans now and whenever the app is reopened
/// Called by MainActivity when a payment arrives while the app is open
Future<void> Function(List<DetectedPayment> found)? onPaymentsCaptured;

void startPaymentCapture() {
  if (!paymentCaptureSupported) return;
  _loadPending();
  loadBills();
  syncCaptureOptions();
  _channel.setMethodCallHandler((call) async {
    if (call.method == "captured") {
      int count = await scanForPayments();
      if (count == 0) return;
      if (lastAutoAdded.isNotEmpty)
        await onPaymentsAutoAdded?.call(lastAutoAdded);
      if (lastFoundPayments.isNotEmpty)
        await onPaymentsCaptured?.call(lastFoundPayments);
    }
  });
  if (_watcher == null) {
    _watcher = _ResumeWatcher();
    WidgetsBinding.instance.addObserver(_watcher!);
  }
  Future.delayed(Duration(seconds: 3), _scanOnResume);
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

/// Reads the waiting payments again (another task may have changed them)
Future<void> reloadPendingPayments() async {
  await sharedPreferences.reload();
  _loadPending();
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

/// Puts a payment back in the list to review (after Undo)
void restorePayment(DetectedPayment payment) {
  pendingPayments.value = mergeDuplicates([...pendingPayments.value, payment]);
  _savePending();
}

/// The account a payment most likely came from
Future<TransactionWallet?> walletForPayment(DetectedPayment payment) async {
  List<TransactionWallet> wallets = await database.getAllWallets();
  if (wallets.isEmpty) return null;
  return suggestWallet(payment, wallets) ??
      wallets.cast<TransactionWallet?>().firstWhere(
          (w) => w!.walletPk == appStateSettings["selectedWalletPk"],
          orElse: () => wallets.first);
}

Future<AddedPayment?> _addForTrustedPayee(
    DetectedPayment payment, TrustedPayee payee) async {
  try {
    TransactionCategory category =
        await database.getCategoryInstance(payee.categoryPk);
    TransactionWallet? wallet = await walletForPayment(payment);
    if (wallet == null) return null;
    return await addDetectedPayment(
      payment,
      title: payment.merchant ?? payee.name,
      category: category,
      wallet: wallet,
    );
  } catch (e) {
    // The category may have been deleted: leave it for review
    print("Trusted payee add: " + e.toString());
    return null;
  }
}

/// The payment a refund or cashback belongs to: an expense before it,
/// from the same payee if the names match (same amount first), otherwise
/// one of exactly the same amount in the last 45 days
Future<Transaction?> findRefundOriginal(DetectedPayment refund) async {
  List<Transaction> expenses = await (database.select(database.transactions)
        ..where((t) =>
            t.income.equals(false) &
            t.paid.equals(true) &
            t.amount.isSmallerThanValue(0) &
            t.dateCreated.isBiggerOrEqualValue(
                refund.time.subtract(Duration(days: 120))) &
            t.dateCreated.isSmallerOrEqualValue(refund.time))
        ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
      .get();
  String name = payeeKey(refund.merchant);
  String firstWord = name.split(" ").first;
  bool sameName(Transaction t) {
    String title = t.name.toLowerCase().trim();
    if (name.isEmpty || title.isEmpty) return false;
    return title.contains(firstWord) || name.contains(title.split(" ").first);
  }

  bool sameAmount(Transaction t) =>
      (t.amount.abs() - refund.amount).abs() < 0.01;
  for (Transaction t in expenses) if (sameName(t) && sameAmount(t)) return t;
  for (Transaction t in expenses)
    if (sameName(t) && t.amount.abs() > refund.amount) return t;
  if (refund.kind == "refund")
    for (Transaction t in expenses)
      if (sameAmount(t) &&
          refund.time.difference(t.dateCreated) < Duration(days: 45)) return t;
  return null;
}

/// Takes a refund or cashback off the payment it belongs to, so it isn't
/// counted as income: the payment's amount goes down and its note says why
Future<void> applyRefund(DetectedPayment refund, Transaction original) async {
  double remaining = original.amount.abs() - refund.amount;
  if (remaining < 0) remaining = 0;
  const months = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec"
  ];
  String what = refund.kind == "cashback" ? "Cashback" : "Refunded";
  String line = what +
      " ₹" +
      (refund.amount == refund.amount.roundToDouble()
          ? refund.amount.toStringAsFixed(0)
          : refund.amount.toStringAsFixed(2)) +
      " on " +
      refund.time.day.toString() +
      " " +
      months[refund.time.month - 1] +
      " (was ₹" +
      original.amount.abs().toStringAsFixed(
          original.amount == original.amount.roundToDouble() ? 0 : 2) +
      ")";
  await database.createOrUpdateTransaction(
    original.copyWith(
      amount: -remaining,
      note: original.note.trim().isEmpty
          ? line
          : original.note.trim() + "\n" + line,
      dateTimeModified: Value(DateTime.now()),
    ),
  );
  dismissPayment(refund);
}

/// Undo of an automatic or notification add: delete the transaction, put the
/// payment back for review and stop trusting the payee for now
Future<void> undoAddedPayment(
    DetectedPayment payment, String? transactionPk) async {
  if (transactionPk != null) {
    try {
      await database.deleteTransaction(transactionPk);
    } catch (e) {
      print("Undo: " + e.toString());
    }
  }
  await forgetPayeeTrust(payment.merchant);
  restorePayment(payment);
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
Future<AddedPayment> addDetectedPayment(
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
  int? rowId = await database.createOrUpdateTransaction(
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
  String? transactionPk;
  if (rowId != null) {
    try {
      transactionPk = (await (database.select(database.transactions)
                ..where((t) => t.rowId.equals(rowId)))
              .getSingle())
          .transactionPk;
    } catch (_) {}
  }
  // The background task doesn't change app settings (the open app would
  // overwrite them), so accounts are learned in the app only
  if (payment.accountDigits != null && !runningInBackground) {
    Map<String, String> map = _accountMap();
    map[payment.accountDigits!] = wallet.walletPk;
    await updateSettings("captureAccountMap", jsonEncode(map),
        updateGlobalState: false);
  }
  if (rememberRule && title.trim().isNotEmpty) {
    await addAssociatedTitles(title.trim(), category);
  }
  bool becameTrusted =
      await recordPayeeAdded(payment.merchant, category.categoryPk);
  dismissPayment(payment);
  return AddedPayment(
    payment: payment,
    transactionPk: transactionPk,
    categoryName: category.name,
    becameTrusted: becameTrusted,
  );
}
