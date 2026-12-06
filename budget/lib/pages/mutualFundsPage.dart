import 'package:budget/struct/hinglish.dart';
import 'dart:async';

import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/mutualFunds.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Settings > Investments: your mutual funds and stocks, what they're worth
// today and your gain. Fund prices (NAV) from AMFI via mfapi.in, share
// prices from Yahoo Finance.

IconData _icon(IconData outlined, IconData rounded) =>
    appStateSettings["outlinedIcons"] ? outlined : rounded;

String _number(double value, {int decimals = 2}) {
  String text = value.toStringAsFixed(decimals);
  return text.contains(".") ? text.replaceFirst(RegExp(r"\.?0+$"), "") : text;
}

class MutualFundsPage extends StatefulWidget {
  const MutualFundsPage({super.key});

  @override
  State<MutualFundsPage> createState() => _MutualFundsPageState();
}

class _MutualFundsPageState extends State<MutualFundsPage> {
  List<FundHolding> holdings = loadHoldings();
  Map<int, FundPrice> prices = cachedPrices();
  bool loading = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (holdings.isEmpty) return;
    setState(() => loading = true);
    Map<int, FundPrice> latest = await refreshPrices(holdings);
    if (mounted)
      setState(() {
        prices = latest;
        loading = false;
      });
  }

  Future<void> save() async {
    await saveHoldings(holdings);
    if (mounted) setState(() {});
  }

  Future<void> addFund() async {
    ({int code, String name})? fund = await openBottomSheet(
      context,
      fullSnap: true,
      PopupFramework(
        title: "Add a fund",
        subtitle: "Search by fund name, e.g. \"Parag Parikh Flexi\"",
        child: _FundSearch(),
      ),
    );
    if (fund == null || !mounted) return;
    FundHolding holding =
        FundHolding(code: fund.code, name: fund.name, units: 0, invested: 0);
    bool saved = await editHolding(holding, isNew: true);
    if (saved) {
      holdings.add(holding);
      await save();
      refresh();
    }
  }

  Future<void> addStock() async {
    TextEditingController symbol = TextEditingController();
    String? picked = await openBottomSheet(
      context,
      popupWithKeyboard: true,
      PopupFramework(
        title: "Add a stock",
        subtitle:
            "Its NSE symbol, e.g. RELIANCE, TCS, HDFCBANK. For BSE add .BO (500325.BO); for US shares add .US (AAPL.US).",
        child: Column(
          children: [
            TextField(
              controller: symbol,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: "Symbol",
                prefixIcon: Icon(Icons.show_chart_rounded),
                filled: true,
                fillColor: getColor(context, "canvasContainer"),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
              onSubmitted: (text) => Navigator.of(context).pop(text),
            ),
            SizedBox(height: 12),
            Button(
              label: "Next",
              expandedLayout: true,
              onTap: () => Navigator.of(context).pop(symbol.text),
            ),
          ],
        ),
      ),
    );
    if (picked == null || picked.trim().isEmpty || !mounted) return;
    String ticker = normalizeStockSymbol(picked);
    FundHolding holding = FundHolding(
      code: newStockCode(holdings),
      name: ticker.endsWith(".NS")
          ? ticker.substring(0, ticker.length - 3)
          : ticker.endsWith(".BO")
              ? ticker.substring(0, ticker.length - 3) + " (BSE)"
              : ticker,
      units: 0,
      invested: 0,
      symbol: ticker,
    );
    bool saved = await editHolding(holding, isNew: true);
    if (saved) {
      holdings.add(holding);
      await save();
      refresh();
    }
  }

  /// Units, amount invested and SIP for a fund; returns true if saved
  Future<bool> editHolding(FundHolding holding, {bool isNew = false}) async {
    TextEditingController units = TextEditingController(
        text: holding.units == 0 ? "" : _number(holding.units, decimals: 4));
    TextEditingController invested = TextEditingController(
        text: holding.invested == 0 ? "" : _number(holding.invested));
    TextEditingController sip = TextEditingController(
        text: holding.sipAmount == null ? "" : _number(holding.sipAmount!));
    TextEditingController nav = TextEditingController(
        text: prices[holding.code] == null
            ? ""
            : _number(prices[holding.code]!.nav, decimals: 4));
    InputDecoration field(String label, String hint) => InputDecoration(
          labelText: label,
          hintText: hint,
          filled: true,
          fillColor: getColor(context, "canvasContainer"),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
        );
    bool? result = await openBottomSheet(
      context,
      PopupFramework(
        title: isNew ? "Your holding" : "Edit holding",
        subtitle: holding.name,
        child: Column(
          children: [
            TextField(
              controller: units,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: holding.isStock
                  ? field("Shares", "How many you hold")
                  : field("Units", "From your statement or app"),
            ),
            SizedBox(height: 10),
            TextField(
              controller: invested,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: field("Amount invested", "Total put in so far"),
            ),
            if (!holding.isStock) SizedBox(height: 10),
            if (!holding.isStock)
              TextField(
                controller: sip,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: field("Monthly SIP (optional)", "e.g. 5000"),
              ),
            SizedBox(height: 10),
            TextField(
              controller: nav,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: field(holding.isStock ? "Share price" : "Price (NAV)",
                  "Filled in automatically; type it if it doesn't load"),
            ),
            SizedBox(height: 14),
            Row(
              children: [
                if (!isNew)
                  TextButton(
                    onPressed: () {
                      holdings.remove(holding);
                      Navigator.of(context).pop(true);
                    },
                    child:
                        Text(holding.isStock ? "Remove stock" : "Remove fund"),
                  ),
                Spacer(),
                Button(
                  label: "Save",
                  onTap: () {
                    holding.units = double.tryParse(units.text.trim()) ?? 0;
                    holding.invested =
                        double.tryParse(invested.text.trim()) ?? 0;
                    holding.sipAmount = double.tryParse(sip.text.trim());
                    double? typedNav = double.tryParse(nav.text.trim());
                    if (typedNav != null &&
                        typedNav > 0 &&
                        (prices[holding.code] == null ||
                            (prices[holding.code]!.nav - typedNav).abs() >
                                0.00005)) {
                      setManualPrice(holding.code, typedNav).then((p) {
                        if (mounted) setState(() => prices = p);
                      });
                    }
                    Navigator.of(context).pop(true);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await save();
      return true;
    }
    return false;
  }

  Future<void> recordSip(FundHolding holding) async {
    FundPrice? price = prices[holding.code];
    if (price == null || holding.sipAmount == null) return;
    logSip(holding, holding.sipAmount!, price.nav);
    await save();
    openSnackbar(SnackbarMessage(
      title: "SIP logged",
      description: _number(holding.sipAmount! / price.nav, decimals: 3) +
          " units at NAV " +
          _number(price.nav, decimals: 4),
      icon: _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
    ));
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    var totals = portfolioTotals(holdings, prices);
    Color gainColor = totals.gain >= 0
        ? getColor(context, "incomeAmount")
        : getColor(context, "expenseAmount");
    String money(double value) => convertToMoney(allWallets, value);
    return PageFramework(
      dragDownToDismiss: true,
      title: hing("Investments"),
      actions: [
        IconButton(
          tooltip: "Update prices",
          onPressed: loading ? null : refresh,
          icon: loading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_icon(Icons.refresh_outlined, Icons.refresh_rounded)),
        ),
      ],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
          child: Container(
            decoration: BoxDecoration(
              color: getColor(context, "lightDarkAccentHeavyLight"),
              borderRadius: BorderRadius.circular(18),
              boxShadow: boxShadowCheck(boxShadowGeneral(context)),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(
                    text: "Current value",
                    fontSize: 13.5,
                    textColor: softTextColor(context)),
                TextFont(
                    text: money(totals.value),
                    fontSize: 30,
                    fontWeight: FontWeight.w800),
                SizedBox(height: 4),
                TextFont(
                  text: "Invested " +
                      money(totals.invested) +
                      "  ·  " +
                      (totals.gain >= 0 ? "+" : "−") +
                      money(totals.gain.abs()) +
                      " (" +
                      (totals.gain >= 0 ? "+" : "−") +
                      totals.gainPercent.abs().toStringAsFixed(1) +
                      "%)",
                  fontSize: 14,
                  maxLines: 2,
                  textColor:
                      holdings.isEmpty ? softTextColor(context) : gainColor,
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 8),
        if (holdings.any((h) => !h.isStock)) _heading(context, "Mutual funds"),
        for (FundHolding holding in holdings)
          if (!holding.isStock) _fundRow(context, holding, money),
        if (holdings.any((h) => h.isStock)) _heading(context, "Stocks"),
        for (FundHolding holding in holdings)
          if (holding.isStock) _fundRow(context, holding, money),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: Button(
                  label: "Add a fund",
                  icon: _icon(Icons.add_outlined, Icons.add_rounded),
                  expandedLayout: true,
                  onTap: addFund,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Button(
                  label: "Add a stock",
                  icon: Icons.show_chart_rounded,
                  expandedLayout: true,
                  onTap: addStock,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 18, 30),
          child: TextFont(
            text: "Fund prices are the latest NAV published by AMFI (through mfapi.in), usually from the previous working day. Share prices come from Yahoo Finance and can be about 15 minutes late. " +
                (kIsWeb
                    ? "In the browser live prices can't load (the price services only allow apps), so the phone app updates them; here you can tap a holding to type its price. "
                    : "") +
                "Values are estimates for tracking, not advice.",
            fontSize: 12,
            maxLines: 8,
            textColor: softTextColor(context),
          ),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 4),
        child: TextFont(
          text: text,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          textColor: Theme.of(context).colorScheme.primary,
        ),
      );

  Widget _fundRow(BuildContext context, FundHolding holding,
      String Function(double) money) {
    FundPrice? price = prices[holding.code];
    double value = price == null ? holding.invested : holding.units * price.nav;
    double gain = value - holding.invested;
    double percent = holding.invested <= 0 ? 0 : gain / holding.invested * 100;
    Color gainColor = gain >= 0
        ? getColor(context, "incomeAmount")
        : getColor(context, "expenseAmount");
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 14, 4),
      child: Tappable(
        color: getColor(context, "lightDarkAccent"),
        borderRadius: 16,
        onTap: () => editHolding(holding),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFont(
                text: holding.name,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                maxLines: 2,
              ),
              SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TextFont(
                      text: _number(holding.units, decimals: 3) +
                          (holding.isStock ? " shares" : " units") +
                          (price == null
                              ? " · tap to enter the price"
                              : (holding.isStock ? " · price " : " · NAV ") +
                                  _number(price.nav, decimals: 4) +
                                  " (" +
                                  price.date +
                                  ")"),
                      fontSize: 12.5,
                      maxLines: 2,
                      textColor: softTextColor(context),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      TextFont(
                          text: money(value),
                          fontSize: 17,
                          fontWeight: FontWeight.w800),
                      TextFont(
                        text: (gain >= 0 ? "+" : "−") +
                            percent.abs().toStringAsFixed(1) +
                            "%",
                        fontSize: 12.5,
                        textColor: gainColor,
                      ),
                    ],
                  ),
                ],
              ),
              if (holding.sipAmount != null && price != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => recordSip(holding),
                    icon: Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: Text("Log SIP of " + money(holding.sipAmount!)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FundSearch extends StatefulWidget {
  @override
  State<_FundSearch> createState() => _FundSearchState();
}

class _FundSearchState extends State<_FundSearch> {
  Timer? debounce;
  List<({int code, String name})> results = [];
  bool searching = false;
  String? problem;

  void search(String text) {
    debounce?.cancel();
    debounce = Timer(Duration(milliseconds: 450), () async {
      setState(() {
        searching = true;
        problem = null;
      });
      try {
        List<({int code, String name})> found = await searchFunds(text);
        if (mounted)
          setState(() {
            // Direct growth plans first: what most people hold
            found.sort((a, b) => _rank(a.name).compareTo(_rank(b.name)));
            results = found.take(40).toList();
            searching = false;
          });
      } catch (_) {
        if (mounted)
          setState(() {
            searching = false;
            problem = "Couldn't search right now. Check your internet.";
          });
      }
    });
  }

  int _rank(String name) {
    String lower = name.toLowerCase();
    return (lower.contains("direct") ? 0 : 2) +
        (lower.contains("growth") ? 0 : 1);
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          autofocus: true,
          onChanged: search,
          decoration: InputDecoration(
            hintText: "Fund name",
            prefixIcon: Icon(Icons.search_rounded),
            filled: true,
            fillColor: getColor(context, "canvasContainer"),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
          ),
        ),
        SizedBox(height: 8),
        if (searching) LinearProgressIndicator(),
        if (problem != null)
          TextFont(text: problem!, fontSize: 14, maxLines: 2),
        for (var fund in results)
          Tappable(
            color: Colors.transparent,
            borderRadius: 12,
            onTap: () => Navigator.of(context).pop(fund),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                  vertical: 10, horizontal: 6),
              child: TextFont(text: fund.name, fontSize: 14.5, maxLines: 2),
            ),
          ),
      ],
    );
  }
}
