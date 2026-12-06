import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated_migrations/schema.dart';
import 'generated_migrations/schema_v46.dart' as v46;

// Checks that a database from the previous version (46) is upgraded to the
// credit card version (47) without losing anything
// Some columns default to "now" in whole seconds (e.g. wallets'
// date_time_modified). The upgraded database keeps the value from when the
// version 46 database was made, so it only matches the expected schema if
// both are made within the same second. Starting just after a second ticks
// over keeps the check from failing now and then (about 1 run in 5).
Future<void> startOfNextSecond() => Future.delayed(
    Duration(milliseconds: 1000 - DateTime.now().millisecond + 5));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  test('upgrading from 46 to 47 matches the new schema', () async {
    await startOfNextSecond();
    final connection = await verifier.startAt(46);
    final db = FinanceDatabase(connection);
    await verifier.migrateAndValidate(db, 47);
    await db.close();
  });

  test('accounts survive the upgrade and start without card settings',
      () async {
    await startOfNextSecond();
    final schema = await verifier.schemaAt(46);

    final oldDb = v46.DatabaseAtV46(schema.newConnection());
    await oldDb.into(oldDb.wallets).insert(v46.WalletsCompanion.insert(
          walletPk: "bank",
          name: "Bank",
          dateCreated: DateTime(2026, 1, 1),
          order: 0,
          currency: const Value("inr"),
        ));
    await oldDb.close();

    final db = FinanceDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 47);
    final List<TransactionWallet> wallets = await db.select(db.wallets).get();
    expect(wallets.length, 1);
    expect(wallets.single.walletPk, "bank");
    expect(wallets.single.name, "Bank");
    expect(wallets.single.currency, "inr");
    expect(wallets.single.creditLimit, isNull);
    expect(wallets.single.billDay, isNull);
    expect(wallets.single.billBufferDays, isNull);

    // The new columns can be written
    await db.update(db.wallets).replace(wallets.single.copyWith(
        creditLimit: const Value(50000),
        billDay: const Value(10),
        billBufferDays: const Value(20)));
    final TransactionWallet card = await db.select(db.wallets).getSingle();
    expect(card.creditLimit, 50000);
    expect(card.billDay, 10);
    expect(card.billBufferDays, 20);
    await db.close();
  });
}
