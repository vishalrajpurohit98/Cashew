import 'package:budget/database/tables.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Duration undoTimeout = Duration(seconds: 6);

/// A slightly stronger buzz than saving, for deletes (same setting)
void deletingHapticFeedback() {
  if (appStateSettings["savingHapticFeedback"] == true) {
    HapticFeedback.mediumImpact();
  }
}

/// Deletes the transactions and shows a snackbar with an Undo button that
/// puts them back exactly as they were
Future<void> deleteTransactionsWithUndo(
  List<String> transactionPks, {
  required String title,
  String? description,
}) async {
  List<Transaction> removed = [];
  for (String pk in transactionPks) {
    try {
      removed.add(await database.getTransactionFromPk(pk));
    } catch (_) {}
  }
  deletingHapticFeedback();
  if (transactionPks.length == 1) {
    await database.deleteTransaction(transactionPks.first);
  } else {
    await database.deleteTransactions(transactionPks);
  }
  openSnackbar(
    SnackbarMessage(
      title: title,
      description: description,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.delete_outlined
          : Icons.delete_rounded,
      timeout:
          removed.isEmpty ? const Duration(milliseconds: 3500) : undoTimeout,
      actionLabel: removed.isEmpty ? null : "Undo",
      onTap: removed.isEmpty
          ? null
          : () async {
              for (Transaction transaction in removed) {
                await database.createOrUpdateTransaction(transaction);
              }
              savingHapticFeedback();
              openSnackbar(
                SnackbarMessage(
                  title: removed.length == 1
                      ? "Transaction restored"
                      : removed.length.toString() + " transactions restored",
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.restore_outlined
                      : Icons.restore_rounded,
                ),
              );
            },
    ),
  );
}

/// After editing a transaction: a snackbar with Undo that restores [before]
void offerUndoEdit(Transaction before, {String? description}) {
  openSnackbar(
    SnackbarMessage(
      title: "Changes saved",
      description: description,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.check_circle_outlined
          : Icons.check_circle_rounded,
      timeout: undoTimeout,
      actionLabel: "Undo",
      onTap: () async {
        await database.createOrUpdateTransaction(before);
        openSnackbar(
          SnackbarMessage(
            title: "Change undone",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.undo_outlined
                : Icons.undo_rounded,
          ),
        );
      },
    ),
  );
}
