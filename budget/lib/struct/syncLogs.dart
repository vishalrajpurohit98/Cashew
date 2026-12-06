import 'dart:convert';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// What Firebase sync needs to compare databases: the device name, when each
// other device was last synced with, and the list of changes ("sync logs")
// found in another device's database snapshot.

String getCurrentDeviceName() {
  return (clientID).split("-")[0];
}

Future<DateTime> getDateOfLastSyncedWithClient(String clientIDForSync) async {
  String string =
      sharedPreferences.getString("dateOfLastSyncedWithClient") ?? "{}";
  String lastTimeSynced =
      (jsonDecode(string)[clientIDForSync] ?? "").toString();
  if (lastTimeSynced == "") return DateTime(0);
  try {
    return DateTime.parse(lastTimeSynced);
  } catch (e) {
    print("Error getting time of last sync " + e.toString());
    return DateTime(0);
  }
}

Future<bool> setDateOfLastSyncedWithClient(
    String clientIDForSync, DateTime dateTimeSynced) async {
  String string =
      sharedPreferences.getString("dateOfLastSyncedWithClient") ?? "{}";
  dynamic parsed = jsonDecode(string);
  parsed[clientIDForSync] = dateTimeSynced.toString();
  await sharedPreferences.setString(
      "dateOfLastSyncedWithClient", jsonEncode(parsed));
  return true;
}

class SyncLog {
  SyncLog({
    this.deleteLogType,
    this.updateLogType,
    required this.transactionDateTime,
    required this.pk,
    this.itemToUpdate,
  });

  DeleteLogType? deleteLogType;
  UpdateLogType? updateLogType;
  DateTime? transactionDateTime;
  String pk;
  dynamic itemToUpdate;

  @override
  String toString() {
    return "SyncLog(deleteLogType: $deleteLogType, updateLogType: $updateLogType, transactionDateTime: $transactionDateTime, pk: $pk, itemToUpdate: $itemToUpdate)";
  }
}

// Reads everything that changed in [databaseSync] (a snapshot of another
// device's database) since [lastSynced] and returns it as a list of changes
// that can be applied with database.processSyncLogs
Future<List<SyncLog>> collectSyncLogs(
    FinanceDatabase databaseSync, DateTime lastSynced) async {
  List<SyncLog> syncLogs = [];
  List<TransactionWallet> newWallets =
      await databaseSync.getAllNewWallets(lastSynced);
  for (TransactionWallet newEntry in newWallets) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.TransactionWallet,
      pk: newEntry.walletPk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW WALLETS");
  print(newWallets);

  List<TransactionCategory> newCategories =
      await databaseSync.getAllNewCategories(lastSynced);
  for (TransactionCategory newEntry in newCategories) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.TransactionCategory,
      pk: newEntry.categoryPk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW CATEGORIES");
  print(newCategories);

  List<Budget> newBudgets = await databaseSync.getAllNewBudgets(lastSynced);
  for (Budget newEntry in newBudgets) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.Budget,
      pk: newEntry.budgetPk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW BUDGETS");
  print(newBudgets);

  List<CategoryBudgetLimit> newCategoryBudgetLimits =
      await databaseSync.getAllNewCategoryBudgetLimits(lastSynced);
  for (CategoryBudgetLimit newEntry in newCategoryBudgetLimits) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.CategoryBudgetLimit,
      pk: newEntry.categoryLimitPk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW CATEGORY LIMITS");
  print(newCategoryBudgetLimits);

  List<Transaction> newTransactions =
      await databaseSync.getAllNewTransactions(lastSynced);
  for (Transaction newEntry in newTransactions) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.Transaction,
      pk: newEntry.transactionPk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW TRANSACTIONS");
  print(newTransactions);

  List<TransactionAssociatedTitle> newTitles =
      await databaseSync.getAllNewAssociatedTitles(lastSynced);
  for (TransactionAssociatedTitle newEntry in newTitles) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.TransactionAssociatedTitle,
      pk: newEntry.associatedTitlePk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW TITLES");
  print(newTitles);

  for (ScannerTemplate newEntry
      in (await databaseSync.getAllNewScannerTemplates(lastSynced))) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.ScannerTemplate,
      pk: newEntry.scannerTemplatePk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }

  List<Objective> newObjectives =
      await databaseSync.getAllNewObjectives(lastSynced);
  for (Objective newEntry in newObjectives) {
    syncLogs.add(SyncLog(
      deleteLogType: null,
      updateLogType: UpdateLogType.Objective,
      pk: newEntry.objectivePk,
      itemToUpdate: newEntry,
      transactionDateTime: newEntry.dateTimeModified,
    ));
  }
  print("NEW OBJECTIVES");
  print(newObjectives);

  List<DeleteLog> deleteLogs =
      await databaseSync.getAllNewDeleteLogs(lastSynced);

  for (DeleteLog deleteLog in deleteLogs) {
    syncLogs.add(SyncLog(
      deleteLogType: deleteLog.type,
      updateLogType: null,
      pk: deleteLog.entryPk,
      transactionDateTime: deleteLog.dateTimeModified,
    ));
  }

  print("DELETE LOGS");
  print(deleteLogs);
  return syncLogs;
}

// Opens a database snapshot (raw sqlite bytes) from another device and returns
// what changed in it since [lastSynced]
Future<List<SyncLog>> collectSyncLogsFromSnapshot(
    List<int> dataStore, DateTime lastSynced) async {
  FinanceDatabase databaseSync;
  if (kIsWeb) {
    databaseSync = await constructDb('syncdb',
        initialDataWeb: Uint8List.fromList(dataStore));
  } else {
    final dbFolder = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(dbFolder.path, 'syncdb.sqlite'));
    await dbFile.writeAsBytes(dataStore, flush: true);
    databaseSync = await constructDb('syncdb');
  }
  try {
    return await collectSyncLogs(databaseSync, lastSynced);
  } finally {
    await databaseSync.close();
  }
}
