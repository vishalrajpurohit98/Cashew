import 'package:budget/struct/hinglish.dart';
import 'dart:convert';
import 'dart:math';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/taxHelper.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Settings > Tax saver: how much of each tax-saving limit you've used this
// tax year, from the categories you choose (or #80C-style tags in notes).

class TaxHelperPage extends StatefulWidget {
  const TaxHelperPage({super.key});

  @override
  State<TaxHelperPage> createState() => _TaxHelperPageState();
}

class _TaxHelperPageState extends State<TaxHelperPage> {
  int yearOffset = 0;

  Map<String, dynamic> get config {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(appStateSettings["taxSections"] ?? "{}"));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveConfig(Map<String, dynamic> value) async {
    await updateSettings("taxSections", jsonEncode(value),
        updateGlobalState: false);
    if (mounted) setState(() {});
  }

  List<String> chosenFor(String key) =>
      List<String>.from(config["categories-" + key] ?? []);

  Future<void> chooseCategories(TaxSection section) async {
    List<String> chosen = chosenFor(section.key);
    await openBottomSheet(
      context,
      PopupFramework(
        title: section.title,
        subtitle: "Pick the categories that count, e.g. " + section.examples,
        child: SelectCategory(
          selectedCategories: chosen,
          setSelectedCategories: (categories) => chosen = categories ?? [],
          addButton: false,
          selectedIncome: false,
        ),
      ),
    );
    Map<String, dynamic> next = config;
    next["categories-" + section.key] = chosen;
    await saveConfig(next);
  }

  @override
  Widget build(BuildContext context) {
    var year = taxYear(DateTime.now(), offset: yearOffset);
    Map<String, dynamic> settings = config;
    return PageFramework(
      dragDownToDismiss: true,
      title: hing("Tax saver"),
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (int offset in [0, -1])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text("Tax year " +
                        taxYear(DateTime.now(), offset: offset).label),
                    selected: yearOffset == offset,
                    onSelected: (_) => setState(() => yearOffset = offset),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 18, 6),
          child: TextFont(
            text:
                "These deductions apply only if you file under the old tax regime. The default new regime doesn't allow them. Add #80C, #80D or #NPS to a transaction's note to count it without choosing its category.",
            fontSize: 12.5,
            maxLines: 6,
            textColor: softTextColor(context),
          ),
        ),
        for (TaxSection section in taxSections)
          _TaxSectionCard(
            key: ValueKey(section.key + yearOffset.toString()),
            section: section,
            from: year.start,
            to: year.end,
            chosen: chosenFor(section.key),
            limit: taxSectionLimit(section.key,
                selfSenior: settings["selfSenior"] == true,
                includeParents: settings["includeParents"] == true,
                parentsSenior: settings["parentsSenior"] == true),
            onChoose: () => chooseCategories(section),
            extra: section.key != "80D"
                ? null
                : Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (var (key, label) in [
                        ("selfSenior", "I'm a senior citizen"),
                        ("includeParents", "Includes parents"),
                        ("parentsSenior", "Parents are seniors"),
                      ])
                        if (key != "parentsSenior" ||
                            settings["includeParents"] == true)
                          FilterChip(
                            label: Text(label),
                            selected: settings[key] == true,
                            onSelected: (value) {
                              Map<String, dynamic> next = config;
                              next[key] = value;
                              saveConfig(next);
                            },
                          ),
                    ],
                  ),
          ),
        SizedBox(height: 30),
      ],
    );
  }
}

