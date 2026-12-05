import 'dart:async';

import 'package:budget/colors.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/aiAssistantPage.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/undoActions.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// The + button's quick add: amount, one of your most-used categories, save.
// "More details" opens the full page with what was entered so far.

IconData _icon(IconData outlined, IconData rounded) =>
    appStateSettings["outlinedIcons"] ? outlined : rounded;

/// Your most-used main categories of the last 4 months, then the rest in
/// their usual order
Future<List<TransactionCategory>> mostUsedCategories(
    {required bool income, int count = 7}) async {
  List<TransactionCategory> all = (await database.getAllCategories())
      .where((c) => c.mainCategoryPk == null && c.income == income)
      .toList();
  Expression<int> uses = database.transactions.transactionPk.count();
  List<TypedResult> rows = await (database.selectOnly(database.transactions)
        ..addColumns([database.transactions.categoryFk, uses])
        ..where(database.transactions.dateCreated.isBiggerThanValue(
                DateTime.now().subtract(Duration(days: 120))) &
            database.transactions.income.equals(income) &
            database.transactions.categoryFk.equals("0").not())
        ..groupBy([database.transactions.categoryFk])
        ..orderBy([OrderingTerm.desc(uses)])
        ..limit(30))
      .get();
  Map<String, int> rank = {};
  for (TypedResult row in rows) {
    String? pk = row.read(database.transactions.categoryFk);
    if (pk != null) rank[pk] = rank.length;
  }
  List<TransactionCategory> sorted = [...all];
  sorted.sort((a, b) {
    int ra = rank[a.categoryPk] ?? 1000 + all.indexOf(a);
    int rb = rank[b.categoryPk] ?? 1000 + all.indexOf(b);
    return ra.compareTo(rb);
  });
  return sorted.take(count).toList();
}

Future openQuickAddSheet(BuildContext context) {
  return openBottomSheet(
    context,
    fullSnap: true,
    PopupFramework(
      title: "Quick add",
      hasPadding: false,
      underTitleSpace: false,
      child: QuickAddSheet(),
    ),
  );
}

class QuickAddSheet extends StatefulWidget {
  const QuickAddSheet({super.key});

  @override
  State<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<QuickAddSheet> {
  bool income = false;
  double amount = 0;
  String amountText = "";
  TransactionCategory? category;
  TransactionCategory? subcategory;
  String walletPk = appStateSettings["selectedWalletPk"] ?? "0";
  final TextEditingController titleController = TextEditingController();
  Future<List<TransactionCategory>>? topCategories;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    topCategories = mostUsedCategories(income: income);
    titleController.addListener(titleChanged);
  }

  @override
  void dispose() {
    titleController.dispose();
    ruleTimer?.cancel();
    super.dispose();
  }

  Timer? ruleTimer;
  bool categoryFromRule = false;

  // Typing a title like "Zomato" picks its category from the auto-category
  // rules, unless a category was already chosen by hand
  void titleChanged() {
    ruleTimer?.cancel();
    ruleTimer = Timer(Duration(milliseconds: 400), () async {
      if (!mounted || (category != null && !categoryFromRule)) return;
      String text = titleController.text.trim();
      String? pk = text.length < 2 ? null : await categoryFromRules(text);
      TransactionCategory? found =
          pk == null ? null : await database.getCategoryInstanceOrNull(pk);
      if (!mounted) return;
      if (found == null) {
        if (categoryFromRule)
          setState(() {
            category = null;
            subcategory = null;
            categoryFromRule = false;
          });
        return;
      }
      TransactionCategory main = found;
      TransactionCategory? sub;
      if (found.mainCategoryPk != null) {
        sub = found;
        main = await database.getCategoryInstance(found.mainCategoryPk!);
      }
      if (!mounted || main.income != income) return;
      setState(() {
        category = main;
        subcategory = sub;
        categoryFromRule = true;
      });
    });
  }

  void setIncome(bool value) {
    if (value == income) return;
    setState(() {
      income = value;
      category = null;
      subcategory = null;
      topCategories = mostUsedCategories(income: income);
    });
  }

