import 'package:budget/struct/hinglish.dart';
import 'package:budget/colors.dart';
import 'package:budget/struct/monthlySummary.dart';
import 'package:budget/struct/pdfReport.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/saveFile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// Settings > Money tools > PDF report: a month or a year as a PDF to save
// or share (spending by category, over time, tax saver, transactions).
class PdfReportPage extends StatefulWidget {
  const PdfReportPage({this.month, super.key});

  /// Start on this month (from the monthly summary)
  final DateTime? month;

  @override
  State<PdfReportPage> createState() => _PdfReportPageState();
}

class _PdfReportPageState extends State<PdfReportPage> {
  late bool byYear = false;
  late DateTime month = widget.month ??
      previousMonth(DateTime(DateTime.now().year, DateTime.now().month));
  late int year = DateTime.now().year;
  bool includeTransactions = true;
  bool working = false;

  String get label =>
      byYear ? year.toString() : monthName(month) + " " + month.year.toString();

  void step(int by) {
    setState(() {
      if (byYear) {
        if (year + by <= DateTime.now().year) year += by;
      } else {
        DateTime next = DateTime(month.year, month.month + by);
        if (!next.isAfter(DateTime(DateTime.now().year, DateTime.now().month)))
          month = next;
      }
    });
  }

  Future<void> create(BuildContext boxContext, {required bool share}) async {
    if (working) return;
    setState(() => working = true);
    try {
      ReportData data = byYear
          ? await loadReport(year: year)
          : await loadReport(month: month);
      List<int> bytes =
          await buildReportPdf(data, includeTransactions: includeTransactions);
      String fileName = "Kharcha-report-" +
          (byYear ? year.toString() : monthKey(month)) +
          ".pdf";
      await saveFile(
        boxContext: boxContext,
        dataStore: bytes,
        dataString: null,
        fileName: fileName,
        successMessage: "Report saved",
        errorMessage: "Couldn't save the report",
        shareFile: share,
      );
    } catch (e) {
      print("PDF report: " + e.toString());
    }
    if (mounted) setState(() => working = false);
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: hing("PDF report"),
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 12),
          child: TextFont(
            text:
                "A tidy report to keep or share: totals, spending by category and over time, tax-saver progress for the financial year, your biggest expenses and, if you like, every transaction.",
            fontSize: 13.5,
            maxLines: 6,
            textColor: getColor(context, "textLight"),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text("Month")),
              ButtonSegment(value: true, label: Text("Year")),
            ],
            selected: {byYear},
            onSelectionChanged: (value) => setState(() => byYear = value.first),
          ),
        ),
        SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
                onPressed: () => step(-1),
                icon: Icon(Icons.chevron_left_rounded)),
            TextFont(text: label, fontSize: 19, fontWeight: FontWeight.bold),
            IconButton(
                onPressed: () => step(1),
                icon: Icon(Icons.chevron_right_rounded)),
          ],
        ),
        SettingsContainerSwitch(
          title: hing("Include every transaction"),
          description: hing("A full list at the end of the report"),
          icon: Icons.list_alt_rounded,
          initialValue: includeTransactions,
          onSwitched: (value) => includeTransactions = value,
        ),
        SizedBox(height: 8),
        Builder(builder: (boxContext) {
          return Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Button(
                    label: working
                        ? "Making it…"
                        : kIsWeb
                            ? "Download PDF"
                            : "Save PDF",
                    icon: Icons.picture_as_pdf_rounded,
                    expandedLayout: true,
                    onTap: () => create(boxContext, share: false),
                  ),
                ),
                if (!kIsWeb) SizedBox(width: 10),
                if (!kIsWeb)
                  Expanded(
                    child: Button(
                      label: "Share",
                      icon: Icons.share_rounded,
                      expandedLayout: true,
                      onTap: () => create(boxContext, share: true),
                    ),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
