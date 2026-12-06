import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:budget/struct/aiAssistant/aiClient.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

// Monthly summary: on the 1st, how the month that just ended went compared
// with the one before. The numbers are counted like the Home summary card
// (expenses in the main currency, no transfers or loans). If the AI
// assistant is set up it writes the summary; otherwise a plain one is used.

const List<String> monthNames = [
  "January",
  "February",
  "March",
  "April",
  "May",
  "June",
  "July",
  "August",
  "September",
  "October",
  "November",
  "December",
];

String monthName(DateTime month) => monthNames[month.month - 1];

String monthKey(DateTime month) =>
    month.year.toString() + "-" + month.month.toString().padLeft(2, "0");

DateTime previousMonth(DateTime month) => DateTime(month.year, month.month - 1);

bool get monthlySummaryEnabled => appStateSettings["monthlySummary"] != false;

class SummaryItem {
  SummaryItem({
    required this.amount,
    required this.isIncome,
    required this.category,
    required this.title,
  });

  /// Always positive, in the main currency
  final double amount;
  final bool isIncome;
  final String category;
  final String title;
}

class MonthStats {
  MonthStats({
    required this.month,
    required this.spent,
    required this.income,
    required this.count,
    required this.byCategory,
    required this.previousSpent,
    required this.previousByCategory,
    this.biggestTitle,
    this.biggestAmount = 0,
  });
  final DateTime month;
  final double spent;
  final double income;
  final int count;

  /// Category → spent, largest first
  final Map<String, double> byCategory;
  final double previousSpent;
  final Map<String, double> previousByCategory;
  final String? biggestTitle;
  final double biggestAmount;

  /// Change in spending against the month before, in percent (null if there
  /// was nothing to compare with)
  double? get changePercent =>
      previousSpent <= 0 ? null : (spent - previousSpent) / previousSpent * 100;

  double get saved => income - spent;

  /// The categories that grew most since the month before
  List<MapEntry<String, double>> get biggestIncreases {
    List<MapEntry<String, double>> changes = [
      for (MapEntry<String, double> e in byCategory.entries)
        MapEntry(e.key, e.value - (previousByCategory[e.key] ?? 0))
    ]..sort((a, b) => b.value.compareTo(a.value));
    return changes.where((e) => e.value > 0).take(3).toList();
  }

  Map<String, dynamic> toJson() => {
        "month": monthName(month) + " " + month.year.toString(),
        "previousMonth": monthName(previousMonth(month)),
        "spent": spent.round(),
        "previousSpent": previousSpent.round(),
        "changePercent": changePercent?.round(),
        "income": income.round(),
        "saved": saved.round(),
        "expenses": count,
        "topCategories": {
          for (MapEntry<String, double> e in byCategory.entries.take(5))
            e.key: e.value.round()
        },
        "biggestIncreases": {
          for (MapEntry<String, double> e in biggestIncreases)
            e.key: e.value.round()
        },
        if (biggestTitle != null)
          "biggestExpense": {
            "title": biggestTitle,
            "amount": biggestAmount.round()
          },
      };
}

Map<String, double> _sortedTotals(Iterable<SummaryItem> items) {
  Map<String, double> totals = {};
  for (SummaryItem item in items)
    totals[item.category] = (totals[item.category] ?? 0) + item.amount;
  List<MapEntry<String, double>> sorted = totals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return Map.fromEntries(sorted);
}

MonthStats computeMonthStats(
    DateTime month, List<SummaryItem> thisMonth, List<SummaryItem> lastMonth) {
  List<SummaryItem> expenses = thisMonth.where((i) => !i.isIncome).toList();
  List<SummaryItem> previousExpenses =
      lastMonth.where((i) => !i.isIncome).toList();
  SummaryItem? biggest;
  for (SummaryItem item in expenses)
    if (biggest == null || item.amount > biggest.amount) biggest = item;
  return MonthStats(
    month: DateTime(month.year, month.month),
    spent: expenses.fold(0, (sum, i) => sum + i.amount),
    income:
        thisMonth.where((i) => i.isIncome).fold(0, (sum, i) => sum + i.amount),
    count: expenses.length,
    byCategory: _sortedTotals(expenses),
    previousSpent: previousExpenses.fold(0, (sum, i) => sum + i.amount),
    previousByCategory: _sortedTotals(previousExpenses),
    biggestTitle: biggest == null
        ? null
        : (biggest.title.trim().isEmpty
            ? biggest.category
            : biggest.title.trim()),
    biggestAmount: biggest?.amount ?? 0,
  );
}

