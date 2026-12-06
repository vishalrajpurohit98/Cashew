import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/pages/aiAssistantPage.dart';
import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/aiAssistant/aiClient.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Search: a question like "how much on Zomato since Diwali?" offers an
// answer from the AI assistant (total and the matching transactions)
// instead of looking for that text. Nothing is sent until you ask.

final RegExp _questionStart = RegExp(
  r"^(how much|how many|what|when|which|where|who|show|list|total|compare|"
  r"did i|have i|am i|do i|kitna|kitne|kitni|kab|kahan|kaha|kya|kaunsa|"
  r"mera|mere|meri|top|biggest|largest|average)\b",
  caseSensitive: false,
);

/// Whether search text reads like a question rather than words to find
bool looksLikeQuestion(String text) {
  String t = text.trim();
  if (t.split(RegExp(r"\s+")).length < 3) return false;
  return t.endsWith("?") ||
      _questionStart.hasMatch(t) ||
      RegExp(r"\b(since|kitna|kitne|kharch|spent|spend)\b",
              caseSensitive: false)
          .hasMatch(t);
}

class AskInSearch extends StatefulWidget {
  const AskInSearch({required this.query, super.key});
  final String query;

  @override
  State<AskInSearch> createState() => AskInSearchState();
}

class AskInSearchState extends State<AskInSearch> {
  String? askedFor;
  bool asking = false;
  AiAnalyticsAnswer? answer;
  String? reply;
  String? error;

  @override
  void didUpdateWidget(covariant AskInSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && askedFor != widget.query)
      setState(() {
        answer = null;
        reply = null;
        error = null;
      });
  }

  /// Also called when Enter is pressed in the search box
  Future<void> ask() async {
    String question = widget.query.trim();
    if (!looksLikeQuestion(question) || asking) return;
    if (!AiSettings.isConfigured) {
      setState(() => error =
          "Set up the AI assistant first (More → AI Assistant), then ask again.");
      return;
    }
    setState(() {
      asking = true;
      askedFor = question;
      error = null;
      answer = null;
      reply = null;
    });
    try {
      AiTurnResult result = await askAiAssistant(
        message: question +
            "\n(Answer this as a question about my spending; don't add any transactions.)",
        history: [],
        allWallets: Provider.of<AllWallets>(context, listen: false),
      );
      if (!mounted) return;
      setState(() {
        answer = result.analytics;
        reply = result.message.trim().isEmpty ? null : result.message.trim();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = e is AiException ? e.message : e.toString());
    }
    if (mounted) setState(() => asking = false);
  }

  Widget card({required Widget child, Color? borderColor}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
            color: borderColor ?? getColor(context, "lightDarkAccentHeavy"),
            width: 1.2),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!looksLikeQuestion(widget.query)) return SizedBox.shrink();
    ColorScheme scheme = Theme.of(context).colorScheme;
    bool answered =
        askedFor == widget.query.trim() && (answer != null || reply != null);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
          getHorizontalPaddingConstrained(context) + 16,
          10,
          getHorizontalPaddingConstrained(context) + 16,
          6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!answered)
            Tappable(
              color: scheme.secondaryContainer,
              borderRadius: 18,
              onTap: ask,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 16, 13),
                child: Row(
                  children: [
                    asking
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2))
                        : Icon(Icons.auto_awesome_rounded,
                            size: 20, color: scheme.onSecondaryContainer),
                    SizedBox(width: 12),
                    Expanded(
                      child: TextFont(
                        text: asking
                            ? "Working it out…"
                            : "Ask: \"" + widget.query.trim() + "\"",
                        fontSize: 15,
                        maxLines: 3,
                        textColor: scheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 8),
              child: TextFont(
                text: error!,
                fontSize: 13.5,
                maxLines: 5,
                textColor: getColor(context, "warningOrange"),
              ),
            ),
          if (answered && reply != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8),
              child: TextFont(text: reply!, fontSize: 15, maxLines: 20),
            ),
          if (answered && answer != null)
            AiAnalyticsCard(answer: answer!, card: card),
        ],
      ),
    );
  }
}
