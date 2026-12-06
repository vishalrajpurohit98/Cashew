import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/trustedPayees.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

// Auto-capture > Trusted payees: who gets added automatically, with a
// switch for each and one for the whole feature.
class TrustedPayeesPage extends StatefulWidget {
  const TrustedPayeesPage({super.key});

  @override
  State<TrustedPayeesPage> createState() => _TrustedPayeesPageState();
}

class _TrustedPayeesPageState extends State<TrustedPayeesPage> {
  Map<String, TrustedPayee> payees = {};
  Map<String, String> categoryNames = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    await sharedPreferences.reload();
    Map<String, TrustedPayee> all = loadTrustedPayees();
    List<TransactionCategory> categories = await database.getAllCategories();
    if (!mounted) return;
    setState(() {
      // Trusted ones, and any you've switched off
      payees = {
        for (MapEntry<String, TrustedPayee> e in all.entries)
          if (e.value.count >= timesToTrust || e.value.off) e.key: e.value
      };
      categoryNames = {
        for (TransactionCategory c in categories) c.categoryPk: c.name
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    List<TrustedPayee> list = payees.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return PageFramework(
      title: "Trusted payees",
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 10),
          child: TextFont(
            text:
                "When you add payments to the same payee with the same category twice in a row, Kharcha trusts them: their next payments are added automatically, and you get a message with Undo. Undo, or a different category, starts the count again.",
            fontSize: 13.5,
            maxLines: 8,
            textColor: getColor(context, "textLight"),
          ),
        ),
        SettingsContainerSwitch(
          title: "Add trusted payees automatically",
          description: "Off: every payment waits for you",
          icon: Icons.verified_rounded,
          initialValue: autoAddTrustedEnabled,
          onSwitched: (value) async {
            await updateSettings("captureAutoAddTrusted", value,
                updateGlobalState: false);
            setState(() {});
          },
        ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 20, 0),
            child: TextFont(
              text:
                  "No trusted payees yet. Add a detected payment to the same payee twice with the same category.",
              fontSize: 15,
              maxLines: 5,
              textAlign: TextAlign.center,
              textColor: getColor(context, "textLight"),
            ),
          ),
        for (TrustedPayee payee in list)
          SettingsContainerSwitch(
            key: ValueKey(payee.key),
            title: payee.name,
            description:
                (categoryNames[payee.categoryPk] ?? "Category deleted") +
                    (payee.off ? " · not added automatically" : ""),
            icon: Icons.storefront_rounded,
            initialValue: !payee.off,
            onSwitched: (value) async {
              await setPayeeOff(payee.key, !value);
              await load();
            },
          ),
      ],
    );
  }
}
