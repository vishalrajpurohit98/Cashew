import 'dart:convert';

import 'package:budget/struct/settings.dart';
import 'package:http/http.dart' as http;

// Mutual fund and stock holdings. Fund prices (NAV) come from the free public
// mfapi.in service (AMFI data); share prices from Yahoo Finance's public
// chart service. Holdings are kept in the app's settings. Stocks have a
// ticker ([symbol]) and a negative [code] that keys their price.

const String _api = "https://api.mfapi.in/mf";

class FundHolding {
  FundHolding({
    required this.code,
    required this.name,
    required this.units,
    required this.invested,
    this.sipAmount,
    this.symbol,
  });
  final int code;
  final String name;
  // Stock ticker, e.g. "RELIANCE.NS"; null for a mutual fund
  final String? symbol;
  bool get isStock => symbol != null;
  double units;
  // Money put in so far
  double invested;
  // Monthly SIP amount, if any
  double? sipAmount;

  Map<String, dynamic> toJson() => {
        "code": code,
        "name": name,
        "units": units,
        "invested": invested,
        "sipAmount": sipAmount,
        if (symbol != null) "symbol": symbol,
      };

  static FundHolding fromJson(Map<String, dynamic> json) => FundHolding(
        code: json["code"],
        name: json["name"] ?? "",
        units: (json["units"] as num?)?.toDouble() ?? 0,
        invested: (json["invested"] as num?)?.toDouble() ?? 0,
        sipAmount: (json["sipAmount"] as num?)?.toDouble(),
        symbol: json["symbol"],
      );
}

class FundPrice {
  const FundPrice(this.nav, this.date);
  final double nav;
  // As published, e.g. "02-12-2026"
  final String date;
}

List<FundHolding> loadHoldings() {
  try {
    return [
      for (dynamic item in jsonDecode(appStateSettings["mutualFunds"] ?? "[]"))
        FundHolding.fromJson(Map<String, dynamic>.from(item))
    ];
  } catch (_) {
    return [];
  }
}

Future<void> saveHoldings(List<FundHolding> holdings) => updateSettings(
    "mutualFunds", jsonEncode(holdings.map((h) => h.toJson()).toList()),
    updateGlobalState: false);

Map<int, FundPrice> cachedPrices() {
  try {
    Map<String, dynamic> raw =
        jsonDecode(appStateSettings["mutualFundPrices"] ?? "{}");
    return {
      for (var entry in raw.entries)
        int.parse(entry.key): FundPrice(
            (entry.value["nav"] as num).toDouble(), entry.value["date"])
    };
  } catch (_) {
    return {};
  }
}

/// Funds whose name matches [query]
Future<List<({int code, String name})>> searchFunds(String query) async {
  if (query.trim().length < 3) return [];
  http.Response response = await http
      .get(Uri.parse(_api + "/search?q=" + Uri.encodeQueryComponent(query)))
      .timeout(Duration(seconds: 15));
  if (response.statusCode != 200) return [];
  return [
    for (dynamic item in jsonDecode(response.body))
      (code: item["schemeCode"] as int, name: item["schemeName"].toString())
  ];
}

/// The NAV in a mfapi.in "latest" answer
FundPrice? parseLatestNav(String body) {
  try {
    Map<String, dynamic> json = jsonDecode(body);
    List data = json["data"];
    if (data.isEmpty) return null;
    double? nav = double.tryParse(data.first["nav"].toString());
    if (nav == null || nav <= 0) return null;
    return FundPrice(nav, data.first["date"].toString());
  } catch (_) {
    return null;
  }
}

/// "reliance" -> "RELIANCE.NS" (NSE). Keeps an exchange already given,
/// e.g. "500325.BO" for BSE or "AAPL" with [addNse] false.
String normalizeStockSymbol(String text, {bool addNse = true}) {
  String symbol = text.trim().toUpperCase().replaceAll(" ", "");
  if (symbol.isEmpty) return symbol;
  // Yahoo writes US shares without an exchange
  if (symbol.endsWith(".US")) return symbol.substring(0, symbol.length - 3);
  if (addNse && !symbol.contains(".") && !symbol.startsWith("^"))
    symbol = symbol + ".NS";
  return symbol;
}

