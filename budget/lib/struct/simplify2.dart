import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';

// Once, after the database is open:
// - the overall monthly budget is no longer pinned to Home, because the Home
//   summary card shows the same month total; its amount becomes the card's
//   monthly limit if none was set
// - "Several currencies" is switched on if any account is not in rupees, so
//   nobody loses the currency pickers they rely on

bool isOverallBudget(Budget budget) {
  bool empty(List<String>? list) => list == null || list.isEmpty;
  return empty(budget.categoryFks) &&
      empty(budget.categoryFksExclude) &&
      empty(budget.walletFks) &&
      budget.income == false &&
      budget.addedTransactionsOnly == false &&
      budget.reoccurrence == BudgetReoccurence.monthly &&
      budget.periodLength == 1;
}

Future<void> applySimplify2() async {
  if (appStateSettings["simplify2Applied"] == true) return;
  try {
    List<TransactionWallet> wallets = await database.getAllWallets();
    if (wallets.any((w) => (w.currency ?? "inr") != "inr"))
      await updateSettings("multiCurrency", true, updateGlobalState: false);

    List<Budget> budgets = await database.getAllBudgets();
    for (Budget budget in budgets) {
      if (budget.pinned != true || budget.archived || !isOverallBudget(budget))
        continue;
      await database.createOrUpdateBudget(
        budget.copyWith(pinned: false),
        updateSharedEntry: false,
      );
      if (appStateSettings["monthlySpendingLimit"] == null && budget.amount > 0)
        await updateSettings("monthlySpendingLimit", budget.amount,
            updateGlobalState: false);
    }
    await updateSettings("simplify2Applied", true, updateGlobalState: true);
  } catch (e) {
    print("Simplify update: " + e.toString());
  }
}
