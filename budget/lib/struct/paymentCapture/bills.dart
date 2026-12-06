import 'dart:convert';

import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/paymentCapture/billParser.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

// Bills found in SMS (billParser.dart): kept on the phone, with reminders
// 3 days before and on the due date. A bill is marked paid when a "payment
// received" message for it arrives, when a payment of the same amount is
// detected, or by hand.

const String _key = "captureBills";

final ValueNotifier<List<DetectedBill>> billsNotifier = ValueNotifier([]);

bool get billRemindersEnabled => appStateSettings["billReminders"] != false;

List<DetectedBill> loadBills() {
  try {
    List<dynamic> raw = jsonDecode(sharedPreferences.getString(_key) ?? "[]");
    List<DetectedBill> bills = [
      for (dynamic item in raw)
        DetectedBill.fromJson(Map<String, dynamic>.from(item))
    ];
    billsNotifier.value = bills;
    return bills;
  } catch (_) {
    return [];
  }
}

Future<void> _saveBills(List<DetectedBill> bills) async {
  // Keep a few months of history
  DateTime cutoff = DateTime.now().subtract(Duration(days: 120));
  bills = bills.where((b) => b.dueDate.isAfter(cutoff)).toList()
    ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  billsNotifier.value = bills;
  await sharedPreferences.setString(
      _key, jsonEncode([for (DetectedBill b in bills) b.toJson()]));
}

/// Bills still to pay, soonest first (including a week overdue)
List<DetectedBill> upcomingBills({DateTime? now}) {
  DateTime today = now ?? DateTime.now();
  DateTime from =
      DateTime(today.year, today.month, today.day).subtract(Duration(days: 7));
  return billsNotifier.value
      .where((b) => !b.paid && !b.dueDate.isBefore(from))
      .toList()
    ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
}

/// Adds new bills; a newer reminder for the same bill replaces the older
/// one (keeping whether it was paid). Returns how many are new.
Future<int> storeBills(List<DetectedBill> found) async {
  if (found.isEmpty) return 0;
  List<DetectedBill> bills = loadBills();
  int added = 0;
  for (DetectedBill bill in found) {
    int index = bills.indexWhere((b) => b.sameBillKey == bill.sameBillKey);
    if (index == -1) {
      bills.add(bill);
      added++;
    } else if (bill.received.isAfter(bills[index].received)) {
      bills[index] = bill.copyWith(paid: bills[index].paid);
    }
  }
  await _saveBills(bills);
  return added;
}

/// Bills that [payments] and "bill paid" messages show were paid
Future<void> markPaidBills({
  List<DetectedPayment> payments = const [],
  List<({String? digits, String? name, double? amount})> paidMessages =
      const [],
}) async {
  List<DetectedBill> bills = loadBills();
  bool changed = false;
  for (int i = 0; i < bills.length; i++) {
    DetectedBill bill = bills[i];
    if (bill.paid) continue;
    bool paid = false;
    for (var message in paidMessages) {
      bool sameCard =
          message.digits != null && message.digits == bill.accountDigits;
      bool sameName = message.name != null &&
          bill.name.toLowerCase().contains(message.name!.toLowerCase());
      if (sameCard || sameName) paid = true;
    }
    for (DetectedPayment payment in payments) {
      if (!payment.isDebit) continue;
      bool sameAmount = (payment.amount - bill.amount).abs() < 1 ||
          (bill.minimumDue != null &&
              (payment.amount - bill.minimumDue!).abs() < 1);
      bool inTime = payment.time.isAfter(bill.received) &&
          payment.time.isBefore(bill.dueDate.add(Duration(days: 10)));
      if (sameAmount && inTime) paid = true;
    }
    if (paid) {
      bills[i] = bill.copyWith(paid: true);
      changed = true;
      _cancelReminders(bill);
    }
  }
  if (changed) await _saveBills(bills);
}

Future<void> setBillPaid(DetectedBill bill, bool paid) async {
  List<DetectedBill> bills = loadBills();
  int index = bills.indexWhere((b) => b.id == bill.id);
  if (index == -1) return;
  bills[index] = bills[index].copyWith(paid: paid);
  await _saveBills(bills);
  await scheduleBillReminders();
}

Future<void> removeBill(DetectedBill bill) async {
  _cancelReminders(bill);
  await _saveBills(loadBills().where((b) => b.id != bill.id).toList());
}

int _reminderId(DetectedBill bill, int which) =>
    9000 + (bill.sameBillKey.hashCode & 0x1ff) * 2 + which;

void _cancelReminders(DetectedBill bill) {
  if (kIsWeb) return;
  try {
    flutterLocalNotificationsPlugin.cancel(_reminderId(bill, 0));
    flutterLocalNotificationsPlugin.cancel(_reminderId(bill, 1));
  } catch (_) {}
}

String _rupees(double amount) =>
    "₹" +
    (amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2));

String billDueLabel(DetectedBill bill, {DateTime? now}) {
  DateTime today = now ?? DateTime.now();
  int days = DateTime(bill.dueDate.year, bill.dueDate.month, bill.dueDate.day)
      .difference(DateTime(today.year, today.month, today.day))
      .inDays;
  if (days < 0)
    return "Overdue by " + (-days).toString() + (days == -1 ? " day" : " days");
  if (days == 0) return "Due today";
  if (days == 1) return "Due tomorrow";
  return "Due in " + days.toString() + " days";
}

/// Reminders 3 days before and on the due date, at 9 am (app only)
Future<void> scheduleBillReminders() async {
  if (kIsWeb) return;
  List<DetectedBill> bills = loadBills();
  for (DetectedBill bill in bills) _cancelReminders(bill);
  if (!billRemindersEnabled) return;
  tz.TZDateTime now = tz.TZDateTime.now(tz.local);
  for (DetectedBill bill in bills) {
    if (bill.paid) continue;
    for (int which = 0; which < 2; which++) {
      DateTime day = bill.dueDate.subtract(Duration(days: which == 0 ? 3 : 0));
      tz.TZDateTime when =
          tz.TZDateTime(tz.local, day.year, day.month, day.day, 9);
      if (!when.isAfter(now)) continue;
      String title = (billKindNames[bill.kind] ?? "Bill") +
          " " +
          _rupees(bill.amount) +
          (which == 0 ? " due in 3 days" : " due today");
      String body = bill.name +
          (bill.minimumDue != null
              ? " · minimum " + _rupees(bill.minimumDue!)
              : "");
      try {
        await flutterLocalNotificationsPlugin.zonedSchedule(
          _reminderId(bill, which),
          title,
          body,
          when,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'billReminders',
              'Bill reminders',
              channelDescription: "Bills found in your SMS, before they're due",
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          payload: 'bills',
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        print("Bill reminder: " + e.toString());
      }
    }
  }
}