/// A new negative code for a stock (fund codes are positive)
int newStockCode(List<FundHolding> holdings) {
  int code = -1;
  for (FundHolding h in holdings) if (h.code <= code) code = h.code - 1;
  return code;
}

/// The price in a Yahoo Finance chart answer
FundPrice? parseYahooPrice(String body) {
  try {
    Map<String, dynamic> meta = jsonDecode(body)["chart"]["result"][0]["meta"];
    double? price = (meta["regularMarketPrice"] as num?)?.toDouble();
    if (price == null || price <= 0) return null;
    int? seconds = (meta["regularMarketTime"] as num?)?.toInt();
    DateTime time = seconds == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    return FundPrice(
        price,
        time.day.toString().padLeft(2, "0") +
            "-" +
            time.month.toString().padLeft(2, "0") +
            "-" +
            time.year.toString());
  } catch (_) {
    return null;
  }
}

Future<FundPrice?> _fetchPrice(FundHolding h) async {
  if (h.isStock) {
    http.Response response = await http
        .get(Uri.parse("https://query1.finance.yahoo.com/v8/finance/chart/" +
            Uri.encodeComponent(h.symbol!) +
            "?range=1d&interval=1d"))
        .timeout(Duration(seconds: 15));
    return response.statusCode == 200 ? parseYahooPrice(response.body) : null;
  }
  http.Response response = await http
      .get(Uri.parse(_api + "/" + h.code.toString() + "/latest"))
      .timeout(Duration(seconds: 15));
  return response.statusCode == 200 ? parseLatestNav(response.body) : null;
}

/// Fetches today's price for each fund and stock; keeps the last known one
/// on failure
Future<Map<int, FundPrice>> refreshPrices(List<FundHolding> holdings) async {
  Map<int, FundPrice> prices = cachedPrices();
  await Future.wait(holdings.map((h) async {
    try {
      FundPrice? price = await _fetchPrice(h);
      if (price != null) prices[h.code] = price;
    } catch (_) {}
  }));
  await updateSettings(
      "mutualFundPrices",
      jsonEncode({
        for (var entry in prices.entries)
          entry.key.toString(): {
            "nav": entry.value.nav,
            "date": entry.value.date
          }
      }),
      updateGlobalState: false);
  return prices;
}

/// Totals across funds: value now, money put in, and gain
({double value, double invested, double gain, double gainPercent})
    portfolioTotals(List<FundHolding> holdings, Map<int, FundPrice> prices) {
  double value = 0, invested = 0;
  for (FundHolding h in holdings) {
    invested += h.invested;
    value +=
        prices[h.code] == null ? h.invested : h.units * prices[h.code]!.nav;
  }
  double gain = value - invested;
  return (
    value: value,
    invested: invested,
    gain: gain,
    gainPercent: invested <= 0 ? 0 : gain / invested * 100
  );
}

/// Saves a price typed by hand (when live prices can't load, e.g. on the
/// website)
Future<Map<int, FundPrice>> setManualPrice(int code, double nav) async {
  Map<int, FundPrice> prices = cachedPrices();
  DateTime now = DateTime.now();
  prices[code] = FundPrice(
      nav,
      now.day.toString().padLeft(2, "0") +
          "-" +
          now.month.toString().padLeft(2, "0") +
          "-" +
          now.year.toString() +
          ", entered");
  await updateSettings(
      "mutualFundPrices",
      jsonEncode({
        for (var entry in prices.entries)
          entry.key.toString(): {
            "nav": entry.value.nav,
            "date": entry.value.date
          }
      }),
      updateGlobalState: false);
  return prices;
}

/// One SIP instalment bought at [nav]
void logSip(FundHolding holding, double amount, double nav) {
  if (nav <= 0 || amount <= 0) return;
  holding.invested += amount;
  holding.units += amount / nav;
}
