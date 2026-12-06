import 'package:budget/struct/hinglish.dart';
import 'dart:async';
import 'dart:math';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/creditCards.dart';
import 'package:budget/struct/periodSpending.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/pages/detectedPaymentsPage.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/upcomingTransactionsFunctions.dart';
import 'package:budget/widgets/creditCardWidgets.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionLabel.dart';
import 'package:budget/widgets/util/keepAliveClientMixin.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Home: "Spent this month" against an optional monthly limit, then anything
// due in the next 3 days (credit card bills, subscriptions, upcoming payments)
// with a button to pay it.

const int dueSoonDays = 3;

IconData _icon(IconData outlined, IconData rounded) =>
    appStateSettings["outlinedIcons"] ? outlined : rounded;

String _capital(String text) =>
    text == "" ? text : text[0].toUpperCase() + text.substring(1);

String _day(DateTime date) => getWordedDateShort(date,
    showTodayTomorrow: false, includeYear: date.year != DateTime.now().year);

String dueInWords(DateTime due, {DateTime? today}) {
  DateTime now = today ?? DateTime.now();
  int days = DateTime(due.year, due.month, due.day)
          .difference(DateTime(now.year, now.month, now.day))
          .inHours ~/
      24;
  if (days < 0) return days == -1 ? "overdue since yesterday" : "overdue";
  if (days == 0) return "due today";
  if (days == 1) return "due tomorrow";
  return "due in " + days.toString() + " days";
}

class HomePageSummary extends StatefulWidget {
  const HomePageSummary({super.key});

  @override
  State<HomePageSummary> createState() => _HomePageSummaryState();
}

class _HomePageSummaryState extends State<HomePageSummary> {
  Stream<List<Transaction>>? spendStream;
  Stream<List<TransactionCategory>>? categoryStream;
  Stream<List<Transaction>>? dueStream;
  // Swipe between Today / This week / This month / This year
  SpendPeriod period = SpendPeriod.month;
  final PageController pager =
      PageController(initialPage: SpendPeriod.month.index);

  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  int firstDayOfWeek(BuildContext context) =>
      appStateSettings["firstDayOfWeek"] == -1
          ? MaterialLocalizations.of(context).firstDayOfWeekIndex
          : (int.tryParse(appStateSettings["firstDayOfWeek"].toString()) ??
              MaterialLocalizations.of(context).firstDayOfWeekIndex);

