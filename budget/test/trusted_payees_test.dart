import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/trustedPayees.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = {};
  });

  test("trusted after two adds with the same category", () async {
    expect(trustedPayeeFor("Zomato"), isNull);
    expect(await recordPayeeAdded("Zomato", "food"), false);
    expect(trustedPayeeFor("Zomato"), isNull);
    expect(await recordPayeeAdded("zomato ", "food"), true);
    expect(trustedPayeeFor("ZOMATO")?.categoryPk, "food");
    // A third add doesn't announce it again
    expect(await recordPayeeAdded("Zomato", "food"), false);
  });

  test("a different category starts again", () async {
    await recordPayeeAdded("Swiggy", "food");
    await recordPayeeAdded("Swiggy", "groceries");
    expect(trustedPayeeFor("Swiggy"), isNull);
    expect(await recordPayeeAdded("Swiggy", "groceries"), true);
    expect(trustedPayeeFor("Swiggy")?.categoryPk, "groceries");
  });

  test("Undo forgets the trust until two more adds", () async {
    await recordPayeeAdded("Uber", "travel");
    await recordPayeeAdded("Uber", "travel");
    await forgetPayeeTrust("Uber");
    expect(trustedPayeeFor("Uber"), isNull);
    await recordPayeeAdded("Uber", "travel");
    expect(trustedPayeeFor("Uber"), isNull);
    await recordPayeeAdded("Uber", "travel");
    expect(trustedPayeeFor("Uber"), isNotNull);
  });

  test("switched off per payee, or for everyone", () async {
    await recordPayeeAdded("Amazon", "shopping");
    await recordPayeeAdded("Amazon", "shopping");
    await setPayeeOff(payeeKey("Amazon"), true);
    expect(trustedPayeeFor("Amazon"), isNull);
    await setPayeeOff(payeeKey("Amazon"), false);
    expect(trustedPayeeFor("Amazon"), isNotNull);
    appStateSettings["captureAutoAddTrusted"] = false;
    expect(trustedPayeeFor("Amazon"), isNull);
  });

  test("no payee name, no trust", () async {
    expect(await recordPayeeAdded(null, "food"), false);
    expect(await recordPayeeAdded("  ", "food"), false);
    expect(trustedPayeeFor(null), isNull);
  });
}
