import 'dart:math';

import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';

// Answers spending questions from the user's own transactions. Plain Dart:
// the app loads the transactions, this file filters and summarises them.
// Nothing here is sent to the AI.

class AnalyticsEntry {
  const AnalyticsEntry({
    required this.id,
    required this.title,
    required this.amount,
    required this.date,
    required this.categoryPk,
    required this.categoryName,
    this.subCategoryPk,
    this.subCategoryName,
    required this.walletPk,
  });

  final String id;
  final String title;

  /// In the main currency; negative for spending, positive for income
  final double amount;
  final DateTime date;
  final String categoryPk;
  final String categoryName;
  final String? subCategoryPk;
  final String? subCategoryName;
  final String walletPk;

  bool get isIncome => amount > 0;
  double get size => amount.abs();
}

/// Which transactions a query covers, with names already matched to ids
class AnalyticsFilter {
  const AnalyticsFilter({
    this.mainCategoryPks = const {},
    this.subCategoryPks = const {},
    this.search,
    this.walletPk,
    this.from,
    this.to,
    this.includeExpenses = true,
    this.includeIncome = false,
  });

  final Set<String> mainCategoryPks;
  final Set<String> subCategoryPks;
  final String? search;
  final String? walletPk;
  final DateTime? from;

  /// Inclusive: the whole of this day counts
  final DateTime? to;
  final bool includeExpenses;
  final bool includeIncome;

  bool get filtersCategories =>
      mainCategoryPks.isNotEmpty || subCategoryPks.isNotEmpty;

  bool matches(AnalyticsEntry entry) {
    if (entry.isIncome && !includeIncome) return false;
    if (!entry.isIncome && !includeExpenses) return false;
    if (entry.amount == 0) return false;
    if (from != null && entry.date.isBefore(_startOfDay(from!))) return false;
    if (to != null &&
        !entry.date.isBefore(_startOfDay(to!).add(Duration(days: 1))))
      return false;
    if (walletPk != null && entry.walletPk != walletPk) return false;
    if (filtersCategories &&
        !mainCategoryPks.contains(entry.categoryPk) &&
        !(entry.subCategoryPk != null &&
            subCategoryPks.contains(entry.subCategoryPk))) return false;
    if (search != null && search!.trim() != "") {
      String wanted = search!.trim().toLowerCase();
      if (!entry.title.toLowerCase().contains(wanted)) return false;
    }
    return true;
  }
}

DateTime _startOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);

class AnalyticsRow {
  const AnalyticsRow(this.label, this.amount, this.count);
  final String label;

  /// Total size of the payments in this row (always positive)
  final double amount;
  final int count;
}

class AnalyticsResult {
  AnalyticsResult({
    required this.kind,
    required this.entries,
    required this.total,
    required this.headline,
    required this.headlineLabel,
    this.rows = const [],
    this.highlight,
    this.insights = const [],
    this.from,
    this.to,
  });

  final AiQueryKind kind;

  /// Matching payments, most relevant first
  final List<AnalyticsEntry> entries;
  final double total;

  /// The main number to show, already formatted
  final String headline;
  final String headlineLabel;
  final List<AnalyticsRow> rows;

  /// The single payment the question was about (biggest, smallest)
  final AnalyticsEntry? highlight;
  final List<String> insights;
  final DateTime? from;
  final DateTime? to;

  /// Every matching payment (for charts); [entries] may be cut short
  List<AnalyticsEntry> matched = const [];

  bool get isEmpty => entries.isEmpty;

  /// Spending over the period, by day (or by month for long periods), for a
  /// chart. Empty when there is too little to chart.
  List<SpendingPoint> spendingOverTime({DateTime? today}) =>
      spendingSeries(matched, from: from, to: to, today: today);
}

class SpendingPoint {
  const SpendingPoint(this.start, this.label, this.amount,
      {this.byMonth = false});
  final DateTime start;
  final String label;
  final double amount;
  final bool byMonth;
}

