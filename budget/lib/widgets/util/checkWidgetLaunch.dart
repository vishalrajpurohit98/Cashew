import 'dart:async';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/detectedPaymentsPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/periodSpending.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/quickAddSheet.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:budget/pages/aiAssistantPage.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';
import 'package:budget/pages/addWalletPage.dart';
import "package:budget/struct/throttler.dart";

class AndroidOnly extends StatelessWidget {
  const AndroidOnly({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (getPlatform(ignoreEmulation: true) != PlatformOS.isAndroid)
      return SizedBox.shrink();
    return child;
  }
}

class CheckWidgetLaunch extends StatefulWidget {
  const CheckWidgetLaunch({super.key});

  @override
  State<CheckWidgetLaunch> createState() => _CheckWidgetLaunchState();
}

Throttler widgetActionThrottler =
    Throttler(duration: Duration(milliseconds: 350));

class _CheckWidgetLaunchState extends State<CheckWidgetLaunch> {
  @override
  void initState() {
    super.initState();
    HomeWidget.setAppGroupId('WIDGET_GROUP_ID');
    Future.delayed(Duration(milliseconds: 50), () {
      _checkForWidgetLaunch();
    });
    HomeWidget.widgetClicked.listen(_launchedFromWidget);
  }

  void _checkForWidgetLaunch() {
    HomeWidget.initiallyLaunchedFromHomeWidget().then(_launchedFromWidget);
  }

  // For some reason, older Android versions open an entirely new app instance... weird!
  // has this been fixed with: android:launchMode="singleInstance" ?
  void _launchedFromWidget(Uri? uri) async {
    // Only perform one widget action per launch/continue of the app
    if (!widgetActionThrottler.canProceed()) return;

    String widgetPayload = (uri ?? "").toString();
    if (widgetPayload == "reviewPayments") {
      // "Payment detected" notification: Review, or a tap on it
      Future.delayed(Duration(milliseconds: 50), () {
        openDetectedPaymentsPage(context);
      });
    } else if (widgetPayload == "quickAddWidget") {
      // The "Spent today" widget's + button: the same as + in the app
      Future.delayed(Duration(milliseconds: 50), () {
        if (appStateSettings["quickAddFromPlus"] == false) {
          pushRoute(
            context,
            AddTransactionPage(
              routesToPopAfterDelete: RoutesToPopAfterDelete.None,
            ),
          );
        } else {
          openQuickAddSheet(context);
        }
      });
    } else if (widgetPayload == "addTransactionWidget") {
      // Add a delay so the keyboard can focus
      Future.delayed(Duration(milliseconds: 50), () {
        pushRoute(
          context,
          AddTransactionPage(
            routesToPopAfterDelete: RoutesToPopAfterDelete.None,
          ),
        );
      });
    } else if (widgetPayload == "transferTransactionWidget") {
      // This fixes an issue on older versions of Android where the route would popup twice
      // We can detect when this is going to happen if the Provider is not yet loaded, so just pop
      // the route when this is called so the first time routing does not persist (i.e. we end with one route)
      if (Provider.of<AllWallets>(context, listen: false)
              .indexedByPk[appStateSettings["selectedWalletPk"]] ==
          null) popAllRoutes(context);

      openBottomSheet(
        context,
        fullSnap: true,
        TransferBalancePopup(
          allowEditWallet: true,
          wallet: Provider.of<AllWallets>(context, listen: false)
              .indexedByPk[appStateSettings["selectedWalletPk"]],
          showAllEditDetails: true,
        ),
      );
    } else if (widgetPayload == "voiceAssistantWidget") {
      pushRoute(context, AiAssistantPage(startListening: true));
    } else if (widgetPayload == "netWorthLaunchWidget") {
      pushRoute(
        context,
        WalletDetailsPage(
          wallet: null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.shrink();
  }
}

class RenderHomePageWidgets extends StatefulWidget {
  const RenderHomePageWidgets({super.key});

  @override
  State<RenderHomePageWidgets> createState() => RenderHomePageWidgetsState();
}

Future updateWidgetColorsAndText(BuildContext context) async {
  if (getPlatform(ignoreEmulation: true) != PlatformOS.isAndroid) return;
  await Future.delayed(Duration(milliseconds: 500), () async {
    double widgetBackgroundOpacity =
        (double.tryParse((appStateSettings["widgetOpacity"] ?? 1).toString()) ??
                1)
            .clamp(0, 1);
    ThemeData widgetTheme = appStateSettings["widgetTheme"] == "light"
        ? getLightTheme()
        : appStateSettings["widgetTheme"] == "dark"
            ? getDarkTheme()
            : Theme.of(context);

    await HomeWidget.saveWidgetData<String>('netWorthTitle', "net-worth".tr());
    await HomeWidget.saveWidgetData<String>(
      'widgetColorBackground',
      colorToHex(widgetTheme.colorScheme.secondaryContainer),
    );
    await HomeWidget.saveWidgetData<String>(
      'widgetAlpha',
      widgetTheme.colorScheme.secondaryContainer
          .withOpacity(widgetBackgroundOpacity)
          .alpha
          .toString(),
    );
    await HomeWidget.saveWidgetData<String>(
      'widgetColorPrimary',
      colorToHex(widgetTheme.colorScheme.primary),
    );
    await HomeWidget.saveWidgetData<String>(
      'widgetColorText',
      colorToHex(widgetTheme.colorScheme.onSecondaryContainer),
    );
    await HomeWidget.updateWidget(
      name: 'NetWorthWidgetProvider',
    );
    await HomeWidget.updateWidget(
      name: 'NetWorthPlusWidgetProvider',
    );
    await HomeWidget.updateWidget(
      name: 'PlusWidgetProvider',
    );
    await HomeWidget.updateWidget(
      name: 'TransferWidgetProvider',
    );
    await HomeWidget.updateWidget(
      name: 'VoiceWidgetProvider',
    );
    await HomeWidget.updateWidget(
      name: 'TodaySpendingWidgetProvider',
    );
  });

  return;
}

class RenderHomePageWidgetsState extends State<RenderHomePageWidgets> {
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration.zero, () async {
      updateWidgetColorsAndText(context);
    });
  }

  void refreshState() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        TodaySpendingWidgetData(),
        netWorthWidgetData(context),
      ],
    );
  }

  Widget netWorthWidgetData(BuildContext context) {
    return StreamBuilder<List<TransactionWallet>>(
      stream: database.getAllPinnedWallets(HomePageWidgetDisplay.NetWorth).$1,
      builder: (context, snapshot) {
        List<String>? walletPks =
            (snapshot.data ?? []).map((item) => item.walletPk).toList();
        if (walletPks.length <= 0 ||
            appStateSettings["netWorthAllWallets"] == true) walletPks = null;
        return Container(
          child: StreamBuilder<TotalWithCount?>(
            stream: database.watchTotalWithCountOfWallet(
              isIncome: null,
              allWallets: Provider.of<AllWallets>(context),
              followCustomPeriodCycle: true,
              cycleSettingsExtension: "NetWorth",
              searchFilters: SearchFilters(walletPks: walletPks ?? []),
            ),
            builder: (context, snapshot) {
              Future.delayed(Duration.zero, () async {
                int totalCount = snapshot.data?.count ?? 0;
                String netWorthTransactionsNumber = totalCount.toString() +
                    " " +
                    (totalCount == 1
                        ? "transaction".tr().toLowerCase()
                        : "transactions".tr().toLowerCase());
                double totalSpent = snapshot.data?.total ?? 0;
                String netWorthAmount = convertToMoney(
                  Provider.of<AllWallets>(context, listen: false),
                  totalSpent,
                );
                await HomeWidget.saveWidgetData<String>(
                  'netWorthAmount',
                  netWorthAmount,
                );
                await HomeWidget.saveWidgetData<String>(
                  'netWorthTransactionsNumber',
                  netWorthTransactionsNumber,
                );
                await HomeWidget.updateWidget(
                  name: 'NetWorthWidgetProvider',
                );
                await HomeWidget.updateWidget(
                  name: 'NetWorthPlusWidgetProvider',
                );
              });

              return const SizedBox.shrink();
            },
          ),
        );
      },
    );
  }
}