String _money(double amount) {
  String digits = amount.round().abs().toString();
  // Indian grouping: 1,23,45,678
  String last3 =
      digits.length > 3 ? digits.substring(digits.length - 3) : digits;
  String rest = digits.length > 3 ? digits.substring(0, digits.length - 3) : "";
  List<String> groups = [];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return "₹" + [...groups, last3].join(",");
}

String formatSummaryMoney(double amount) => _money(amount);

/// A summary without AI, from the numbers alone
String plainMonthSummary(MonthStats stats) {
  String month = monthName(stats.month);
  String previous = monthName(previousMonth(stats.month));
  if (stats.count == 0 && stats.income == 0)
    return "Nothing was recorded in " + month + ".";
  List<String> sentences = [];
  String spent = "You spent " + _money(stats.spent) + " in " + month;
  double? change = stats.changePercent;
  if (change == null) {
    spent += ".";
  } else if (change.abs() < 1) {
    spent += ", about the same as " + previous + ".";
  } else {
    spent += ", " +
        change.abs().round().toString() +
        "% " +
        (change > 0 ? "more" : "less") +
        " than " +
        previous +
        " (" +
        _money(stats.previousSpent) +
        ").";
  }
  sentences.add(spent);
  List<MapEntry<String, double>> top =
      stats.byCategory.entries.take(3).toList();
  if (top.isNotEmpty)
    sentences.add("Most went to " +
        _joinNames([
          for (MapEntry<String, double> e in top)
            e.key + " (" + _money(e.value) + ")"
        ]) +
        ".");
  List<MapEntry<String, double>> increases = stats.biggestIncreases;
  if (change != null && change > 5 && increases.isNotEmpty)
    sentences.add("The biggest rise was " +
        increases.first.key +
        ", up " +
        _money(increases.first.value) +
        ".");
  if (stats.income > 0)
    sentences.add(stats.saved >= 0
        ? "You earned " +
            _money(stats.income) +
            " and kept " +
            _money(stats.saved) +
            "."
        : "You spent " + _money(-stats.saved) + " more than you earned.");
  return sentences.join(" ");
}

String _joinNames(List<String> names) {
  if (names.length <= 1) return names.join();
  return names.sublist(0, names.length - 1).join(", ") + " and " + names.last;
}

Future<AllWallets> _allWallets() async {
  List<TransactionWallet> wallets = await database.getAllWallets();
  return AllWallets(
    list: wallets,
    indexedByPk: {for (TransactionWallet w in wallets) w.walletPk: w},
  );
}

Future<List<SummaryItem>> _itemsFor(DateTime month, AllWallets wallets,
    Map<String, String> categoryNames) async {
  DateTime start = DateTime(month.year, month.month);
  DateTime end = DateTime(month.year, month.month + 1);
  List<Transaction> transactions = await (database.select(database.transactions)
        ..where((t) =>
            t.paid.equals(true) &
            t.dateCreated.isBiggerOrEqualValue(start) &
            t.dateCreated.isSmallerThanValue(end)))
      .get();
  return [
    for (Transaction t in transactions)
      // No transfers between accounts, and no loans
      if (t.categoryFk != "0" &&
          t.objectiveLoanFk == null &&
          t.type != TransactionSpecialType.credit &&
          t.type != TransactionSpecialType.debt)
        SummaryItem(
          amount: t.amount.abs() *
              amountRatioToPrimaryCurrencyGivenPk(wallets, t.walletFk),
          isIncome: t.income,
          category: categoryNames[t.categoryFk] ?? "Other",
          title: t.name,
        )
  ];
}

