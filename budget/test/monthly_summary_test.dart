import 'package:budget/struct/monthlySummary.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

SummaryItem spend(double amount, String category, [String title = ""]) =>
    SummaryItem(
        amount: amount, isIncome: false, category: category, title: title);
SummaryItem earn(double amount) =>
    SummaryItem(amount: amount, isIncome: true, category: "Salary", title: "");

void main() {
  DateTime november = DateTime(2026, 11);

  test("counts spending, income and the change", () {
    MonthStats stats = computeMonthStats(november, [
      spend(15000, "Rent", "Rent"),
      spend(6000, "Food", "Zomato"),
      spend(3000, "Food", "Swiggy"),
      earn(80000),
    ], [
      spend(15000, "Rent"),
      spend(5000, "Food"),
    ]);
    expect(stats.spent, 24000);
    expect(stats.income, 80000);
    expect(stats.saved, 56000);
    expect(stats.count, 3);
    expect(stats.byCategory.keys.first, "Rent");
    expect(stats.byCategory["Food"], 9000);
    expect(stats.changePercent!.round(), 20);
    expect(stats.biggestIncreases.first.key, "Food");
    expect(stats.biggestTitle, "Rent");
  });

  test("the plain summary reads well", () {
    MonthStats stats = computeMonthStats(november, [
      spend(150000, "Rent"),
      spend(6000, "Food"),
      earn(200000),
    ], [
      spend(100000, "Rent"),
    ]);
    String text = plainMonthSummary(stats);
    expect(
        text,
        contains(
            "You spent ₹1,56,000 in November, 56% more than October (₹1,00,000)."));
    expect(text, contains("Most went to Rent (₹1,50,000) and Food (₹6,000)."));
    expect(text, contains("kept ₹44,000"));
  });

  test("no previous month, or nothing at all", () {
    expect(
        plainMonthSummary(
            computeMonthStats(november, [spend(500, "Food")], [])),
        startsWith("You spent ₹500 in November."));
    expect(plainMonthSummary(computeMonthStats(november, [], [])),
        "Nothing was recorded in November.");
  });

  test("January compares with December", () {
    expect(previousMonth(DateTime(2027, 1)), DateTime(2026, 12));
    expect(monthKey(DateTime(2027, 1)), "2027-01");
  });

  test("the Home card shows in the first week until dismissed", () {
    appStateSettings = {};
    expect(monthToOfferSummary(DateTime(2026, 12, 1)), DateTime(2026, 11));
    expect(monthToOfferSummary(DateTime(2026, 12, 8)), isNull);
    appStateSettings["monthlySummaryDismissed"] = "2026-11";
    expect(monthToOfferSummary(DateTime(2026, 12, 3)), isNull);
    appStateSettings = {"monthlySummary": false};
    expect(monthToOfferSummary(DateTime(2026, 12, 2)), isNull);
  });
}
