import 'package:budget/struct/hinglish.dart';
import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/paymentCapture/billParser.dart';
import 'package:budget/struct/paymentCapture/bills.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// Bills found in SMS, soonest first, with reminders before the due date.
IconData billIcon(BillKind kind) {
  switch (kind) {
    case BillKind.creditCard:
      return Icons.credit_card_rounded;
    case BillKind.electricity:
      return Icons.bolt_rounded;
    case BillKind.phone:
      return Icons.smartphone_rounded;
    case BillKind.broadband:
      return Icons.wifi_rounded;
    case BillKind.gas:
      return Icons.local_fire_department_rounded;
    case BillKind.water:
      return Icons.water_drop_rounded;
    case BillKind.insurance:
      return Icons.health_and_safety_rounded;
    case BillKind.loan:
      return Icons.account_balance_rounded;
    case BillKind.other:
      return Icons.receipt_rounded;
  }
}

String rupeesLabel(double amount) =>
    "₹" +
    (amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2));

String _date(DateTime d) {
  const months = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec"
  ];
  return d.day.toString() + " " + months[d.month - 1];
}

Color billDueColor(BuildContext context, DetectedBill bill) {
  int days = bill.dueDate.difference(DateTime.now()).inDays;
  if (bill.paid) return softTextColor(context);
  if (days < 0 || days <= 1) return getColor(context, "expenseAmount");
  if (days <= 3) return getColor(context, "unPaidUpcoming");
  return softTextColor(context);
}

class BillRow extends StatelessWidget {
  const BillRow({required this.bill, this.showActions = true, super.key});
  final DetectedBill bill;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 10),
      child: Container(
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(18),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: bill.paid
                    ? getColor(context, "lightDarkAccentHeavy")
                    : scheme.secondaryContainer,
              ),
              child: Icon(billIcon(bill.kind),
                  size: 20, color: scheme.onSecondaryContainer),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text: bill.name,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    maxLines: 1,
                  ),
                  TextFont(
                    text: (bill.paid ? "Paid · " : billDueLabel(bill) + " · ") +
                        _date(bill.dueDate) +
                        (bill.minimumDue != null && !bill.paid
                            ? " · min " + rupeesLabel(bill.minimumDue!)
                            : ""),
                    fontSize: 13,
                    maxLines: 2,
                    textColor: billDueColor(context, bill),
                  ),
                ],
              ),
            ),
            TextFont(
              text: rupeesLabel(bill.amount),
              fontSize: 16,
              fontWeight: FontWeight.bold,
              textColor: bill.paid ? softTextColor(context) : null,
            ),
            if (showActions)
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded,
                    size: 20, color: softTextColor(context)),
                onSelected: (value) async {
                  if (value == "paid") await setBillPaid(bill, true);
                  if (value == "unpaid") await setBillPaid(bill, false);
                  if (value == "remove") await removeBill(bill);
                },
                itemBuilder: (context) => [
                  if (!bill.paid)
                    PopupMenuItem(value: "paid", child: Text("Mark as paid")),
                  if (bill.paid)
                    PopupMenuItem(
                        value: "unpaid", child: Text("Mark as not paid")),
                  PopupMenuItem(value: "remove", child: Text("Remove")),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class BillsPage extends StatefulWidget {
  const BillsPage({super.key});

  @override
  State<BillsPage> createState() => _BillsPageState();
}

class _BillsPageState extends State<BillsPage> {
  bool scanning = false;

  @override
  void initState() {
    super.initState();
    loadBills();
  }

  Future<void> lookInSms() async {
    setState(() => scanning = true);
    int added = await scanInboxForBills(days: 60);
    if (!mounted) return;
    setState(() => scanning = false);
    openSnackbar(SnackbarMessage(
      title: added == 0
          ? "No new bills found"
          : added.toString() + (added == 1 ? " bill found" : " bills found"),
      description: hing("Looked through the last 60 days of SMS"),
      icon: Icons.receipt_long_rounded,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "Bills",
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 12),
          child: TextFont(
            text:
                "Bills found in your SMS: credit card statements, electricity, phone, broadband, gas, insurance and EMIs. You're reminded 3 days before and on the due date. A bill is marked paid when its payment is detected.",
            fontSize: 13.5,
            maxLines: 6,
            textColor: getColor(context, "textLight"),
          ),
        ),
        ValueListenableBuilder<List<DetectedBill>>(
          valueListenable: billsNotifier,
          builder: (context, bills, _) {
            List<DetectedBill> upcoming = upcomingBills();
            List<DetectedBill> paid = bills.where((b) => b.paid).toList()
              ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (upcoming.isEmpty)
                  Padding(
                    padding: const EdgeInsetsDirectional.all(24),
                    child: Center(
                      child: TextFont(
                        text: hing("No bills waiting to be paid"),
                        fontSize: 16,
                        textColor: softTextColor(context),
                      ),
                    ),
                  ),
                for (DetectedBill bill in upcoming) BillRow(bill: bill),
                if (paid.isNotEmpty)
                  Padding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 8),
                    child: TextFont(
                      text: "Paid",
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      textColor: softTextColor(context),
                    ),
                  ),
                for (DetectedBill bill in paid.take(6)) BillRow(bill: bill),
              ],
            );
          },
        ),
        if (!kIsWeb && captureSmsEnabled)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 4),
            child: Button(
              label: scanning ? "Looking…" : "Look for bills in recent SMS",
              icon: Icons.manage_search_rounded,
              expandedLayout: true,
              onTap: scanning ? () {} : lookInSms,
            ),
          ),
        if (!captureSmsEnabled)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 20, 4),
            child: TextFont(
              text:
                  "Turn on bank SMS in Auto-capture payments so Kharcha can find bills.",
              fontSize: 13.5,
              maxLines: 3,
              textColor: getColor(context, "textLight"),
            ),
          ),
        SettingsContainerSwitch(
          title: hing("Bill reminders"),
          description: hing("3 days before and on the due date, at 9 am"),
          icon: Icons.notifications_active_rounded,
          initialValue: billRemindersEnabled,
          onSwitched: (value) async {
            await updateSettings("billReminders", value,
                updateGlobalState: false);
            await scheduleBillReminders();
          },
        ),
      ],
    );
  }
}

/// Home: bills due in the next 10 days (hidden when there are none)
class HomePageBills extends StatelessWidget {
  const HomePageBills({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<DetectedBill>>(
      valueListenable: billsNotifier,
      builder: (context, _, __) {
        DateTime soon = DateTime.now().add(Duration(days: 10));
        List<DetectedBill> due = upcomingBills()
            .where((b) => b.dueDate.isBefore(soon))
            .take(3)
            .toList();
        if (due.isEmpty) return SizedBox.shrink();
        return Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 13),
          child: Tappable(
            color: Colors.transparent,
            onTap: () => pushRoute(context, BillsPage()),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(22, 0, 22, 8),
                  child: TextFont(
                    text: hing("Bills due"),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (DetectedBill bill in due)
                  BillRow(bill: bill, showActions: false),
              ],
            ),
          ),
        );
      },
    );
  }
}