Future<MonthStats> loadMonthStats(DateTime month) async {
  AllWallets wallets = await _allWallets();
  Map<String, String> names = {
    for (TransactionCategory c in await database.getAllCategories())
      c.categoryPk: c.name
  };
  return computeMonthStats(
    month,
    await _itemsFor(month, wallets, names),
    await _itemsFor(previousMonth(month), wallets, names),
  );
}

class MonthSummary {
  MonthSummary(this.stats, this.text, {this.byAi = false});
  final MonthStats stats;
  final String text;
  final bool byAi;
}

/// The summary for [month], written once and kept. [refresh] writes it again.
Future<MonthSummary> monthSummary(DateTime month,
    {bool refresh = false}) async {
  MonthStats stats = await loadMonthStats(month);
  bool hinglish = AiSettings.repliesInHinglish;
  String key = "monthlySummary_" + monthKey(month) + (hinglish ? "_hing" : "");
  if (!refresh) {
    try {
      Map<String, dynamic> saved =
          jsonDecode(sharedPreferences.getString(key) ?? "");
      if (saved["spent"] == stats.spent.round())
        return MonthSummary(stats, saved["text"], byAi: saved["byAi"] == true);
    } catch (_) {}
  }
  String text = plainMonthSummary(stats);
  bool byAi = false;
  if (stats.count > 0 && AiSettings.isConfigured) {
    try {
      String reply = await AiSettings.client().chat(
        model: AiSettings.modelFor(AiSettings.provider),
        messages: [
          AiChatMessage(
              "system",
              "You write a short monthly money summary for someone using a personal expense app in India. "
                      "Write 3 to 4 sentences of plain text: no markdown, no lists, no greeting. "
                      "Use only the figures given, with the ₹ sign and Indian digit grouping. "
                      "Compare with the previous month, name the main categories and any big rise, "
                      "and end with one short, practical suggestion. Be warm and direct, not preachy." +
                  aiLanguageInstruction(hinglish)),
          AiChatMessage("user", jsonEncode(stats.toJson())),
        ],
      );
      String cleaned = reply.replaceAll(RegExp(r"[*#_`]"), "").trim();
      if (cleaned.length > 40) {
        text = cleaned;
        byAi = true;
      }
    } catch (e) {
      print("Monthly summary AI: " + e.toString());
    }
  }
  await sharedPreferences.setString(key,
      jsonEncode({"text": text, "byAi": byAi, "spent": stats.spent.round()}));
  return MonthSummary(stats, text, byAi: byAi);
}

/// The month the Home card offers: the one that just ended, during the
/// first week of the new month, unless dismissed
DateTime? monthToOfferSummary(DateTime now) {
  if (!monthlySummaryEnabled || now.day > 7) return null;
  DateTime month = previousMonth(DateTime(now.year, now.month));
  if (appStateSettings["monthlySummaryDismissed"] == monthKey(month))
    return null;
  return month;
}

const int _notificationId = 7101;

/// A notification on the 1st at 9 am: "Your November summary is ready"
Future<void> scheduleMonthlySummaryNotification() async {
  if (kIsWeb) return;
  try {
    await flutterLocalNotificationsPlugin.cancel(_notificationId);
    if (!monthlySummaryEnabled) return;
    tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    tz.TZDateTime when = tz.TZDateTime(tz.local, now.year, now.month + 1, 1, 9);
    String ended = monthName(DateTime(when.year, when.month - 1));
    await flutterLocalNotificationsPlugin.zonedSchedule(
      _notificationId,
      "Your " + ended + " summary is ready",
      "See how " + ended + " went compared with the month before",
      when,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'monthlySummary',
          'Monthly summary',
          channelDescription: "How last month went, on the 1st",
        ),
      ),
      payload: 'monthlySummary',
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  } catch (e) {
    print("Monthly summary notification: " + e.toString());
  }
}
