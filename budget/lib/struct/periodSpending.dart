// Spending for Today / This week / This month / This year, split by category.
// Pure Dart so it can be tested; the home card feeds it from the database.

enum SpendPeriod { today, week, month, year }

String periodLabel(SpendPeriod period) {
  switch (period) {
    case SpendPeriod.today:
      return "Today";
    case SpendPeriod.week:
      return "This week";
    case SpendPeriod.month:
      return "This month";
    case SpendPeriod.year:
      return "This year";
  }
}

/// [firstDayOfWeek]: 0 Sunday, 1 Monday, ... 6 Saturday
({DateTime start, DateTime end}) periodRange(
    SpendPeriod period, DateTime now, int firstDayOfWeek) {
  DateTime today = DateTime(now.year, now.month, now.day);
  switch (period) {
    case SpendPeriod.today:
      return (start: today, end: today);
    case SpendPeriod.week:
      // DateTime.weekday: Monday 1 ... Sunday 7; make Sunday 0
      int weekday = today.weekday % 7;
      int back = (weekday - firstDayOfWeek) % 7;
      DateTime start = DateTime(today.year, today.month, today.day - back);
      return (
        start: start,
        end: DateTime(start.year, start.month, start.day + 6)
      );
    case SpendPeriod.month:
      return (
        start: DateTime(now.year, now.month, 1),
        end: DateTime(now.year, now.month + 1, 0)
      );
    case SpendPeriod.year:
      return (start: DateTime(now.year, 1, 1), end: DateTime(now.year, 12, 31));
  }
}

class SpendItem {
  const SpendItem(
      {required this.date, required this.amount, required this.categoryPk});
  final DateTime date;
  // Positive spend in the main currency
  final double amount;
  final String categoryPk;
}

class CategorySlice {
  const CategorySlice(this.categoryPk, this.amount, this.share);
  // null for "Others"
  final String? categoryPk;
  final double amount;
  final double share;
}

class PeriodSpending {
  const PeriodSpending(
      {required this.total,
      required this.count,
      required this.slices,
      required this.days});
  final double total;
  final int count;
  final List<CategorySlice> slices;
  // Days of the period so far (for "per day")
  final int days;

  double get perDay => days <= 0 ? total : total / days;
}

/// Totals for [period]; the biggest [maxSlices] categories get their own
/// slice and the rest are grouped as "Others"
PeriodSpending summarisePeriod(
  List<SpendItem> items,
  SpendPeriod period,
  DateTime now, {
  int firstDayOfWeek = 1,
  int maxSlices = 5,
}) {
  var range = periodRange(period, now, firstDayOfWeek);
  DateTime endExclusive =
      DateTime(range.end.year, range.end.month, range.end.day + 1);
  Map<String, double> byCategory = {};
  double total = 0;
  int count = 0;
  for (SpendItem item in items) {
    if (item.date.isBefore(range.start) || !item.date.isBefore(endExclusive))
      continue;
    total += item.amount;
    count++;
    byCategory[item.categoryPk] =
        (byCategory[item.categoryPk] ?? 0) + item.amount;
  }
  List<MapEntry<String, double>> sorted = byCategory.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  List<CategorySlice> slices = [];
  double others = 0;
  for (int i = 0; i < sorted.length; i++) {
    if (i < maxSlices) {
      slices.add(CategorySlice(sorted[i].key, sorted[i].value,
          total == 0 ? 0 : sorted[i].value / total));
    } else {
      others += sorted[i].value;
    }
  }
  if (others > 0)
    slices.add(CategorySlice(null, others, total == 0 ? 0 : others / total));
  DateTime today = DateTime(now.year, now.month, now.day);
  DateTime lastDay = today.isBefore(range.end) ? today : range.end;
  int days = lastDay.difference(range.start).inHours ~/ 24 + 1;
  return PeriodSpending(
      total: total, count: count, slices: slices, days: days < 1 ? 1 : days);
}
