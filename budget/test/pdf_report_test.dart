import 'dart:io';

import 'package:budget/struct/pdfReport.dart';
import 'package:flutter_test/flutter_test.dart';

ReportRow row(int day, String title, String category, double amount,
        {bool income = false}) =>
    ReportRow(
        date: DateTime(2026, 11, day),
        title: title,
        category: category,
        account: "HDFC",
        amount: amount,
        isIncome: income);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("a month report builds a PDF", () async {
    ReportData data = ReportData(
      title: "November 2026",
      start: DateTime(2026, 11),
      end: DateTime(2026, 12),
      rows: [
        row(1, "Salary", "Income", 85000, income: true),
        row(2, "Rent", "Rent", 18000),
        row(3, "Zomato", "Food", 450),
        row(9, "Swiggy", "Food", 620),
        row(12, "Uber", "Travel", 340),
        row(18, "Amazon", "Shopping", 2499),
        row(21, "Airtel", "Bills", 599),
        row(27, "LIC premium", "Insurance", 12000),
      ],
      previousSpent: 30000,
      previousLabel: "October",
      taxLines: [
        (name: "Section 123 (was 80C)", used: 60000, limit: 150000),
        (name: "Section 126 (was 80D)", used: 25000, limit: 25000),
      ],
      taxYearLabel: "FY 2026-27",
      byYear: false,
    );
    expect(data.spent, 34508);
    expect(data.byCategory.keys.first, "Rent");
    expect(data.overTime.length, 5);
    List<int> bytes = await buildReportPdf(data);
    expect(String.fromCharCodes(bytes.take(5)), "%PDF-");
    Directory("build").createSync(recursive: true);
    File("build/sample-report.pdf")
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  });
}
