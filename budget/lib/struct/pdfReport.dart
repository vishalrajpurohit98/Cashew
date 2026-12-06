import 'dart:convert';
import 'dart:typed_data';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/monthlySummary.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/taxHelper.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

// A PDF report for a month or a year: totals, spending by category with
// bars, spending over time, tax-saver progress, the biggest expenses and
// (optionally) every transaction. Counted like the rest of the app:
// expenses and income in the main currency, no transfers or loans.

class ReportRow {
  ReportRow({
    required this.date,
    required this.title,
    required this.category,
    required this.account,
    required this.amount,
    required this.isIncome,
  });
  final DateTime date;
  final String title;
  final String category;
  final String account;

  /// Positive, in the main currency
  final double amount;
  final bool isIncome;
}

class ReportData {
  ReportData({
    required this.title,
    required this.start,
    required this.end,
    required this.rows,
    required this.previousSpent,
    required this.previousLabel,
    required this.taxLines,
    required this.taxYearLabel,
    required this.byYear,
  });
  final String title;
  final DateTime start;

  /// Exclusive
  final DateTime end;
  final List<ReportRow> rows;
  final double previousSpent;
  final String previousLabel;
  final List<({String name, double used, double limit})> taxLines;
  final String taxYearLabel;

  /// A year report (spending by month) or a month report (by week)
  final bool byYear;

  List<ReportRow> get expenses => rows.where((r) => !r.isIncome).toList();
  double get spent => expenses.fold(0, (s, r) => s + r.amount);
  double get income =>
      rows.where((r) => r.isIncome).fold(0, (s, r) => s + r.amount);