  DateTimeRange rangeOf(BuildContext context, SpendPeriod period) {
    var range = periodRange(period, DateTime.now(), firstDayOfWeek(context));
    return DateTimeRange(
      start: range.start,
      end: DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59),
    );
  }

  /// Spending (expenses, not loans or transfers) in the main currency
  List<SpendItem> spendItems(
      AllWallets allWallets, List<Transaction> transactions) {
    return [
      for (Transaction t in transactions)
        if (t.objectiveLoanFk == null &&
            t.type != TransactionSpecialType.credit &&
            t.type != TransactionSpecialType.debt)
          SpendItem(
            date: t.dateCreated,
            amount: t.amount.abs() *
                amountRatioToPrimaryCurrencyGivenPk(allWallets, t.walletFk),
            categoryPk: t.categoryFk,
          )
    ];
  }

  AllWallets? streamWallets;
  int? streamMonth;

  DateTimeRange thisMonth() {
    DateTime now = DateTime.now();
    return DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month + 1, 0, 23, 59, 59),
    );
  }

  void makeStreams(AllWallets allWallets) {
    int month = DateTime.now().month;
    if (identical(streamWallets, allWallets) && streamMonth == month) return;
    streamWallets = allWallets;
    streamMonth = month;
    DateTime now = DateTime.now();
    // From the earliest of this year and this week (a week can start in
    // the previous year)
    DateTime from = DateTime(now.year, 1, 1);
    DateTime weekStart = DateTime(now.year, now.month, now.day - 7);
    if (weekStart.isBefore(from)) from = weekStart;
    spendStream = (database.select(database.transactions)
          ..where((t) =>
              t.paid.equals(true) &
              t.income.equals(false) &
              t.categoryFk.equals("0").not() &
              t.dateCreated.isBiggerOrEqualValue(from)))
        .watch();
    categoryStream = database.watchAllCategories();
    dueStream = database.watchAllOverdueUpcomingTransactions(null);
  }

  Future<void> setLimit(BuildContext context) async {
    double current = (appStateSettings["monthlySpendingLimit"] ?? 0) is num
        ? (appStateSettings["monthlySpendingLimit"] ?? 0).toDouble()
        : 0;
    double chosen = current;
    await openBottomSheet(
      context,
      fullSnap: true,
      PopupFramework(
        title: hing("Monthly spending limit"),
        subtitle: hing("Set 0 to remove the limit"),
        hasPadding: false,
        underTitleSpace: false,
        child: SelectAmount(
          padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
          amountPassed: current == 0 ? "0" : current.toString(),
          allowZero: true,
          setSelectedAmount: (amount, _) => chosen = amount,
          next: () {
            updateSettings(
              "monthlySpendingLimit",
              chosen <= 0 ? null : chosen.abs(),
              updateGlobalState: false,
            );
            Navigator.of(context).pop();
          },
          nextLabel: "Set limit",
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    makeStreams(allWallets);
    List<TransactionWallet> cards =
        allWallets.list.where((wallet) => isCreditCard(wallet)).toList();

    return KeepAliveClientMixin(
      child: Padding(
        padding:
            const EdgeInsetsDirectional.only(bottom: 13, start: 13, end: 13),
        child: Container(
          decoration: BoxDecoration(
            boxShadow: boxShadowCheck(boxShadowGeneral(context)),
          ),
          child: Tappable(
            color: getColor(context, "lightDarkAccentHeavyLight"),
            borderRadius: 18,
            onTap: () => pushRoute(
              context,
              TransactionsSearchPage(
                initialFilters: SearchFilters().copyWith(
                  dateTimeRange: rangeOf(context, period),
                  expenseIncome: [ExpenseIncome.expense],
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StreamBuilder<List<Transaction>>(
                    stream: spendStream,
                    builder: (context, snapshot) =>
                        StreamBuilder<List<TransactionCategory>>(
                      stream: categoryStream,
                      builder: (context, categorySnapshot) => _periods(
                        context,
                        allWallets,
                        spendItems(allWallets, snapshot.data ?? []),
                        {
                          for (TransactionCategory c
                              in categorySnapshot.data ?? [])
                            c.categoryPk: c
                        },
                      ),
                    ),
                  ),
                  ValueListenableBuilder<List<DetectedPayment>>(
                    valueListenable: pendingPayments,
                    builder: (context, found, _) => found.isEmpty
                        ? SizedBox.shrink()
                        : _DueRow(
                            icon: _icon(Icons.sms_outlined, Icons.sms_rounded),
                            title: found.length.toString() +
                                (found.length == 1
                                    ? " payment found"
                                    : " payments found"),
                            detail:
                                "From bank SMS and UPI apps · tap to review",
                            urgent: false,
                            onTap: () =>
                                pushRoute(context, DetectedPaymentsPage()),
                          ),
                  ),
                  for (TransactionWallet card in cards)
                    _CardDueLine(key: ValueKey(card.walletPk), card: card),
                  StreamBuilder<List<Transaction>>(
                    stream: dueStream,
                    builder: (context, snapshot) {
                      DateTime limit =
                          DateTime.now().add(Duration(days: dueSoonDays + 1));
                      limit = DateTime(limit.year, limit.month, limit.day);
                      List<Transaction> soon = (snapshot.data ?? [])
                          .where((t) => t.dateCreated.isBefore(limit))
                          .take(3)
                          .toList();
                      return Column(
                        children: [
                          for (Transaction transaction in soon)
                            _UpcomingDueLine(
                              key: ValueKey(transaction.transactionPk),
                              transaction: transaction,
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _periods(BuildContext context, AllWallets allWallets,
      List<SpendItem> items, Map<String, TransactionCategory> categories) {
    DateTime now = DateTime.now();
    int weekStart = firstDayOfWeek(context);
    Map<SpendPeriod, PeriodSpending> totals = {
      for (SpendPeriod p in SpendPeriod.values)
        p: summarisePeriod(items, p, now, firstDayOfWeek: weekStart)
    };
    PeriodSpending current = totals[period]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _periodChips(context),
        SizedBox(height: 10),
        SizedBox(
          // Fits the month page's two-line note under the amount
          height: 84,
          child: PageView(
            controller: pager,
            onPageChanged: (index) =>
                setState(() => period = SpendPeriod.values[index]),
            children: [
              for (SpendPeriod p in SpendPeriod.values)
                p == SpendPeriod.month
                    ? _spentRow(context, allWallets, totals[p]!.total)
                    : _periodRow(context, allWallets, p, totals[p]!),
            ],
          ),
        ),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 250),
          child: current.slices.isEmpty
              ? SizedBox(key: ValueKey("none-" + period.name), height: 4)
              : _categoryStrip(context, allWallets, current, categories,
                  key: ValueKey(period.name)),
        ),
      ],
    );
  }

  Widget _periodChips(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    const List<String> short = ["Today", "Week", "Month", "Year"];
    return Row(
      children: [
        for (SpendPeriod p in SpendPeriod.values)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Tappable(
              color:
                  p == period ? scheme.secondaryContainer : Colors.transparent,
              borderRadius: 100,
              onTap: () {
                setState(() => period = p);
                pager.animateToPage(p.index,
                    duration: Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic);
              },
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 11, vertical: 5),
                child: TextFont(
                  text: short[p.index],
                  fontSize: 13,
                  fontWeight: p == period ? FontWeight.bold : FontWeight.normal,
                  textColor: p == period
                      ? scheme.onSecondaryContainer
                      : softTextColor(context),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _periodRow(BuildContext context, AllWallets allWallets, SpendPeriod p,
      PeriodSpending spending) {
    String detail = spending.count == 0
        ? "No spending yet"
        : spending.count.toString() +
            (spending.count == 1 ? " payment" : " payments") +
            (p == SpendPeriod.today
                ? ""
                : " · about " +
                    convertToMoney(allWallets, spending.perDay) +
                    " a day");
    return Row(
      children: [
        Container(
          width: 58,
          height: 58,
          margin: const EdgeInsetsDirectional.only(end: 14, start: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(context).colorScheme.secondaryContainer,
          ),
          child: Icon(
            p == SpendPeriod.today
                ? _icon(Icons.today_outlined, Icons.today_rounded)
                : p == SpendPeriod.week
                    ? _icon(Icons.date_range_outlined, Icons.date_range_rounded)
                    : _icon(Icons.calendar_month_outlined,
                        Icons.calendar_month_rounded),
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
        ),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFont(
                text: "Spent " + periodLabel(p).toLowerCase(),
                fontSize: 13.5,
                textColor: softTextColor(context),
              ),
              TextFont(
                text: convertToMoney(allWallets, spending.total),
                fontSize: 26,
                fontWeight: FontWeight.bold,
                maxLines: 1,
                autoSizeText: true,
                minFontSize: 16,
              ),
              TextFont(
                text: detail,
                fontSize: 12.5,
                maxLines: 1,
                textColor: softTextColor(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// A thin bar split by category; tap a colour (or its name) to see those
  /// payments
  Widget _categoryStrip(BuildContext context, AllWallets allWallets,
      PeriodSpending spending, Map<String, TransactionCategory> categories,
      {Key? key}) {
    Color colourOf(CategorySlice slice) {
      TransactionCategory? category =
          slice.categoryPk == null ? null : categories[slice.categoryPk];
      if (category == null) return softTextColor(context).withOpacity(0.45);
      return HexColor(category.colour,
          defaultColor: Theme.of(context).colorScheme.primary);
    }

    String nameOf(CategorySlice slice) => slice.categoryPk == null
        ? "Others"
        : (categories[slice.categoryPk]?.name ?? "Other");

    void open(CategorySlice slice) {
      pushRoute(
        context,
        TransactionsSearchPage(
          initialFilters: SearchFilters().copyWith(
            dateTimeRange: rangeOf(context, period),
            expenseIncome: [ExpenseIncome.expense],
            categoryPks: slice.categoryPk == null ? [] : [slice.categoryPk!],
          ),
        ),
      );
    }

    return Padding(
      key: key,
      padding: const EdgeInsetsDirectional.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  for (int i = 0; i < spending.slices.length; i++)
                    Expanded(
                      flex: max(1, (spending.slices[i].share * 1000).round()),
                      child: GestureDetector(
                        onTap: () => open(spending.slices[i]),
                        child: Container(
                          margin: EdgeInsetsDirectional.only(
                              end: i == spending.slices.length - 1 ? 0 : 2),
                          color: colourOf(spending.slices[i]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (CategorySlice slice in spending.slices.take(4))
                Tappable(
                  color: Colors.transparent,
                  borderRadius: 100,
                  onTap: () => open(slice),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 4, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colourOf(slice),
                          ),
                        ),
                        SizedBox(width: 5),
                        TextFont(
                          text: nameOf(slice) +
                              " " +
                              (slice.share * 100).round().toString() +
                              "%",
                          fontSize: 12,
                          textColor: softTextColor(context),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _spentRow(BuildContext context, AllWallets allWallets, double spent) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    dynamic rawLimit = appStateSettings["monthlySpendingLimit"];
    double? limit =
        rawLimit is num && rawLimit > 0 ? rawLimit.toDouble() : null;
    DateTime now = DateTime.now();
    int daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    int daysLeft = daysInMonth - now.day + 1;
    double fraction = limit == null ? 0 : spent / limit;
    bool over = limit != null && spent > limit;
    Color ringColor = over
        ? getColor(context, "expenseAmount")
        : fraction >= 0.85
            ? getColor(context, "warningOrange")
            : scheme.primary;

    String subtitle;
    if (limit == null) {
      subtitle = "Tap the ring to set a monthly limit";
    } else if (over) {
      subtitle = convertToMoney(allWallets, spent - limit) +
          " over your " +
          convertToMoney(allWallets, limit) +
          " limit";
    } else {
      double left = limit - spent;
      subtitle = convertToMoney(allWallets, left) +
          " left of " +
          convertToMoney(allWallets, limit) +
          " · about " +
          convertToMoney(allWallets, left / max(daysLeft, 1)) +
          " a day";
    }

    return Row(
      children: [
        Tooltip(
          message: hing("Set monthly limit"),
          child: Tappable(
            color: Colors.transparent,
            borderRadius: 100,
            onTap: () => setLimit(context),
            child: SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 58,
                    height: 58,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: min(fraction, 1)),
                      duration: Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => CircularProgressIndicator(
                        value: limit == null ? 0 : value,
                        strokeWidth: 6,
                        strokeCap: StrokeCap.round,
                        backgroundColor: getColor(context, "lightDarkAccent"),
                        color: ringColor,
                      ),
                    ),
                  ),
                  limit == null
                      ? Icon(
                          _icon(Icons.flag_outlined, Icons.flag_rounded),
                          size: 22,
                          color: scheme.primary,
                        )
                      : TextFont(
                          text: (fraction * 100).round().toString() + "%",
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          textColor: ringColor,
                        ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFont(
                text: hing("Spent this month"),
                fontSize: 13.5,
                textColor: softTextColor(context),
              ),
              TextFont(
                text: convertToMoney(allWallets, spent),
                fontSize: 26,
                fontWeight: FontWeight.bold,
                maxLines: 1,
                autoSizeText: true,
                minFontSize: 16,
              ),
              TextFont(
                text: subtitle,
                fontSize: 12.5,
                maxLines: 2,
                textColor: over
                    ? getColor(context, "expenseAmount")
                    : softTextColor(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One row under the summary: what is due, when, and a Pay button
class _DueRow extends StatelessWidget {
  const _DueRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.urgent,
    this.onPay,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String detail;
  final bool urgent;
  final VoidCallback? onPay;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Color accent =
        urgent ? getColor(context, "unPaidOverdue") : softTextColor(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 10),
      child: Tappable(
        color: urgent
            ? getColor(context, "unPaidOverdue").withOpacity(0.1)
            : getColor(context, "lightDarkAccent"),
        borderRadius: 14,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
          child: Row(
            children: [
              Icon(icon, size: 20, color: accent),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFont(
                      text: title,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      maxLines: 1,
                    ),
                    TextFont(
                      text: detail,
                      fontSize: 12.5,
                      maxLines: 1,
                      textColor: accent,
                    ),
                  ],
                ),
              ),
              if (onPay != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Tappable(
                    color: urgent
                        ? getColor(context, "unPaidOverdue")
                        : Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: 100,
                    onTap: onPay,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 16, vertical: 9),
                      child: TextFont(
                        text: hing("Pay"),
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        textColor: urgent
                            ? Colors.white
                            : Theme.of(context)
                                .colorScheme
                                .onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardDueLine extends StatefulWidget {
  const _CardDueLine({required this.card, super.key});
  final TransactionWallet card;

  @override
  State<_CardDueLine> createState() => _CardDueLineState();
}

class _CardDueLineState extends State<_CardDueLine> {
  late Stream<CreditCardStatus> stream = watchCreditCardStatus(widget.card);

  @override
  void didUpdateWidget(covariant _CardDueLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card != widget.card)
      stream = watchCreditCardStatus(widget.card);
  }

  @override
  Widget build(BuildContext context) {
    TransactionWallet card = widget.card;
    return StreamBuilder<CreditCardStatus>(
      stream: stream,
      builder: (context, snapshot) {
        CreditCardStatus? status = snapshot.data;
        if (status == null) return SizedBox.shrink();
        String money(double amount) => convertToMoney(
              Provider.of<AllWallets>(context),
              amount,
              currencyKey: card.currency,
              decimals: card.decimals,
            );
        IconData icon =
            _icon(Icons.credit_card_outlined, Icons.credit_card_rounded);
        void open() => pushRoute(context, WalletDetailsPage(wallet: card));
        if (status.billedDue > 0) {
          bool urgent = status.isOverdue || status.daysUntilDue <= dueSoonDays;
          return _DueRow(
            icon: icon,
            title: card.name + " bill · " + money(status.billedDue),
            detail: status.isOverdue
                ? "Overdue since " + _day(status.lastBillDueDate)
                : _capital(dueInWords(status.lastBillDueDate)) +
                    " · " +
                    _day(status.lastBillDueDate),
            urgent: urgent,
            onTap: open,
            onPay: () => openPayCardBillPopup(context, card),
          );
        }
        return _DueRow(
          icon: icon,
          title: card.name + " · " + money(status.unbilled) + " unbilled",
          detail: "Next bill " +
              _day(status.nextBillDate) +
              ", due " +
              _day(status.nextBillDueDate),
          urgent: false,
          onTap: open,
        );
      },
    );
  }
}

class _UpcomingDueLine extends StatelessWidget {
  const _UpcomingDueLine({required this.transaction, super.key});
  final Transaction transaction;

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    double amount = transaction.amount.abs() *
        (amountRatioToPrimaryCurrencyGivenPk(allWallets, transaction.walletFk));
    bool overdue = transaction.dateCreated.isBefore(DateTime.now());
    return FutureBuilder<String>(
      future: getTransactionLabel(transaction),
      builder: (context, snapshot) => _DueRow(
        icon: transaction.type == TransactionSpecialType.subscription
            ? _icon(Icons.event_repeat_outlined, Icons.event_repeat_rounded)
            : _icon(Icons.event_outlined, Icons.event_rounded),
        title: (snapshot.data ?? transaction.name) +
            " · " +
            convertToMoney(allWallets, amount),
        detail: (overdue
                ? "Overdue"
                : _capital(dueInWords(transaction.dateCreated))) +
            " · " +
            _day(transaction.dateCreated),
        urgent: true,
        onPay: () => openPayPopup(context, transaction),
      ),
    );
  }
}