  Future<void> pickOtherCategory() async {
    MainAndSubcategory picked = await selectCategorySequence(
      context,
      selectedCategory: category,
      setSelectedCategory: (_) {},
      selectedSubCategory: subcategory,
      setSelectedSubCategory: (_) {},
      selectedIncomeInitial: income,
      allowReorder: false,
    );
    if (picked.main != null && mounted) {
      setState(() {
        category = picked.main;
        subcategory = picked.sub;
        income = picked.main!.income;
      });
    }
  }

  TransactionWallet? get wallet =>
      Provider.of<AllWallets>(context, listen: false).indexedByPk[walletPk] ??
      Provider.of<AllWallets>(context, listen: false).list.firstOrNull;

  Future<void> save() async {
    if (saving) return;
    if (amount == 0) {
      openSnackbar(SnackbarMessage(title: "Enter an amount"));
      return;
    }
    if (category == null) {
      openSnackbar(SnackbarMessage(
        title: "Pick a category",
        icon: _icon(Icons.category_outlined, Icons.category_rounded),
      ));
      return;
    }
    TransactionWallet? account = wallet;
    if (account == null) return;
    saving = true;
    String title = titleController.text.trim();
    try {
      int? rowId = await database.createOrUpdateTransaction(
        Transaction(
          transactionPk: "-1",
          name: title,
          amount: amount.abs() * (income ? 1 : -1),
          note: "",
          categoryFk: category!.categoryPk,
          subCategoryFk: subcategory?.categoryPk,
          walletFk: account.walletPk,
          dateCreated: DateTime.now(),
          income: income,
          paid: true,
          skipPaid: false,
        ),
        insert: true,
      );
      if (title != "" && appStateSettings["autoAddAssociatedTitles"] == true)
        await addAssociatedTitles(title, subcategory ?? category!);
      savingHapticFeedback();
      if (!mounted) return;
      String label = (title == "" ? (subcategory ?? category)!.name : title);
      String money = convertToMoney(
        Provider.of<AllWallets>(context, listen: false),
        amount.abs(),
        currencyKey: account.currency,
        decimals: account.decimals,
      );
      Navigator.of(context).pop();
      if (rowId != null) {
        Transaction added = await database.getTransactionFromRowId(rowId);
        flashTransaction(added.transactionPk, flashCount: 2);
        openSnackbar(
          SnackbarMessage(
            title: (income ? "Added income " : "Added ") + money,
            description: label,
            icon:
                _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
            timeout: undoTimeout,
            actionLabel: "Undo",
            onTap: () async {
              await database.deleteTransaction(added.transactionPk);
              openSnackbar(SnackbarMessage(
                title: "Removed",
                icon: _icon(Icons.undo_outlined, Icons.undo_rounded),
              ));
            },
          ),
        );
      }
    } catch (e) {
      openSnackbar(SnackbarMessage(
        title: "Couldn't add it",
        description: e.toString(),
        icon: _icon(Icons.warning_amber_outlined, Icons.warning_amber_rounded),
      ));
    } finally {
      saving = false;
    }
  }

  void moreDetails() {
    TransactionWallet? account = wallet;
    String title = titleController.text.trim();
    Navigator.of(context).pop();
    pushRoute(
      context,
      AddTransactionPage(
        routesToPopAfterDelete: RoutesToPopAfterDelete.None,
        selectedAmount: amount == 0 ? null : amount.abs(),
        selectedIncome: income,
        selectedCategory: category,
        selectedSubCategory: subcategory,
        selectedWallet: account,
        selectedTitle: title == "" ? null : title,
        startInitialAddTransactionSequence: false,
      ),
    );
  }

  Widget typeToggle() {
    ColorScheme scheme = Theme.of(context).colorScheme;
    Widget option(String label, bool value) {
      bool selected = income == value;
      Color tint = value
          ? getColor(context, "incomeAmount")
          : getColor(context, "expenseAmount");
      return Expanded(
        child: Tappable(
          color: selected
              ? tint.withOpacity(0.16)
              : getColor(context, "lightDarkAccent"),
          borderRadius: 100,
          onTap: () => setIncome(value),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
            child: Center(
              child: TextFont(
                text: label,
                fontSize: 14.5,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                textColor: selected ? tint : scheme.onSurface,
              ),
            ),
          ),
        ),
      );
    }