  Map<String, double> get byCategory {
    Map<String, double> totals = {};
    for (ReportRow r in expenses)
      totals[r.category] = (totals[r.category] ?? 0) + r.amount;
    return Map.fromEntries(
        totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// Spending per month (year report) or per week (month report)
  List<({String label, double amount})> get overTime {
    if (byYear) {
      return [
        for (int m = 1; m <= 12; m++)
          (
            label: monthNames[m - 1].substring(0, 3),
            amount: expenses
                .where((r) => r.date.month == m)
                .fold(0.0, (s, r) => s + r.amount)
          )
      ];
    }
    List<({String label, double amount})> weeks = [];
    DateTime from = start;
    while (from.isBefore(end)) {
      DateTime to = from.add(Duration(days: 7));
      if (to.isAfter(end)) to = end;
      weeks.add((
        label: from.day.toString() +
            "–" +
            to.subtract(Duration(days: 1)).day.toString(),
        amount: expenses
            .where((r) => !r.date.isBefore(from) && r.date.isBefore(to))
            .fold(0.0, (s, r) => s + r.amount)
      ));
      from = to;
    }
    return weeks;
  }
}

/// Indian grouping and the ₹ sign: ₹1,23,456
String reportMoney(double amount) => formatSummaryMoney(amount);

Future<List<ReportRow>> _rows(DateTime start, DateTime end) async {
  List<TransactionWallet> wallets = await database.getAllWallets();
  AllWallets allWallets = AllWallets(
    list: wallets,
    indexedByPk: {for (TransactionWallet w in wallets) w.walletPk: w},
  );
  Map<String, String> categories = {
    for (TransactionCategory c in await database.getAllCategories())
      c.categoryPk: c.name
  };
  List<Transaction> transactions = await (database.select(database.transactions)
        ..where((t) =>
            t.paid.equals(true) &
            t.dateCreated.isBiggerOrEqualValue(start) &
            t.dateCreated.isSmallerThanValue(end))
        ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
      .get();
  return [
    for (Transaction t in transactions)
      if (t.categoryFk != "0" &&
          t.objectiveLoanFk == null &&
          t.type != TransactionSpecialType.credit &&
          t.type != TransactionSpecialType.debt &&
          t.amount != 0)
        ReportRow(
          date: t.dateCreated,
          title: t.name.trim(),
          category: categories[t.categoryFk] ?? "Other",
          account: allWallets.indexedByPk[t.walletFk]?.name ?? "",
          amount: t.amount.abs() *
              amountRatioToPrimaryCurrencyGivenPk(allWallets, t.walletFk),
          isIncome: t.income,
        )
  ];
}

Future<List<({String name, double used, double limit})>> _taxLines(
    ({DateTime start, DateTime end, String label}) year) async {
  Map<String, dynamic> config = {};
  try {
    config = Map<String, dynamic>.from(
        jsonDecode(appStateSettings["taxSections"] ?? "{}"));
  } catch (_) {}
  List<Transaction> transactions = await (database.select(database.transactions)
        ..where((t) =>
            t.paid.equals(true) &
            t.income.equals(false) &
            t.dateCreated.isBiggerOrEqualValue(year.start) &
            t.dateCreated.isSmallerThanValue(
                DateTime(year.end.year, year.end.month, year.end.day + 1))))
      .get();
  List<TransactionWallet> wallets = await database.getAllWallets();
  AllWallets allWallets = AllWallets(
    list: wallets,
    indexedByPk: {for (TransactionWallet w in wallets) w.walletPk: w},
  );
  const names = {
    "80C": "Section 123 (was 80C)",
    "80D": "Section 126 (was 80D)",
    "NPS": "NPS, section 124 (was 80CCD)",
  };
  return [
    for (TaxSection section in taxSections)
      (
        name: names[section.key] ?? section.key,
        used: transactions
            .where((t) => countsForTaxSection(section,
                categoryPk: t.categoryFk,
                subCategoryPk: t.subCategoryFk,
                title: t.name,
                note: t.note,
                chosenCategoryPks: List<String>.from(
                    config["categories-" + section.key] ?? [])))
            .fold(
                0.0,
                (s, t) =>
                    s +
                    t.amount.abs() *
                        amountRatioToPrimaryCurrencyGivenPk(
                            allWallets, t.walletFk)),
        limit: taxSectionLimit(section.key,
            selfSenior: config["selfSenior"] == true,
            includeParents: config["includeParents"] == true,
            parentsSenior: config["parentsSenior"] == true),
      )
  ];
}

/// The numbers for a month ([month] set) or a calendar year
Future<ReportData> loadReport({DateTime? month, int? year}) async {
  bool byYear = month == null;
  DateTime start = byYear ? DateTime(year!) : DateTime(month.year, month.month);
  DateTime end =
      byYear ? DateTime(year! + 1) : DateTime(month.year, month.month + 1);
  DateTime previousStart =
      byYear ? DateTime(year! - 1) : DateTime(month.year, month.month - 1);
  List<ReportRow> previous = await _rows(previousStart, start);
  var taxYearRange = taxYear(
      byYear ? DateTime(year!, 12, 31) : end.subtract(Duration(days: 1)));
  return ReportData(
    title: byYear
        ? year.toString()
        : monthName(month) + " " + month.year.toString(),
    start: start,
    end: end,
    rows: await _rows(start, end),
    previousSpent:
        previous.where((r) => !r.isIncome).fold(0.0, (s, r) => s + r.amount),
    previousLabel:
        byYear ? (year! - 1).toString() : monthName(previousMonth(month)),
    taxLines: await _taxLines(taxYearRange),
    taxYearLabel: taxYearRange.label,
    byYear: byYear,
  );
}

const PdfColor _accent = PdfColor.fromInt(0xFF3F51B5);
const PdfColor _soft = PdfColor.fromInt(0xFF6B7280);
const PdfColor _line = PdfColor.fromInt(0xFFE5E7EB);
const PdfColor _red = PdfColor.fromInt(0xFFC62828);
const PdfColor _green = PdfColor.fromInt(0xFF2E7D32);

String _day(DateTime d) =>
    d.day.toString().padLeft(2, "0") +
    " " +
    monthNames[d.month - 1].substring(0, 3) +
    " " +
    d.year.toString();

/// The report as PDF bytes
Future<Uint8List> buildReportPdf(ReportData data,
    {bool includeTransactions = true}) async {
  pw.Font regular =
      pw.Font.ttf(await rootBundle.load("assets/fonts/Inter-Regular.ttf"));
  pw.Font bold =
      pw.Font.ttf(await rootBundle.load("assets/fonts/Inter-Bold.ttf"));
  pw.Document doc = pw.Document(
    title: "Kharcha report " + data.title,
    author: "Kharcha",
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  double spent = data.spent;
  double income = data.income;
  double? change = data.previousSpent <= 0
      ? null
      : (spent - data.previousSpent) / data.previousSpent * 100;

  pw.Widget heading(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
        child: pw.Text(text,
            style: pw.TextStyle(
                fontSize: 13, fontWeight: pw.FontWeight.bold, color: _accent)),
      );

  pw.Widget tile(String label, String value, {PdfColor? color}) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 4),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _line),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(label, style: pw.TextStyle(fontSize: 9, color: _soft)),
              pw.SizedBox(height: 3),
              pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: color)),
            ],
          ),
        ),
      );

  pw.Widget bar(double fraction, {PdfColor color = _accent}) {
    double width = 160 * fraction.clamp(0.0, 1.0);
    return pw.Container(
      width: 160,
      height: 7,
      decoration: pw.BoxDecoration(
          color: _line, borderRadius: pw.BorderRadius.circular(3.5)),
      alignment: pw.Alignment.centerLeft,
      child: width <= 0
          ? pw.SizedBox()
          : pw.Container(
              width: width < 3 ? 3 : width,
              height: 7,
              decoration: pw.BoxDecoration(
                  color: color,
                  // Round only bars long enough to hold the curve
                  borderRadius:
                      width >= 7 ? pw.BorderRadius.circular(3.5) : null),
            ),
    );
  }

  Map<String, double> categories = data.byCategory;
  List<({String label, double amount})> overTime = data.overTime;
  double maxOverTime =
      overTime.fold(0.0, (m, e) => e.amount > m ? e.amount : m);
  List<ReportRow> biggest = [...data.expenses]
    ..sort((a, b) => b.amount.compareTo(a.amount));

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
    footer: (context) => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text("Kharcha · " + data.title,
            style: pw.TextStyle(fontSize: 8, color: _soft)),
        pw.Text(
            "Page " +
                context.pageNumber.toString() +
                " of " +
                context.pagesCount.toString(),
            style: pw.TextStyle(fontSize: 8, color: _soft)),
      ],
    ),
    build: (context) => [
      pw.Text("Kharcha report",
          style: pw.TextStyle(fontSize: 11, color: _soft)),
      pw.Text(data.title,
          style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
      pw.Text(
          _day(data.start) +
              " to " +
              _day(data.end.subtract(Duration(days: 1))) +
              " · made " +
              _day(DateTime.now()),
          style: pw.TextStyle(fontSize: 9, color: _soft)),
      pw.SizedBox(height: 14),
      pw.Row(children: [
        tile("Spent", reportMoney(spent)),
        tile("Earned", reportMoney(income)),
        tile(income - spent >= 0 ? "Kept" : "Overspent",
            reportMoney((income - spent).abs()),
            color: income - spent >= 0 ? _green : _red),
        tile(
            "vs " + data.previousLabel,
            change == null
                ? "–"
                : (change >= 0 ? "+" : "−") +
                    change.abs().round().toString() +
                    "%",
            color: change == null ? null : (change > 0 ? _red : _green)),
      ]),
      heading("Spending by category"),
      if (categories.isEmpty)
        pw.Text("No spending in this period.",
            style: pw.TextStyle(fontSize: 10, color: _soft)),
      for (MapEntry<String, double> entry in categories.entries)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Row(children: [
            pw.SizedBox(
                width: 150,
                child: pw.Text(entry.key, style: pw.TextStyle(fontSize: 10))),
            bar(spent <= 0 ? 0 : entry.value / spent),
            pw.SizedBox(width: 10),
            pw.SizedBox(
              width: 34,
              child: pw.Text(
                  (spent <= 0 ? 0 : entry.value / spent * 100)
                          .round()
                          .toString() +
                      "%",
                  style: pw.TextStyle(fontSize: 9, color: _soft),
                  textAlign: pw.TextAlign.right),
            ),
            pw.Expanded(
              child: pw.Text(reportMoney(entry.value),
                  style: pw.TextStyle(
                      fontSize: 10, fontWeight: pw.FontWeight.bold),
                  textAlign: pw.TextAlign.right),
            ),
          ]),
        ),
      heading(data.byYear ? "Spending by month" : "Spending by week"),
      pw.Container(
        height: 120,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (var point in overTime)
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 3),
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Text(
                          point.amount <= 0
                              ? ""
                              : (point.amount >= 100000
                                  ? (point.amount / 100000).toStringAsFixed(1) +
                                      "L"
                                  : point.amount >= 1000
                                      ? (point.amount / 1000)
                                              .toStringAsFixed(1) +
                                          "k"
                                      : point.amount.round().toString()),
                          style: pw.TextStyle(fontSize: 7, color: _soft)),
                      pw.SizedBox(height: 2),
                      pw.Container(
                        height: maxOverTime <= 0
                            ? 0
                            : 80 * point.amount / maxOverTime,
                        decoration: pw.BoxDecoration(
                            color: _accent,
                            borderRadius: const pw.BorderRadius.vertical(
                                top: pw.Radius.circular(3))),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(point.label, style: pw.TextStyle(fontSize: 7)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      heading("Tax saver · " + data.taxYearLabel),
      pw.Text(
          "Payments counted toward each deduction this financial year (as set up in Kharcha's Tax saver). A guide, not tax advice.",
          style: pw.TextStyle(fontSize: 8.5, color: _soft)),
      pw.SizedBox(height: 6),
      for (var line in data.taxLines)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Row(children: [
            pw.SizedBox(
                width: 150,
                child: pw.Text(line.name, style: pw.TextStyle(fontSize: 10))),
            bar(line.limit <= 0 ? 0 : line.used / line.limit,
                color: line.used >= line.limit ? _green : _accent),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Text(
                  reportMoney(line.used) + " of " + reportMoney(line.limit),
                  style: pw.TextStyle(fontSize: 10),
                  textAlign: pw.TextAlign.right),
            ),
          ]),
        ),
      if (biggest.isNotEmpty) heading("Biggest expenses"),
      if (biggest.isNotEmpty)
        pw.Table.fromTextArray(
          headers: ["Date", "Title", "Category", "Amount"],
          data: [
            for (ReportRow r in biggest.take(10))
              [
                _day(r.date),
                r.title.isEmpty ? r.category : r.title,
                r.category,
                reportMoney(r.amount)
              ]
          ],
          headerStyle:
              pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: pw.TextStyle(fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: _line),
          cellAlignments: {3: pw.Alignment.centerRight},
          border: null,
          cellPadding:
              const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        ),
      if (includeTransactions && data.rows.isNotEmpty) ...[
        heading("All transactions (" + data.rows.length.toString() + ")"),
        pw.Table.fromTextArray(
          headers: ["Date", "Title", "Category", "Account", "Amount"],
          data: [
            for (ReportRow r in data.rows)
              [
                _day(r.date),
                r.title.isEmpty ? r.category : r.title,
                r.category,
                r.account,
                (r.isIncome ? "+" : "−") + reportMoney(r.amount),
              ]
          ],
          headerStyle:
              pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          cellStyle: pw.TextStyle(fontSize: 8.5),
          headerDecoration: pw.BoxDecoration(color: _line),
          cellAlignments: {4: pw.Alignment.centerRight},
          oddRowDecoration:
              pw.BoxDecoration(color: PdfColor.fromInt(0xFFF7F7FA)),
          border: null,
          cellPadding:
              const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        ),
      ],
    ],
  ));
  return await doc.save();
}
