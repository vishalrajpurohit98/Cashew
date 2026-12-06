import 'package:budget/struct/hinglish.dart';
import 'package:budget/pages/creditDebtTransactionsPage.dart';
import 'package:budget/pages/objectivesListPage.dart';
import 'package:budget/pages/subscriptionsPage.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';

// Two related pages shown as one, with a switch at the top of each.
// Each page keeps its own title bar, add button and settings.

class SwitchablePages extends StatefulWidget {
  const SwitchablePages({
    required this.labels,
    required this.icons,
    required this.pages,
    this.initialIndex = 0,
    super.key,
  });
  final List<String> labels;
  final List<IconData> icons;
  final List<Widget Function(Widget header)> pages;
  final int initialIndex;

  @override
  State<SwitchablePages> createState() => _SwitchablePagesState();
}

class _SwitchablePagesState extends State<SwitchablePages> {
  late int index = widget.initialIndex;

  Widget header() {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 10),
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [
          for (int i = 0; i < widget.labels.length; i++)
            ButtonSegment(
              value: i,
              label: Text(widget.labels[i]),
              icon: Icon(widget.icons[i], size: 18),
            ),
        ],
        selected: {index},
        onSelectionChanged: (value) => setState(() => index = value.first),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: appStateSettings["batterySaver"] == true
          ? Duration.zero
          : Duration(milliseconds: 200),
      child: KeyedSubtree(
        key: ValueKey(index),
        child: widget.pages[index](header()),
      ),
    );
  }
}

/// Subscriptions and other repeating payments, plus scheduled ones
class RecurringPage extends StatelessWidget {
  const RecurringPage({this.initialIndex = 0, super.key});
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return SwitchablePages(
      initialIndex: initialIndex,
      labels: ["Repeating", "Scheduled"],
      icons: [Icons.autorenew_rounded, Icons.event_rounded],
      pages: [
        (header) => SubscriptionsPage(header: header, title: hing("Recurring")),
        (header) => UpcomingOverdueTransactions(
              overdueTransactions: null,
              header: header,
              title: hing("Recurring"),
            ),
      ],
    );
  }
}

/// Savings goals and money lent or borrowed
class GoalsAndLoansPage extends StatelessWidget {
  const GoalsAndLoansPage({this.initialIndex = 0, super.key});
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return SwitchablePages(
      initialIndex: initialIndex,
      labels: ["Goals", "Loans"],
      icons: [Icons.savings_rounded, Icons.handshake_rounded],
      pages: [
        (header) => ObjectivesListPage(
              backButton: true,
              header: header,
              title: hing("Goals & loans"),
            ),
        (header) => CreditDebtTransactions(
              isCredit: null,
              header: header,
              title: hing("Goals & loans"),
            ),
      ],
    );
  }
}
