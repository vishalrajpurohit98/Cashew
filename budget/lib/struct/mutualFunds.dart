import 'dart:convert';

import 'package:budget/struct/settings.dart';
import 'package:http/http.dart' as http;

// Mutual fund holdings with prices (NAV) from the free public mfapi.in
// service (AMFI data). Holdings are kept in the app's settings.

const String _api = "https://api.mfapi.in/mf";

class FundHolding {
  FundHolding({
    required this.code,
    required this.name,
    required this.units,
    required this.invested,
    this.sipAmount,
  });
  final int code;
  final String name;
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
      };

  static FundHolding fromJson(Map<String, dynamic> json) => FundHolding(
        code: json["code"],
        name: json["name"] ?? "",
        units: (json["units"] as num?)?.toDouble() ?? 0,
        invested: (json["invested"] as num?)?.toDouble() ?? 0,
        sipAmount: (json["sipAmount"] as num?)?.toDouble(),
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

/// Fetches today's NAV for each fund; keeps the last known one on failure
Future<Map<int, FundPrice>> refreshPrices(List<FundHolding> holdings) async {
  Map<int, FundPrice> prices = cachedPrices();
  await Future.wait(holdings.map((h) async {
    try {
      http.Response response = await http
          .get(Uri.parse(_api + "/" + h.code.toString() + "/latest"))
          .timeout(Duration(seconds: 15));
      FundPrice? price =
          response.statusCode == 200 ? parseLatestNav(response.body) : null;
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
