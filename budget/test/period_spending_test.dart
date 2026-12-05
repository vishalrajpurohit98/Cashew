import 'package:budget/struct/periodSpending.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Saturday 5 December 2026
  DateTime now = DateTime(2026, 12, 5, 9);
  List<SpendItem> items = [
    SpendItem(date: DateTime(2026, 12, 5, 8), amount: 50, categoryPk: "food"),
    SpendItem(date: DateTime(2026, 12, 4, 20), amount: 500, categoryPk: "travel"),
    SpendItem(date: DateTime(2026, 11, 30, 10), amount: 100, categoryPk: "food"),
    SpendItem(date: DateTime(2026, 11, 28), amount: 1000, categoryPk: "rent"),
    SpendItem(date: DateTime(2026, 3, 1), amount: 200, categoryPk: "bills"),
    SpendItem(date: DateTime(2025, 12, 31), amount: 999, categoryPk: "food"),
  ];

  test('week starts on the chosen day', () {
    var monday = periodRange(SpendPeriod.week, now, 1);
    expect(monday.start, DateTime(2026, 11, 30));
    expect(monday.end, DateTime(2026, 12, 6));
    var sunday = periodRange(SpendPeriod.week, now, 0);
    expect(sunday.start, DateTime(2026, 11, 29));
    var saturday = periodRange(SpendPeriod.week, now, 6);
    expect(saturday.start, DateTime(2026, 12, 5));
  });

  test('totals per period', () {
    expect(summarisePeriod(items, SpendPeriod.today, now).total, 50);
    expect(summarisePeriod(items, SpendPeriod.week, now).total, 650);
    expect(summarisePeriod(items, SpendPeriod.month, now).total, 550);
    PeriodSpending year = summarisePeriod(items, SpendPeriod.year, now);
    expect(year.total, 1850);
    expect(year.count, 5);
  });

  test('categories sorted with shares, extras grouped as Others', () {
    PeriodSpending year =
        summarisePeriod(items, SpendPeriod.year, now, maxSlices: 2);
    expect(year.slices.map((s) => s.categoryPk).toList(),
        ["rent", "travel", null]);
    expect(year.slices.last.amount, 350); // food 150 + bills 200
    expect(year.slices.fold(0.0, (a, s) => a + s.share), closeTo(1, 1e-9));
  });

  test('per day uses days so far', () {
    PeriodSpending month = summarisePeriod(items, SpendPeriod.month, now);
    expect(month.days, 5);
    expect(month.perDay, 110);
  });
}
