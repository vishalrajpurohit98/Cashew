import 'package:budget/struct/hinglish.dart';
import 'dart:convert';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/aiAssistantPage.dart';
import 'package:budget/pages/billSplitter.dart';
import 'package:budget/pages/monthlySummaryPage.dart';
import 'package:budget/pages/mutualFundsPage.dart';
import 'package:budget/pages/taxHelperPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/monthlySummary.dart';
import 'package:budget/struct/mutualFunds.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/taxHelper.dart';
import 'package:budget/widgets/switchablePages.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/keepAliveClientMixin.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Home cards you can switch on in Edit Home: Ask AI, Investments, Tax saver
// and Bill splitter.

/// A Home card: rounded, tappable, with an icon and a title row
class _HomeToolCard extends StatelessWidget {
  const _HomeToolCard({
    required this.icon,
    required this.title,
    required this.child,
    required this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final Widget child;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 13, start: 13, end: 13),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        child: Tappable(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: 18,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 12, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.secondaryContainer,
                      ),
                      child: Icon(icon,
                          size: 19, color: scheme.onSecondaryContainer),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: TextFont(
                        text: title,
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    trailing ??
                        Icon(Icons.chevron_right_rounded,
                            color: softTextColor(context)),
                  ],
                ),
                SizedBox(height: 8),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Ask AI or add by voice…" bar
class HomePageAskAi extends StatelessWidget {
  const HomePageAskAi({super.key});

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 13, start: 13, end: 13),
      child: Tappable(
        color: scheme.secondaryContainer,
        borderRadius: 100,
        onTap: () => pushRoute(context, AiAssistantPage()),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 4, 4),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 20, color: scheme.onSecondaryContainer),
              SizedBox(width: 10),
              Expanded(
                child: TextFont(
                  text: hing("Ask AI, or add by typing or speaking"),
                  fontSize: 14.5,
                  maxLines: 1,
                  textColor: scheme.onSecondaryContainer,
                ),
              ),
              IconButton(
                tooltip: "Speak",
                onPressed: () =>
                    pushRoute(context, AiAssistantPage(startListening: true)),
                icon:
                    Icon(Icons.mic_rounded, color: scheme.onSecondaryContainer),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool _pricesRefreshedThisSession = false;

class HomePageInvestments extends StatefulWidget {
  const HomePageInvestments({super.key});

  @override
  State<HomePageInvestments> createState() => _HomePageInvestmentsState();
}

class _HomePageInvestmentsState extends State<HomePageInvestments> {
  List<FundHolding> holdings = loadHoldings();
  Map<int, FundPrice> prices = cachedPrices();

  @override
  void initState() {
    super.initState();
    // Today's prices, once per app start
    if (!_pricesRefreshedThisSession && holdings.isNotEmpty) {
      _pricesRefreshedThisSession = true;
      refreshPrices(holdings).then((latest) {
        if (mounted) setState(() => prices = latest);
      });
    }
  }

  Future<void> open() async {
    await pushRoute(context, MutualFundsPage());
    if (mounted)
      setState(() {
        holdings = loadHoldings();
        prices = cachedPrices();
      });
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    var totals = portfolioTotals(holdings, prices);
    Color gainColor = totals.gain >= 0
        ? getColor(context, "incomeAmount")
        : getColor(context, "expenseAmount");
    return KeepAliveClientMixin(
      child: _HomeToolCard(
        icon: Icons.trending_up_rounded,
        title: hing("Investments"),
        onTap: open,
        child: holdings.isEmpty
            ? TextFont(
                text: hing(
                    "Track your mutual funds and stocks at today's prices"),
                fontSize: 13.5,
                maxLines: 2,
                textColor: softTextColor(context),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextFont(
                      text: convertToMoney(allWallets, totals.value),
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextFont(
                    text: (totals.gain >= 0 ? "+" : "−") +
                        convertToMoney(allWallets, totals.gain.abs()) +
                        " (" +
                        (totals.gain >= 0 ? "+" : "−") +
                        totals.gainPercent.abs().toStringAsFixed(1) +
                        "%)",
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    textColor: gainColor,
                  ),
                ],
              ),
      ),
    );
  }
}

class HomePageTaxSaver extends StatelessWidget {
  const HomePageTaxSaver({super.key});

  Map<String, dynamic> get config {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(appStateSettings["taxSections"] ?? "{}"));
    } catch (_) {
      return {};
    }
  }

  static const Map<String, String> _short = {
    "80C": "Sec 123 (80C)",
    "80D": "Sec 126 (80D)",
    "NPS": "NPS (80CCD)",
  };

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    var year = taxYear(DateTime.now());
    Map<String, dynamic> settings = config;
    Stream<List<Transaction>> stream = (database.select(database.transactions)
          ..where((t) =>
              t.paid.equals(true) &
              t.income.equals(false) &
              t.dateCreated.isBiggerOrEqualValue(year.start) &
              t.dateCreated.isSmallerThanValue(
                  DateTime(year.end.year, year.end.month, year.end.day + 1))))
        .watch();
    return KeepAliveClientMixin(
      child: _HomeToolCard(
        icon: Icons.receipt_long_rounded,
        title: "Tax saver · " + year.label,
        onTap: () => pushRoute(context, TaxHelperPage()),
        child: StreamBuilder<List<Transaction>>(
          stream: stream,
          builder: (context, snapshot) {
            return Column(
              children: [
                for (TaxSection section in taxSections)
                  Builder(builder: (context) {
                    List<String> chosen = List<String>.from(
                        settings["categories-" + section.key] ?? []);
                    double total = 0;
                    for (Transaction t in snapshot.data ?? []) {
                      if (countsForTaxSection(section,
                          categoryPk: t.categoryFk,
                          subCategoryPk: t.subCategoryFk,
                          title: t.name,
                          note: t.note,
                          chosenCategoryPks: chosen))
                        total += t.amount.abs() *
                            amountRatioToPrimaryCurrencyGivenPk(
                                allWallets, t.walletFk);
                    }
                    double limit = taxSectionLimit(section.key,
                        selfSenior: settings["selfSenior"] == true,
                        includeParents: settings["includeParents"] == true,
                        parentsSenior: settings["parentsSenior"] == true);
                    double fraction =
                        limit <= 0 ? 0 : (total / limit).clamp(0, 1);
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 7),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextFont(
                                  text: _short[section.key] ?? section.key,
                                  fontSize: 13,
                                ),
                              ),
                              TextFont(
                                text: convertToMoney(allWallets, total,
                                        decimals: 0) +
                                    " of " +
                                    convertToMoney(allWallets, limit,
                                        decimals: 0),
                                fontSize: 13,
                                textColor: softTextColor(context),
                              ),
                            ],
                          ),
                          SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: LinearProgressIndicator(
                              value: fraction,
                              minHeight: 7,
                              backgroundColor:
                                  getColor(context, "lightDarkAccentHeavy"),
                              color: fraction >= 1
                                  ? getColor(context, "incomeAmount")
                                  : Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
    );
  }
}

class HomePageBillSplitter extends StatelessWidget {
  const HomePageBillSplitter({super.key});

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    return KeepAliveClientMixin(
      child: _HomeToolCard(
        icon: Icons.call_split_rounded,
        title: hing("Bill splitter"),
        onTap: () => pushRoute(context, BillSplitter()),
        trailing: FilledButton.tonal(
          onPressed: () => pushRoute(context, BillSplitter()),
          child: Text("Split a bill"),
        ),
        child: StreamBuilder<TotalWithCount?>(
          stream: database.watchTotalWithCountOfCreditDebt(
            allWallets: allWallets,
            isCredit: true,
            followCustomPeriodCycle: false,
            cycleSettingsExtension: "CreditDebts",
            selectedTab: null,
          ),
          builder: (context, snapshot) {
            double owed = (snapshot.data?.total ?? 0).abs();
            int count = snapshot.data?.count ?? 0;
            return Tappable(
              color: Colors.transparent,
              borderRadius: 10,
              onTap: () =>
                  pushRoute(context, GoalsAndLoansPage(initialIndex: 1)),
              child: TextFont(
                text: count == 0
                    ? "Nobody owes you anything right now"
                    : convertToMoney(allWallets, owed) +
                        " owed to you · " +
                        count.toString() +
                        " open  ›",
                fontSize: 13.5,
                maxLines: 2,
                textColor: count == 0
                    ? softTextColor(context)
                    : getColor(context, "unPaidUpcoming"),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The first week of a month: how the month before went, until dismissed
class HomePageMonthlySummary extends StatefulWidget {
  const HomePageMonthlySummary({super.key});

  @override
  State<HomePageMonthlySummary> createState() => _HomePageMonthlySummaryState();
}

class _HomePageMonthlySummaryState extends State<HomePageMonthlySummary> {
  DateTime? month = monthToOfferSummary(DateTime.now());
  MonthStats? stats;

  @override
  void initState() {
    super.initState();
    if (month != null)
      loadMonthStats(month!).then((value) {
        if (mounted) setState(() => stats = value);
      });
  }

  @override
  Widget build(BuildContext context) {
    if (month == null ||
        stats == null ||
        (stats!.count == 0 && stats!.income == 0)) return SizedBox.shrink();
    double? change = stats!.changePercent;
    return _HomeToolCard(
      icon: Icons.event_note_rounded,
      title: monthName(month!) + " in review",
      onTap: () => pushRoute(context, MonthlySummaryPage(month: month)),
      trailing: IconButton(
        tooltip: "Hide until next month",
        icon:
            Icon(Icons.close_rounded, size: 20, color: softTextColor(context)),
        onPressed: () async {
          await updateSettings("monthlySummaryDismissed", monthKey(month!),
              updateGlobalState: false);
          setState(() => month = null);
        },
      ),
      child: TextFont(
        text: formatSummaryMoney(stats!.spent) +
            " spent" +
            (change == null
                ? ""
                : " · " +
                    change.abs().round().toString() +
                    "% " +
                    (change >= 0 ? "more" : "less") +
                    " than " +
                    monthName(previousMonth(month!))) +
            "  ›",
        fontSize: 14,
        maxLines: 2,
        textColor: softTextColor(context),
      ),
    );
  }
}
