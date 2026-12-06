import 'dart:convert';

import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';

// Trusted payees: after you add payments to the same payee with the same
// category twice in a row (say Zomato → Food), their next payments are added
// automatically and you're told, with Undo. Each payee can be switched off.
//
// Kept in its own preference ("trustedPayees"), not in the app settings,
// because payments can be added in the background while the app is open.

const String _key = "trustedPayees";
const int timesToTrust = 2;

bool get autoAddTrustedEnabled =>
    appStateSettings["captureAutoAddTrusted"] != false;

class TrustedPayee {
  TrustedPayee({
    required this.key,
    required this.name,
    required this.categoryPk,
    this.count = 1,
    this.off = false,
  });
  final String key;
  final String name;
  final String categoryPk;
  final int count;

  /// Switched off by you: never added automatically
  final bool off;

  bool get trusted => count >= timesToTrust && !off;

  TrustedPayee copyWith(
          {String? name, String? categoryPk, int? count, bool? off}) =>
      TrustedPayee(
        key: key,
        name: name ?? this.name,
        categoryPk: categoryPk ?? this.categoryPk,
        count: count ?? this.count,
        off: off ?? this.off,
      );

  Map<String, dynamic> toJson() =>
      {"name": name, "categoryPk": categoryPk, "count": count, "off": off};

  static TrustedPayee fromJson(String key, Map<String, dynamic> json) =>
      TrustedPayee(
        key: key,
        name: json["name"] ?? key,
        categoryPk: json["categoryPk"] ?? "",
        count: json["count"] ?? 0,
        off: json["off"] == true,
      );
}

/// "Zomato Ltd " and "zomato ltd" are the same payee
String payeeKey(String? merchant) =>
    (merchant ?? "").trim().toLowerCase().replaceAll(RegExp(r"\s+"), " ");

Map<String, TrustedPayee> loadTrustedPayees() {
  try {
    Map<String, dynamic> raw =
        jsonDecode(sharedPreferences.getString(_key) ?? "{}");
    return {
      for (MapEntry<String, dynamic> entry in raw.entries)
        entry.key: TrustedPayee.fromJson(
            entry.key, Map<String, dynamic>.from(entry.value))
    };
  } catch (_) {
    return {};
  }
}

Future<void> _save(Map<String, TrustedPayee> payees) async {
  await sharedPreferences.setString(
      _key,
      jsonEncode({
        for (TrustedPayee payee in payees.values) payee.key: payee.toJson()
      }));
}

/// The trusted payee for this merchant, if its payments should be added
/// automatically
TrustedPayee? trustedPayeeFor(String? merchant) {
  if (!autoAddTrustedEnabled) return null;
  String key = payeeKey(merchant);
  if (key.isEmpty) return null;
  TrustedPayee? payee = loadTrustedPayees()[key];
  return payee != null && payee.trusted ? payee : null;
}

/// After a payment to [merchant] is added with [categoryPk]. Returns true
/// when the payee has just become trusted.
Future<bool> recordPayeeAdded(String? merchant, String categoryPk) async {
  String key = payeeKey(merchant);
  if (key.isEmpty) return false;
  Map<String, TrustedPayee> payees = loadTrustedPayees();
  TrustedPayee? payee = payees[key];
  TrustedPayee updated;
  if (payee == null || payee.categoryPk != categoryPk) {
    // A different category starts the count again
    updated = TrustedPayee(
      key: key,
      name: merchant!.trim(),
      categoryPk: categoryPk,
      count: 1,
      off: payee?.off ?? false,
    );
  } else {
    updated = payee.copyWith(count: payee.count + 1);
  }
  payees[key] = updated;
  await _save(payees);
  return !updated.off &&
      updated.count == timesToTrust &&
      (payee == null || payee.count < timesToTrust);
}

/// Undo of an automatic add: stop trusting until it's added twice again
Future<void> forgetPayeeTrust(String? merchant) async {
  String key = payeeKey(merchant);
  Map<String, TrustedPayee> payees = loadTrustedPayees();
  if (payees[key] == null) return;
  payees[key] = payees[key]!.copyWith(count: 0);
  await _save(payees);
}

Future<void> setPayeeOff(String key, bool off) async {
  Map<String, TrustedPayee> payees = loadTrustedPayees();
  if (payees[key] == null) return;
  payees[key] = payees[key]!.copyWith(off: off);
  await _save(payees);
}

Future<void> removePayee(String key) async {
  Map<String, TrustedPayee> payees = loadTrustedPayees();
  payees.remove(key);
  await _save(payees);
}