/// Totals of [entries] per day from [from] to [to] (clamped to today), or per
/// month when that covers more than 62 days. Uses expenses when there are any.
List<SpendingPoint> spendingSeries(
  List<AnalyticsEntry> entries, {
  DateTime? from,
  DateTime? to,
  DateTime? today,
}) {
  DateTime now = today ?? DateTime.now();
  List<AnalyticsEntry> use = entries.where((e) => !e.isIncome).toList();
  if (use.isEmpty) use = entries;
  if (use.isEmpty) return [];
  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  use = use
      .where((e) =>
          (from == null || !dayOf(e.date).isBefore(dayOf(from))) &&
          (to == null || !dayOf(e.date).isAfter(dayOf(to))))
      .toList();
  if (use.isEmpty) return [];
  List<DateTime> dates = use.map((e) => dayOf(e.date)).toList()..sort();
  DateTime start = dayOf(from ?? dates.first);
  DateTime end = dayOf(to ?? dates.last);
  if (end.isAfter(dayOf(now)) && !dates.last.isAfter(dayOf(now)))
    end = dayOf(now);
  if (end.isBefore(dates.last)) end = dates.last;
  if (start.isAfter(dates.first)) start = dates.first;
  int span = end.difference(start).inHours ~/ 24 + 1;

  List<SpendingPoint> points = [];
  if (span <= 62) {
    Map<DateTime, double> totals = {};
    for (AnalyticsEntry e in use)
      totals[dayOf(e.date)] = (totals[dayOf(e.date)] ?? 0) + e.size;
    for (DateTime d = start;
        !d.isAfter(end);
        d = DateTime(d.year, d.month, d.day + 1)) {
      points.add(SpendingPoint(
          d, d.day.toString() + " " + _months[d.month - 1], totals[d] ?? 0));
    }
  } else {
    Map<DateTime, double> totals = {};
    for (AnalyticsEntry e in use) {
      DateTime m = DateTime(e.date.year, e.date.month);
      totals[m] = (totals[m] ?? 0) + e.size;
    }
    for (DateTime m = DateTime(start.year, start.month);
        !m.isAfter(DateTime(end.year, end.month));
        m = DateTime(m.year, m.month + 1)) {
      points.add(SpendingPoint(
          m,
          _months[m.month - 1] +
              (m.year != now.year ? " " + (m.year % 100).toString() : ""),
          totals[m] ?? 0,
          byMonth: true));
    }
  }
  if (points.length < 2) return [];
  return points;
}

