import 'package:budget/struct/hinglish.dart';
import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/pdfReportPage.dart';
import 'package:budget/struct/monthlySummary.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

// How a month went compared with the one before: the written summary (by
// the AI assistant if it's set up), the main numbers, and the categories.
class MonthlySummaryPage extends StatefulWidget {
  const MonthlySummaryPage({this.month, super.key});

  /// Defaults to the month that just ended
  final DateTime? month;

  @override
  State<MonthlySummaryPage> createState() => _MonthlySummaryPageState();
}

class _MonthlySummaryPageState extends State<MonthlySummaryPage> {
  late DateTime month = widget.month ??
      previousMonth(DateTime(DateTime.now().year, DateTime.now().month));
  MonthSummary? summary;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool refresh = false}) async {
    setState(() => loading = true);
    MonthSummary result = await monthSummary(month, refresh: refresh);
    if (!mounted) return;
    setState(() {
      summary = result;
      loading = false;
    });
  }

  void step(int months) {
    DateTime next = DateTime(month.year, month.month + months);
    DateTime current = DateTime(DateTime.now().year, DateTime.now().month);
    if (next.isAfter(current)) return;
    month = next;
    load();
  }

  Widget stat(String label, String value, {Color? color}) {
    return Expanded(
      child: Container(
        margin: const EdgeInsetsDirectional.symmetric(horizontal: 4),
        padding:
            const EdgeInsetsDirectional.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            TextFont(
                text: label, fontSize: 12.5, textColor: softTextColor(context)),
            SizedBox(height: 4),
            TextFont(
              text: value,
              fontSize: 17,
              fontWeight: FontWeight.bold,
              textColor: color,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    MonthStats? stats = summary?.stats;
    double? change = stats?.changePercent;
    bool isCurrentMonth = month.year == DateTime.now().year &&
        month.month == DateTime.now().month;
    return PageFramework(
      title: hing("Monthly summary"),
      dragDownToDismiss: true,
      listWidgets: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: () => step(-1),
              icon: Icon(Icons.chevron_left_rounded),
              tooltip: "Previous month",
            ),
            TextFont(
              text: monthName(month) + " " + month.year.toString(),
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
            IconButton(
              onPressed: isCurrentMonth ? null : () => step(1),
              icon: Icon(Icons.chevron_right_rounded),
              tooltip: "Next month",
            ),
          ],
        ),
        if (loading)
          Padding(
            padding: const EdgeInsetsDirectional.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (stats != null) ...[
          if (isCurrentMonth)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
              child: TextFont(
                text:
                    "This month isn't over yet: these are the numbers so far.",
                fontSize: 13,
                maxLines: 3,
                textAlign: TextAlign.center,
                textColor: softTextColor(context),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
            child: Row(
              children: [
                stat("Spent", formatSummaryMoney(stats.spent)),
                stat(
                  "vs " + monthName(previousMonth(month)).substring(0, 3),
                  change == null
                      ? "–"
                      : (change >= 0 ? "+" : "−") +
                          change.abs().round().toString() +
                          "%",
                  color: change == null
                      ? null
                      : change > 0
                          ? getColor(context, "expenseAmount")
                          : getColor(context, "incomeAmount"),
                ),
                stat(stats.saved >= 0 ? "Kept" : "Overspent",
                    formatSummaryMoney(stats.saved.abs()),
                    color: stats.saved >= 0
                        ? getColor(context, "incomeAmount")
                        : getColor(context, "expenseAmount")),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 6),
            padding: const EdgeInsetsDirectional.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      summary!.byAi
                          ? Icons.auto_awesome_rounded
                          : Icons.notes_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSecondaryContainer,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: TextFont(
                        text: summary!.byAi ? "Written by AI" : "Summary",
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        textColor:
                            Theme.of(context).colorScheme.onSecondaryContainer,
                      ),
                    ),
                    if (summary!.byAi || stats.count > 0)
                      InkWell(
                        onTap: () => load(refresh: true),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.all(4),
                          child: Icon(Icons.refresh_rounded,
                              size: 18,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSecondaryContainer),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 8),
                TextFont(
                  text: summary!.text,
                  fontSize: 15.5,
                  maxLines: 30,
                  textColor: Theme.of(context).colorScheme.onSecondaryContainer,
                ),
              ],
            ),
          ),
          if (stats.byCategory.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 6),
              child: TextFont(
                text: "Where it went",
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
          for (MapEntry<String, double> entry
              in stats.byCategory.entries.take(8))
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 4),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: TextFont(text: entry.key, fontSize: 14.5)),
                      TextFont(
                        text: formatSummaryMoney(entry.value),
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: stats.spent <= 0 ? 0 : entry.value / stats.spent,
                      minHeight: 6,
                      backgroundColor:
                          getColor(context, "lightDarkAccentHeavy"),
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(height: 10),
          SettingsContainer(
            title: "PDF report for " + monthName(month),
            description: "Save or share this month as a PDF",
            icon: Icons.picture_as_pdf_rounded,
            onTap: () => pushRoute(context, PdfReportPage(month: month)),
          ),
          SettingsContainerSwitch(
            title: hing("Monthly summary"),
            description:
                "A notification on the 1st, and a card on Home that week",
            icon: Icons.event_note_rounded,
            initialValue: monthlySummaryEnabled,
            onSwitched: (value) async {
              await updateSettings("monthlySummary", value,
                  updateGlobalState: false);
              await scheduleMonthlySummaryNotification();
            },
          ),
        ],
      ],
    );
  }
}
