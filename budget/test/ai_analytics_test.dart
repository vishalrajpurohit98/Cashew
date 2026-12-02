import 'dart:convert';

import 'package:budget/struct/aiAssistant/aiAnalytics.dart';
import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime today = DateTime(2026, 12, 15);
  String money(double amount) => "₹" + amount.toStringAsFixed(0);

  // Dining (main) with Pizza and Restaurants as subcategories, Groceries,
  // Transit, Salary (income)
  AnalyticsEntry e(String id, String title, double amount, DateTime date,
          String cat, String catName,
          {String? sub, String? subName, String wallet = "bank"}) =>
      AnalyticsEntry(
        id: id,
        title: title,
        amount: amount,
        date: date,
        categoryPk: cat,
        categoryName: catName,
        subCategoryPk: sub,
        subCategoryName: subName,
        walletPk: wallet,
      );

  List<AnalyticsEntry> data = [
    e("1", "Zomato", -300, DateTime(2026, 12, 2, 13), "dining", "Dining",
        sub: "pizza", subName: "Pizza"),
    e("2", "Zomato", -500, DateTime(2026, 12, 10, 20), "dining", "Dining",
        sub: "rest", subName: "Restaurants"),
    e("3", "BigBasket", -1200, DateTime(2026, 12, 5), "groceries", "Groceries"),
    e("4", "Uber", -150, DateTime(2026, 12, 6), "transit", "Transit",
        wallet: "card"),
    e("5", "Salary", 50000, DateTime(2026, 12, 1), "income", "Income"),
    e("6", "Laptop", -60000, DateTime(2026, 11, 20), "shopping", "Shopping"),
    e("7", "Swiggy", -400, DateTime(2026, 11, 25), "dining", "Dining"),
  ];
  List<AnalyticsEntry> previous = [
    e("p1", "Dinner", -1000, DateTime(2026, 11, 3), "dining", "Dining"),
    e("p2", "Rent", -1000, DateTime(2026, 11, 4), "bills", "Bills"),
  ];

  AnalyticsResult run(AiQuery query, AnalyticsFilter filter,
          {List<AnalyticsEntry> prev = const []}) =>
      runAnalytics(
        query: query,
        filter: filter,
        allEntries: data,
        previousPeriodEntries: prev,
        money: money,
        today: today,
      );

  group('filtering', () {
    test('a main category includes all its subcategories', () {
      AnalyticsResult r = run(
        AiQuery(kind: AiQueryKind.total, categories: ["Dining"]),
        AnalyticsFilter(mainCategoryPks: {"dining"}),
      );
      expect(r.total, 1200); // 300 + 500 + 400
      expect(r.entries.length, 3);
      // With one main category the breakdown goes by subcategory
      expect(r.rows.map((row) => row.label).toSet(),
          {"Pizza", "Restaurants", "Dining"});
    });

    test('food across several categories', () {
      AnalyticsResult r = run(
        AiQuery(kind: AiQueryKind.total, categories: ["Dining", "Groceries"]),
        AnalyticsFilter(
          mainCategoryPks: {"dining", "groceries"},
          from: DateTime(2026, 12, 1),
          to: today,
        ),
      );
      expect(r.total, 2000); // 300 + 500 + 1200
      expect(r.headline, "₹2000");
      expect(r.headlineLabel, contains("this month"));
      expect(r.rows.first.label, "Groceries");
      expect(r.insights.first, contains("Groceries"));
    });

    test('a single subcategory', () {
      AnalyticsResult r = run(
        AiQuery(kind: AiQueryKind.total),
        AnalyticsFilter(subCategoryPks: {"pizza"}),
      );
      expect(r.total, 300);
    });

    test('search, account and dates', () {
      expect(
          run(AiQuery(kind: AiQueryKind.total), AnalyticsFilter(search: "zoma"))
              .total,
          800);
      expect(
          run(AiQuery(kind: AiQueryKind.total),
                  AnalyticsFilter(walletPk: "card"))
              .total,
          150);
      // "to" covers the whole day, late evening included
      expect(
          run(
                  AiQuery(kind: AiQueryKind.total),
                  AnalyticsFilter(
                      from: DateTime(2026, 12, 10), to: DateTime(2026, 12, 10)))
              .total,
          500);
    });

    test('income is left out of spending unless asked for', () {
      expect(run(AiQuery(kind: AiQueryKind.total), AnalyticsFilter()).total,
          62550);
      AnalyticsResult income = run(
        AiQuery(kind: AiQueryKind.total),
        AnalyticsFilter(includeExpenses: false, includeIncome: true),
      );
      expect(income.total, 50000);
      expect(income.headlineLabel, startsWith("Received"));
    });
  });

  group('kinds of question', () {
    test('biggest single spend', () {
      AnalyticsResult r =
          run(AiQuery(kind: AiQueryKind.max), AnalyticsFilter());
      expect(r.highlight!.title, "Laptop");
      expect(r.headline, "₹60000");
      expect(r.entries.first.id, "6");
      expect(r.insights.first, contains("Laptop on 20 Nov"));
    });

    test('smallest spend this month', () {
      AnalyticsResult r = run(
        AiQuery(kind: AiQueryKind.min),
        AnalyticsFilter(from: DateTime(2026, 12, 1), to: today),
      );
      expect(r.highlight!.title, "Uber");
    });

    test('count and average', () {
      AnalyticsResult count = run(
          AiQuery(kind: AiQueryKind.count), AnalyticsFilter(search: "zomato"));
      expect(count.headline, "2");
      AnalyticsResult average = run(AiQuery(kind: AiQueryKind.average),
          AnalyticsFilter(search: "zomato"));
      expect(average.headline, "₹400");
    });

    test('breakdown by month and by payee', () {
      AnalyticsResult byMonth = run(
        AiQuery(kind: AiQueryKind.breakdown, groupBy: AiQueryGroup.month),
        AnalyticsFilter(),
      );
      expect(
          byMonth.rows.map((r) => r.label).toList(), ["Dec 2026", "Nov 2026"]);
      expect(byMonth.rows.first.amount, 2150);
      AnalyticsResult byTitle = run(
        AiQuery(kind: AiQueryKind.breakdown, groupBy: AiQueryGroup.title),
        AnalyticsFilter(mainCategoryPks: {"dining"}),
      );
      expect(byTitle.rows.first.label, "Zomato");
      expect(byTitle.rows.first.count, 2);
    });

    test('monthly analysis', () {
      AnalyticsResult r = run(
        AiQuery(kind: AiQueryKind.analysis),
        AnalyticsFilter(from: DateTime(2026, 12, 1), to: today),
        prev: previous,
      );
      expect(r.total, 2150);
      expect(r.headlineLabel, "Spent · this month");
      expect(r.rows.first.label, "Groceries");
      String all = r.insights.join(" | ");
      expect(all, contains("4 payments"));
      expect(all, contains("Up 8% from the period before (₹2000)"));
      expect(all, contains("Top category: Groceries"));
      expect(all, contains("Biggest spend: BigBasket"));
      expect(all, contains("Most frequent: Zomato, 2 times"));
      expect(all, contains("Income ₹50000, so you kept ₹47850"));
    });

    test('no matching payments', () {
      AnalyticsResult r = run(
          AiQuery(kind: AiQueryKind.total), AnalyticsFilter(search: "nothing"));
      expect(r.isEmpty, isTrue);
      expect(r.headline, "₹0");
      expect(r.insights, isEmpty);
    });
  });

  group('periods', () {
    test('describing periods', () {
      expect(describePeriod(null, null, today: today), "all time");
      expect(describePeriod(DateTime(2026, 12, 1), today, today: today),
          "this month");
      expect(
          describePeriod(DateTime(2026, 11, 1), DateTime(2026, 11, 30),
              today: today),
          "Nov");
      expect(
          describePeriod(DateTime(2025, 3, 1), DateTime(2025, 3, 31),
              today: today),
          "Mar 2025");
      expect(
          describePeriod(DateTime(2026, 12, 3), DateTime(2026, 12, 9),
              today: today),
          "3 Dec – 9 Dec");
    });

    test('the period before, for comparisons', () {
      var p = previousPeriod(DateTime(2026, 12, 1), DateTime(2026, 12, 15))!;
      expect(p.from, DateTime(2026, 11, 1));
      expect(p.to, DateTime(2026, 11, 15));
      var p2 = previousPeriod(DateTime(2026, 3, 1), DateTime(2026, 3, 31))!;
      expect(p2.from, DateTime(2026, 2, 1));
      expect(p2.to, DateTime(2026, 2, 28));
      var p3 = previousPeriod(DateTime(2026, 12, 8), DateTime(2026, 12, 14))!;
      expect(p3.from, DateTime(2026, 12, 1));
      expect(p3.to, DateTime(2026, 12, 7));
      expect(previousPeriod(null, null), isNull);
    });
  });

  group('reading questions from the model', () {
    test('a query is parsed', () {
      AiAssistantReply reply = parseAiReply(
        jsonEncode({
          "message": "Here is your food spending this month.",
          "transactions": [],
          "query": {
            "kind": "total",
            "type": "expense",
            "categories": ["Dining", "Groceries", "Pizza"],
            "search": null,
            "from": "2026-12-01",
            "to": "2026-12-15",
            "groupBy": null,
            "limit": null
          }
        }),
        today: today,
      );
      expect(reply.transactions, isEmpty);
      expect(reply.query!.kind, AiQueryKind.total);
      expect(reply.query!.categories, ["Dining", "Groceries", "Pizza"]);
      expect(reply.query!.from, DateTime(2026, 12, 1));
      expect(reply.query!.includeIncome, isFalse);
    });

    test('loose and swapped values are tidied', () {
      AiQuery q = parseAiReply(
        '{"message":"ok","query":{"kind":"biggest","type":"both","category":"Dining","from":"2026-12-10","to":"2026-12-01","groupBy":"months","limit":500}}',
        today: today,
      ).query!;
      expect(q.kind, AiQueryKind.max);
      expect(q.includeExpenses, isTrue);
      expect(q.includeIncome, isTrue);
      expect(q.categories, ["Dining"]);
      expect(q.from, DateTime(2026, 12, 1));
      expect(q.to, DateTime(2026, 12, 10));
      expect(q.groupBy, AiQueryGroup.month);
      expect(q.limit, 200);
      expect(
          parseAiReply('{"query":{"kind":"monthly summary"}}', today: today)
              .query!
              .kind,
          AiQueryKind.analysis);
    });

    test('category options when unsure', () {
      AiAssistantReply reply = parseAiReply(
        jsonEncode({
          "message": "Is Blinkit Dining or Groceries?",
          "transactions": [
            {
              "amount": 450,
              "type": "expense",
              "title": "Blinkit",
              "category": null,
              "categoryOptions": ["Groceries", "Dining", "Groceries", "null"]
            }
          ],
          "query": {"kind": "total"}
        }),
        today: today,
      );
      expect(reply.transactions.single.category, isNull);
      expect(
          reply.transactions.single.categoryOptions, ["Groceries", "Dining"]);
      // A payment and a query together: the payment wins
      expect(reply.query, isNull);
    });

    test('the prompt explains questions and options', () {
      String prompt = buildAiSystemPrompt(
        categories: [AiCategoryInfo("Dining", isIncome: false)],
        accounts: [AiAccountInfo("Bank", currency: "inr")],
        defaultAccount: "Bank",
        today: today,
      );
      expect(prompt, contains('"this month" = 2026-12-01 to 2026-12-15'));
      expect(prompt, contains('"last month" = 2026-11-01 to 2026-11-30'));
      expect(prompt, contains("categoryOptions"));
      expect(prompt, contains("include EVERY category and"));
    });
  });

  group('spending over time', () {
    test('daily totals cover the whole period, up to today', () {
      List<SpendingPoint> points = spendingSeries(data,
          from: DateTime(2026, 12, 1),
          to: DateTime(2026, 12, 31),
          today: today);
      expect(points.length, 15); // 1-15 Dec, not the future days
      expect(points.first.label, "1 Dec");
      expect(points[1].amount, 300); // 2 Dec Zomato
      expect(points[4].amount, 1200); // 5 Dec
      expect(points.fold(0.0, (s, p) => s + p.amount), 2150);
      expect(points.first.amount, 0); // salary is income, not charted
    });
    test('long periods are grouped by month', () {
      List<SpendingPoint> points = spendingSeries(data,
          from: DateTime(2026, 1, 1), to: DateTime(2026, 12, 15), today: today);
      expect(points.length, 12);
      expect(points.every((p) => p.byMonth), isTrue);
      expect(points[10].amount, 60400); // November
    });
    test('analysis answers carry every spending payment', () {
      AnalyticsResult result = run(
          AiQuery(
              kind: AiQueryKind.analysis,
              from: DateTime(2026, 12, 1),
              to: today),
          AnalyticsFilter(
              from: DateTime(2026, 12, 1), to: today, includeIncome: true));
      expect(result.matched.length, 4);
      expect(result.spendingOverTime(today: today).length, 15);
    });
  });
}