const List<String> _months = [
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

String describeDay(DateTime date, {DateTime? today}) {
  DateTime now = today ?? DateTime.now();
  String text = date.day.toString() + " " + _months[date.month - 1];
  if (date.year != now.year) text += " " + date.year.toString();
  return text;
}

String describePeriod(DateTime? from, DateTime? to, {DateTime? today}) {
  DateTime now = today ?? DateTime.now();
  if (from == null && to == null) return "all time";
  if (from != null &&
      from.day == 1 &&
      (to == null ||
          (to.year == from.year && to.month == from.month) ||
          _startOfDay(to) == _startOfDay(now))) {
    bool sameMonthAsTo =
        to == null || (to.year == from.year && to.month == from.month);
    if (sameMonthAsTo) {
      if (from.year == now.year && from.month == now.month) return "this month";
      return _months[from.month - 1] +
          (from.year != now.year ? " " + from.year.toString() : "");
    }
  }
  if (from != null && to != null)
    return describeDay(from, today: now) + " – " + describeDay(to, today: now);
  if (from != null) return "since " + describeDay(from, today: now);
  return "until " + describeDay(to!, today: now);
}

int _daysCovered(List<AnalyticsEntry> entries, DateTime? from, DateTime? to,
    DateTime today) {
  DateTime start = from ??
      (entries.isEmpty
          ? today
          : entries.map((e) => e.date).reduce((a, b) => a.isBefore(b) ? a : b));
  DateTime end = to ?? today;
  if (end.isAfter(today)) end = today;
  int days = DateTime.utc(end.year, end.month, end.day)
          .difference(DateTime.utc(start.year, start.month, start.day))
          .inDays +
      1;
  return max(days, 1);
}

List<AnalyticsRow> groupEntries(
    List<AnalyticsEntry> entries, AiQueryGroup group,
    {bool bySubcategory = false}) {
  Map<String, double> totals = {};
  Map<String, int> counts = {};
  Map<String, DateTime> sortKeys = {};
  for (AnalyticsEntry entry in entries) {
    String label;
    switch (group) {
      case AiQueryGroup.category:
        label = bySubcategory
            ? (entry.subCategoryName ?? entry.categoryName)
            : entry.categoryName;
        break;
      case AiQueryGroup.month:
        label =
            _months[entry.date.month - 1] + " " + entry.date.year.toString();
        sortKeys[label] = DateTime(entry.date.year, entry.date.month);
        break;
      case AiQueryGroup.day:
        label = describeDay(entry.date);
        sortKeys[label] = _startOfDay(entry.date);
        break;
      case AiQueryGroup.title:
        label = entry.title.trim() == "" ? "(no title)" : entry.title.trim();
        break;
    }
    totals[label] = (totals[label] ?? 0) + entry.size;
    counts[label] = (counts[label] ?? 0) + 1;
  }
  List<AnalyticsRow> rows = [
    for (String label in totals.keys)
      AnalyticsRow(label, totals[label]!, counts[label]!)
  ];
  if (group == AiQueryGroup.month || group == AiQueryGroup.day) {
    rows.sort((a, b) => sortKeys[b.label]!.compareTo(sortKeys[a.label]!));
  } else {
    rows.sort((a, b) => b.amount.compareTo(a.amount));
  }
  return rows;
}

String _percent(double part, double whole) {
  if (whole == 0) return "0%";
  double value = part / whole * 100;
  return (value >= 10 || value == 0
          ? value.round().toString()
          : value.toStringAsFixed(1)) +
      "%";
}

AnalyticsResult runAnalytics({
  required AiQuery query,
  required AnalyticsFilter filter,
  required List<AnalyticsEntry> allEntries,
  required String Function(double amount) money,
  List<AnalyticsEntry> previousPeriodEntries = const [],
  DateTime? today,
}) {
  AnalyticsResult result = _runAnalytics(
    query: query,
    filter: filter,
    allEntries: allEntries,
    money: money,
    previousPeriodEntries: previousPeriodEntries,
    today: today,
  );
  List<AnalyticsEntry> matched = allEntries.where(filter.matches).toList();
  if (query.kind == AiQueryKind.analysis)
    matched = allEntries
        .where((e) => !e.isIncome)
        .where(AnalyticsFilter(
          mainCategoryPks: filter.mainCategoryPks,
          subCategoryPks: filter.subCategoryPks,
          search: filter.search,
          walletPk: filter.walletPk,
          from: filter.from,
          to: filter.to,
          includeExpenses: true,
          includeIncome: false,
        ).matches)
        .toList();
  result.matched = matched;
  return result;
}

AnalyticsResult _runAnalytics({
  required AiQuery query,
  required AnalyticsFilter filter,
  required List<AnalyticsEntry> allEntries,
  required String Function(double amount) money,
  List<AnalyticsEntry> previousPeriodEntries = const [],
  DateTime? today,
}) {
  DateTime now = today ?? DateTime.now();
  List<AnalyticsEntry> entries = allEntries.where(filter.matches).toList();
  double total = entries.fold(0.0, (sum, e) => sum + e.size);
  String period = describePeriod(filter.from, filter.to, today: now);
  bool oneMainCategory =
      filter.mainCategoryPks.length == 1 && filter.subCategoryPks.isEmpty;
  bool spending = filter.includeExpenses && !filter.includeIncome;
  String what = spending
      ? "Spent"
      : filter.includeIncome && !filter.includeExpenses
          ? "Received"
          : "Total";

  List<AnalyticsEntry> byDate = List.of(entries)
    ..sort((a, b) => b.date.compareTo(a.date));
  List<AnalyticsEntry> bySize = List.of(entries)
    ..sort((a, b) => b.size.compareTo(a.size));

  List<AnalyticsRow> categoryRows() =>
      groupEntries(entries, AiQueryGroup.category,
          bySubcategory: oneMainCategory);

  switch (query.kind) {
    case AiQueryKind.max:
    case AiQueryKind.min:
      List<AnalyticsEntry> ordered =
          query.kind == AiQueryKind.max ? bySize : bySize.reversed.toList();
      AnalyticsEntry? top = ordered.isEmpty ? null : ordered.first;
      return AnalyticsResult(
        kind: query.kind,
        entries: ordered.take(query.limit ?? 10).toList(),
        total: total,
        highlight: top,
        headline: top == null ? money(0) : money(top.size),
        headlineLabel: top == null
            ? "No payments found · " + period
            : (query.kind == AiQueryKind.max ? "Biggest" : "Smallest") +
                " single " +
                (top.isIncome ? "income" : "payment") +
                " · " +
                period,
        insights: top == null
            ? []
            : [
                top.title +
                    " on " +
                    describeDay(top.date, today: now) +
                    ", under " +
                    (top.subCategoryName ?? top.categoryName) +
                    ".",
                if (entries.length > 1)
                  "That's " +
                      _percent(top.size, total) +
                      " of the " +
                      money(total) +
                      " across " +
                      entries.length.toString() +
                      " payments " +
                      period +
                      ".",
              ],
        from: filter.from,
        to: filter.to,
      );

    case AiQueryKind.average:
      int days = _daysCovered(entries, filter.from, filter.to, now);
      double perPayment = entries.isEmpty ? 0 : total / entries.length;
      return AnalyticsResult(
        kind: query.kind,
        entries: byDate.take(query.limit ?? 20).toList(),
        total: total,
        headline: money(perPayment),
        headlineLabel: "Average per payment · " + period,
        insights: [
          "About " +
              money(total / days) +
              " a day over " +
              days.toString() +
              " days.",
          what +
              " " +
              money(total) +
              " in " +
              entries.length.toString() +
              " payments.",
        ],
        rows: categoryRows(),
        from: filter.from,
        to: filter.to,
      );

    case AiQueryKind.count:
      return AnalyticsResult(
        kind: query.kind,
        entries: byDate.take(query.limit ?? 20).toList(),
        total: total,
        headline: entries.length.toString(),
        headlineLabel:
            (entries.length == 1 ? "payment" : "payments") + " · " + period,
        insights: [if (entries.isNotEmpty) "Together " + money(total) + "."],
        rows: categoryRows(),
        from: filter.from,
        to: filter.to,
      );

    case AiQueryKind.breakdown:
      AiQueryGroup group = query.groupBy ?? AiQueryGroup.category;
      List<AnalyticsRow> rows = groupEntries(entries, group,
          bySubcategory: group == AiQueryGroup.category && oneMainCategory);
      return AnalyticsResult(
        kind: query.kind,
        entries: byDate.take(query.limit ?? 20).toList(),
        total: total,
        headline: money(total),
        headlineLabel: what + " · " + period,
        rows: rows,
        insights: [
          if (rows.isNotEmpty)
            "Largest: " +
                rows.first.label +
                ", " +
                money(rows.first.amount) +
                " (" +
                _percent(rows.first.amount, total) +
                ").",
        ],
        from: filter.from,
        to: filter.to,
      );

    case AiQueryKind.analysis:
      return _analysis(
        query: query,
        filter: filter,
        allEntries: allEntries,
        previousPeriodEntries: previousPeriodEntries,
        money: money,
        now: now,
        period: period,
      );

    case AiQueryKind.total:
    case AiQueryKind.list:
      List<AnalyticsRow> rows = categoryRows();
      int days = _daysCovered(entries, filter.from, filter.to, now);
      return AnalyticsResult(
        kind: query.kind,
        entries: byDate
            .take(query.limit ?? (query.kind == AiQueryKind.list ? 50 : 20))
            .toList(),
        total: total,
        headline: money(total),
        headlineLabel: what +
            " · " +
            period +
            " · " +
            entries.length.toString() +
            (entries.length == 1 ? " payment" : " payments"),
        rows: rows.length > 1 ? rows : [],
        insights: entries.isEmpty
            ? []
            : [
                if (rows.length > 1)
                  "Most went to " +
                      rows.first.label +
                      ": " +
                      money(rows.first.amount) +
                      " (" +
                      _percent(rows.first.amount, total) +
                      ").",
                "Biggest payment: " +
                    bySize.first.title +
                    ", " +
                    money(bySize.first.size) +
                    " on " +
                    describeDay(bySize.first.date, today: now) +
                    ".",
                if (days > 1) "About " + money(total / days) + " a day.",
              ],
        from: filter.from,
        to: filter.to,
      );
  }
}

AnalyticsResult _analysis({
  required AiQuery query,
  required AnalyticsFilter filter,
  required List<AnalyticsEntry> allEntries,
  required List<AnalyticsEntry> previousPeriodEntries,
  required String Function(double amount) money,
  required DateTime now,
  required String period,
}) {
  AnalyticsFilter spendingFilter = AnalyticsFilter(
    mainCategoryPks: filter.mainCategoryPks,
    subCategoryPks: filter.subCategoryPks,
    search: filter.search,
    walletPk: filter.walletPk,
    from: filter.from,
    to: filter.to,
    includeExpenses: true,
    includeIncome: false,
  );
  AnalyticsFilter incomeFilter = AnalyticsFilter(
    walletPk: filter.walletPk,
    from: filter.from,
    to: filter.to,
    includeExpenses: false,
    includeIncome: true,
  );
  List<AnalyticsEntry> spending =
      allEntries.where(spendingFilter.matches).toList();
  List<AnalyticsEntry> income = allEntries.where(incomeFilter.matches).toList();
  double spent = spending.fold(0.0, (sum, e) => sum + e.size);
  double received = income.fold(0.0, (sum, e) => sum + e.size);
  double previousSpent = previousPeriodEntries
      .where((e) => !e.isIncome)
      .where((e) =>
          (!spendingFilter.filtersCategories) ||
          spendingFilter.mainCategoryPks.contains(e.categoryPk) ||
          (e.subCategoryPk != null &&
              spendingFilter.subCategoryPks.contains(e.subCategoryPk)))
      .fold(0.0, (sum, e) => sum + e.size);

  List<AnalyticsRow> rows = groupEntries(spending, AiQueryGroup.category);
  List<AnalyticsRow> payees = groupEntries(spending, AiQueryGroup.title);
  List<AnalyticsEntry> bySize = List.of(spending)
    ..sort((a, b) => b.size.compareTo(a.size));
  List<AnalyticsEntry> byDate = List.of(spending)
    ..sort((a, b) => b.date.compareTo(a.date));
  int days = _daysCovered(spending, filter.from, filter.to, now);

  List<String> insights = [];
  if (spending.isEmpty) {
    insights.add("No spending recorded " + period + ".");
  } else {
    insights.add(spending.length.toString() +
        " payments, about " +
        money(spent / days) +
        " a day.");
    if (previousSpent > 0) {
      double change = (spent - previousSpent) / previousSpent * 100;
      insights.add((change >= 0 ? "Up " : "Down ") +
          change.abs().round().toString() +
          "% from the period before (" +
          money(previousSpent) +
          ").");
    }
    if (rows.isNotEmpty)
      insights.add("Top category: " +
          rows.first.label +
          ", " +
          money(rows.first.amount) +
          " (" +
          _percent(rows.first.amount, spent) +
          ").");
    insights.add("Biggest spend: " +
        bySize.first.title +
        ", " +
        money(bySize.first.size) +
        " on " +
        describeDay(bySize.first.date, today: now) +
        ".");
    AnalyticsRow? frequent = payees
        .where((p) => p.count > 1)
        .fold<AnalyticsRow?>(
            null, (best, p) => best == null || p.count > best.count ? p : best);
    if (frequent != null)
      insights.add("Most frequent: " +
          frequent.label +
          ", " +
          frequent.count.toString() +
          " times (" +
          money(frequent.amount) +
          ").");
  }
  if (received > 0) {
    double saved = received - spent;
    insights.add("Income " +
        money(received) +
        (saved >= 0
            ? ", so you kept " +
                money(saved) +
                " (" +
                _percent(saved, received) +
                ")."
            : ", so you spent " + money(-saved) + " more than came in."));
  }

  return AnalyticsResult(
    kind: AiQueryKind.analysis,
    entries: byDate.take(query.limit ?? 10).toList(),
    total: spent,
    headline: money(spent),
    headlineLabel: "Spent · " + period,
    rows: rows,
    highlight: bySize.isEmpty ? null : bySize.first,
    insights: insights,
    from: filter.from,
    to: filter.to,
  );
}

/// The period just before [from]–[to], of the same length (for comparisons)
({DateTime from, DateTime to})? previousPeriod(DateTime? from, DateTime? to,
    {DateTime? today}) {
  if (from == null) return null;
  DateTime now = today ?? DateTime.now();
  DateTime end = to ?? now;
  // A whole calendar month compares with the whole month before
  if (from.day == 1 &&
      to != null &&
      to.year == from.year &&
      to.month == from.month) {
    DateTime start = DateTime(from.year, from.month - 1, 1);
    int length = _startOfDay(to).difference(_startOfDay(from)).inDays;
    DateTime previousEnd = DateTime(start.year, start.month, 1 + length);
    DateTime monthEnd = DateTime(from.year, from.month, 0);
    return (
      from: start,
      to: previousEnd.isAfter(monthEnd) ? monthEnd : previousEnd
    );
  }
  int days = _startOfDay(end).difference(_startOfDay(from)).inDays + 1;
  DateTime previousTo = _startOfDay(from).subtract(Duration(days: 1));
  return (from: previousTo.subtract(Duration(days: days - 1)), to: previousTo);
}