/// Keeps the "Spent today" home screen widget up to date: today's spending
/// and this month's, counted the same way as the Home summary card
/// (expenses in the main currency, not loans or transfers).
class TodaySpendingWidgetData extends StatefulWidget {
  const TodaySpendingWidgetData({super.key});

  @override
  State<TodaySpendingWidgetData> createState() =>
      _TodaySpendingWidgetDataState();
}

class _TodaySpendingWidgetDataState extends State<TodaySpendingWidgetData> {
  Stream<List<Transaction>>? stream;
  String? streamMonth;
  String lastSaved = "";

  String dayKey(DateTime d) =>
      d.year.toString() +
      "-" +
      d.month.toString().padLeft(2, "0") +
      "-" +
      d.day.toString().padLeft(2, "0");

  Future<void> save(
      AllWallets allWallets, List<Transaction> transactions) async {
    DateTime now = DateTime.now();
    List<SpendItem> items = [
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
    PeriodSpending today = summarisePeriod(items, SpendPeriod.today, now);
    PeriodSpending month = summarisePeriod(items, SpendPeriod.month, now);
    String monthText = convertToMoney(allWallets, month.total) + " this month";
    String subtitle = (today.count == 0
            ? "Nothing yet today"
            : today.count.toString() +
                (today.count == 1 ? " expense" : " expenses")) +
        " · " +
        monthText;
    Map<String, String> data = {
      "todaySpendingDay": dayKey(now),
      "todaySpendingMonth": dayKey(now).substring(0, 7),
      "todaySpendingAmount": convertToMoney(allWallets, today.total),
      "todaySpendingZero": convertToMoney(allWallets, 0),
      "todaySpendingSubtitle": subtitle,
      "todaySpendingMonthText": monthText,
      "todaySpendingLabel": "Spent today",
    };
    String key = data.values.join("|");
    if (key == lastSaved) return;
    lastSaved = key;
    for (MapEntry<String, String> entry in data.entries)
      await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
    await HomeWidget.updateWidget(name: 'TodaySpendingWidgetProvider');
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    DateTime now = DateTime.now();
    String month = dayKey(now).substring(0, 7);
    if (stream == null || streamMonth != month) {
      streamMonth = month;
      stream = (database.select(database.transactions)
            ..where((t) =>
                t.paid.equals(true) &
                t.income.equals(false) &
                t.categoryFk.equals("0").not() &
                t.dateCreated
                    .isBiggerOrEqualValue(DateTime(now.year, now.month, 1))))
          .watch();
    }
    return StreamBuilder<List<Transaction>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasData)
          Future.delayed(Duration.zero, () => save(allWallets, snapshot.data!));
        return const SizedBox.shrink();
      },
    );
  }
}