    return Row(children: [
      option("Expense", false),
      SizedBox(width: 8),
      option("Income", true),
    ]);
  }

  Widget categoryTile(
      {required Widget icon,
      required String label,
      required bool selected,
      required VoidCallback onTap}) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 2),
      child: Tappable(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: 16,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
          child: Column(
            children: [
              icon,
              SizedBox(height: 4),
              TextFont(
                text: label,
                fontSize: 11.5,
                maxLines: 1,
                textAlign: TextAlign.center,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                textColor:
                    selected ? scheme.onSecondaryContainer : scheme.onSurface,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget categoryRow() {
    return FutureBuilder<List<TransactionCategory>>(
      future: topCategories,
      builder: (context, snapshot) {
        List<TransactionCategory> top = snapshot.data ?? [];
        bool pickedOther = category != null &&
            !top.any((c) => c.categoryPk == category!.categoryPk);
        // 4 across, 2 rows: your top categories and "More"
        if (pickedOther) top = top.take(6).toList();
        return LayoutBuilder(builder: (context, constraints) {
          double tileWidth = ((constraints.maxWidth - 28) / 4).clamp(60, 96);
          return Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
            child: Wrap(
              alignment: WrapAlignment.start,
              runSpacing: 2,
              children: [
                if (pickedOther)
                  categoryTile(
                    icon: CategoryIcon(
                      category: subcategory ?? category!,
                      categoryPk: (subcategory ?? category!).categoryPk,
                      size: 30,
                      sizePadding: 14,
                      borderRadius: 100,
                      canEditByLongPress: false,
                    ),
                    label: (subcategory ?? category!).name,
                    selected: true,
                    onTap: pickOtherCategory,
                  ),
                for (TransactionCategory c in top)
                  categoryTile(
                    icon: CategoryIcon(
                      category: c,
                      categoryPk: c.categoryPk,
                      size: 30,
                      sizePadding: 14,
                      borderRadius: 100,
                      canEditByLongPress: false,
                    ),
                    label: c.name,
                    selected: category?.categoryPk == c.categoryPk,
                    onTap: () => setState(() {
                      category = c;
                      subcategory = null;
                    }),
                  ),
                categoryTile(
                  icon: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: getColor(context, "lightDarkAccentHeavy"),
                    ),
                    child: Icon(
                      _icon(
                          Icons.more_horiz_outlined, Icons.more_horiz_rounded),
                    ),
                  ),
                  label: "More",
                  selected: false,
                  onTap: pickOtherCategory,
                ),
              ].map((tile) => SizedBox(width: tileWidth, child: tile)).toList(),
            ),
          );
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
          child: typeToggle(),
        ),
        SizedBox(height: 4),
        SelectAmount(
          padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
          amountPassed: amountText,
          enableWalletPicker: true,
          hideWalletPickerIfOneCurrency: false,
          selectedWalletPk: walletPk,
          walletPkForCurrency: walletPk,
          setSelectedWalletPk: (pk) => setState(() => walletPk = pk),
          onlyShowCurrencyIcon: true,
          setSelectedAmount: (value, text) {
            amount = value;
            amountText = text;
          },
          extraWidgetAboveNumbers: Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: Column(
              children: [
                categoryRow(),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 18, 0),
                  child: TextField(
                    controller: titleController,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: "Title (optional), e.g. Zomato",
                      prefixIcon: Icon(
                        _icon(
                            Icons.edit_note_outlined, Icons.edit_note_rounded),
                        size: 20,
                      ),
                      filled: true,
                      fillColor: getColor(context, "lightDarkAccent"),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 12, vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          next: save,
          nextLabel: income ? "Add income" : "Add expense",
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 2, bottom: 6),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  pushRoute(context, AiAssistantPage(startListening: true));
                },
                icon: Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text("Say it to AI"),
              ),
              TextButton.icon(
                onPressed: moreDetails,
                icon: Icon(_icon(Icons.tune_outlined, Icons.tune_rounded),
                    size: 18),
                label: Text("More details"),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