class _TaxSectionCard extends StatelessWidget {
  const _TaxSectionCard({
    required this.section,
    required this.from,
    required this.to,
    required this.chosen,
    required this.limit,
    required this.onChoose,
    this.extra,
    super.key,
  });
  final TaxSection section;
  final DateTime from;
  final DateTime to;
  final List<String> chosen;
  final double limit;
  final VoidCallback onChoose;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    ColorScheme scheme = Theme.of(context).colorScheme;
    Stream<List<Transaction>> stream = (database.select(database.transactions)
          ..where((t) =>
              t.paid.equals(true) &
              t.income.equals(false) &
              t.dateCreated.isBiggerOrEqualValue(from) &
              t.dateCreated
                  .isSmallerThanValue(DateTime(to.year, to.month, to.day + 1)))
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .watch();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 6),
      child: Container(
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(18),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 12),
        child: StreamBuilder<List<Transaction>>(
          stream: stream,
          builder: (context, snapshot) {
            List<Transaction> counted = [
              for (Transaction t in snapshot.data ?? [])
                if (countsForTaxSection(section,
                    categoryPk: t.categoryFk,
                    subCategoryPk: t.subCategoryFk,
                    title: t.name,
                    note: t.note,
                    chosenCategoryPks: chosen))
                  t
            ];
            double total = counted.fold(
                0.0,
                (sum, t) =>
                    sum +
                    t.amount.abs() *
                        amountRatioToPrimaryCurrencyGivenPk(
                            allWallets, t.walletFk));
            double left = max(0, limit - total);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(
                  text: section.title,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                TextFont(
                  text: section.section,
                  fontSize: 12.5,
                  textColor: softTextColor(context),
                ),
                SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TextFont(
                      text: convertToMoney(allWallets, total),
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                    TextFont(
                      text: "  of " + convertToMoney(allWallets, limit),
                      fontSize: 14,
                      textColor: softTextColor(context),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: limit <= 0 ? 0 : min(1, total / limit),
                    minHeight: 8,
                    backgroundColor: getColor(context, "lightDarkAccent"),
                    color: total >= limit
                        ? getColor(context, "incomeAmount")
                        : scheme.primary,
                  ),
                ),
                SizedBox(height: 6),
                TextFont(
                  text: total >= limit
                      ? "Limit reached"
                      : convertToMoney(allWallets, left) +
                          " more can still save tax",
                  fontSize: 13,
                  textColor: total >= limit
                      ? getColor(context, "incomeAmount")
                      : softTextColor(context),
                ),
                if (extra != null) ...[SizedBox(height: 8), extra!],
                SizedBox(height: 8),
                Tappable(
                  color: chosen.isEmpty
                      ? scheme.secondaryContainer
                      : getColor(context, "lightDarkAccent"),
                  borderRadius: 12,
                  onTap: onChoose,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 10, 8),
                    child: Row(
                      children: [
                        Icon(Icons.category_rounded,
                            size: 18, color: scheme.primary),
                        SizedBox(width: 8),
                        Expanded(
                          child: chosen.isEmpty
                              ? TextFont(
                                  text: "Choose categories (" +
                                      section.examples +
                                      ")",
                                  fontSize: 13,
                                  maxLines: 2,
                                )
                              : FutureBuilder<List<TransactionCategory>>(
                                  future: database.getAllCategories(),
                                  builder: (context, categories) => Wrap(
                                    spacing: 4,
                                    runSpacing: 2,
                                    children: [
                                      for (TransactionCategory c
                                          in (categories.data ?? []).where(
                                              (c) => chosen
                                                  .contains(c.categoryPk)))
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CategoryIcon(
                                              category: c,
                                              categoryPk: c.categoryPk,
                                              size: 14,
                                              sizePadding: 5,
                                              margin:
                                                  EdgeInsetsDirectional.only(
                                                      end: 4),
                                              borderRadius: 100,
                                              canEditByLongPress: false,
                                            ),
                                            TextFont(
                                                text: c.name + "  ",
                                                fontSize: 13),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                        Icon(Icons.edit_rounded,
                            size: 16, color: softTextColor(context)),
                      ],
                    ),
                  ),
                ),
                if (counted.isNotEmpty) ...[
                  SizedBox(height: 6),
                  for (Transaction t in counted.take(5))
                    TransactionEntry(
                      openPage: AddTransactionPage(
                        transaction: t,
                        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
                      ),
                      transaction: t,
                      useHorizontalPaddingConstrained: false,
                      containerColor: Colors.transparent,
                    ),
                  if (counted.length > 5)
                    TextFont(
                      text: "and " + (counted.length - 5).toString() + " more",
                      fontSize: 12.5,
                      textColor: softTextColor(context),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
