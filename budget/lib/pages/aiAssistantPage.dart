import 'dart:async';
import 'dart:math';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/aiAssistantSettingsPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/aiAssistant/aiVoice.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Chat with the AI assistant: add transactions by typing or speaking, and ask
// about your spending. Nothing is saved until you confirm it.

enum _EntryKind { user, assistant, error, draft, analytics }

class _ChatEntry {
  _ChatEntry.user(this.text)
      : kind = _EntryKind.user,
        draft = null,
        analytics = null;
  _ChatEntry.assistant(this.text)
      : kind = _EntryKind.assistant,
        draft = null,
        analytics = null;
  _ChatEntry.error(this.text)
      : kind = _EntryKind.error,
        draft = null,
        analytics = null;
  _ChatEntry.draft(AiResolvedTransaction this.draft)
      : kind = _EntryKind.draft,
        text = "",
        analytics = null;
  _ChatEntry.analytics(AiAnalyticsAnswer this.analytics)
      : kind = _EntryKind.analytics,
        text = "",
        draft = null;

  final _EntryKind kind;
  final String text;
  final AiResolvedTransaction? draft;
  final AiAnalyticsAnswer? analytics;
}

const List<String> _addSuggestions = [
  "Spent 300 at Zomato",
  "Uber 150 and chai 20",
  "Kal petrol 1200",
];
const List<String> _askSuggestions = [
  "Show my monthly analysis",
  "How much did I spend on food this month?",
  "What was my biggest spend?",
];

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage(
      {this.startListening = false, this.initialMessage, super.key});

  /// Start voice input straight away (home screen widget or shortcut)
  final bool startListening;

  /// A question to send as soon as the page opens (Ask AI on a transaction)
  final String? initialMessage;

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _inputFocus = FocusNode();
  final List<_ChatEntry> _entries = [];
  final List<AiChatMessage> _history = [];
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: Duration(milliseconds: 1100));
  bool _thinking = false;
  bool _listening = false;
  bool _voiceBusy = false;
  String _heard = "";
  // A microphone problem, shown once above the message box (not in the chat)
  String? _voiceHint;

  IconData _icon(IconData outlined, IconData rounded) =>
      appStateSettings["outlinedIcons"] ? outlined : rounded;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    if (widget.startListening) {
      Future.delayed(Duration(milliseconds: 500), () {
        if (mounted && AiSettings.isConfigured) _listen();
      });
    }
    if (widget.initialMessage != null) {
      Future.delayed(Duration(milliseconds: 350), () {
        if (mounted) _send(widget.initialMessage!);
      });
    }
  }

  @override
  void dispose() {
    AiVoice.stopListening();
    AiVoice.stopSpeaking();
    _pulse.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    Future.delayed(Duration(milliseconds: 80), () {
      if (_scroll.hasClients)
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    });
  }

  void _add(_ChatEntry entry) {
    if (!mounted) return;
    setState(() {
      _entries.add(entry);
    });
    _scrollToEnd();
  }

  String _money(AiResolvedTransaction item) => convertToMoney(
        Provider.of<AllWallets>(context, listen: false),
        item.draft.amount,
        currencyKey: item.wallet?.currency,
        decimals: item.wallet?.decimals,
      );

  // ---------------------------------------------------------------------------
  // Conversation
  // ---------------------------------------------------------------------------

  Future<void> _send(String text, {bool fromVoice = false}) async {
    text = text.trim();
    if (text == "" || _thinking) return;
    if (_voiceHint != null) setState(() => _voiceHint = null);
    if (!AiSettings.isConfigured) {
      _add(_ChatEntry.error(
          "Set up the assistant first: tap the settings icon, choose a provider, add your API key and pick a model."));
      return;
    }
    _input.clear();
    _add(_ChatEntry.user(text));
    setState(() => _thinking = true);
    _scrollToEnd();

    try {
      AiTurnResult result = await askAiAssistant(
        message: text,
        history: _history.length > 8
            ? _history.sublist(_history.length - 8)
            : List.of(_history),
        allWallets: Provider.of<AllWallets>(context, listen: false),
      );
      String message = result.message;
      if (message == "" && result.transactions.isNotEmpty)
        message = result.transactions.length == 1
            ? "Shall I add this?"
            : "Shall I add these?";
      _history.add(AiChatMessage("user", text));
      _history.add(AiChatMessage("assistant", message));
      if (!mounted) return;
      setState(() => _thinking = false);
      if (message != "") _add(_ChatEntry.assistant(message));
      for (AiResolvedTransaction item in result.transactions) {
        _add(_ChatEntry.draft(item));
      }
      if (result.analytics != null)
        _add(_ChatEntry.analytics(result.analytics!));

      if (fromVoice && AiSettings.speakReplies) {
        if (result.transactions.isNotEmpty) {
          await _confirmByVoice(result.transactions);
        } else if (result.analytics != null) {
          await AiVoice.speak(_spokenAnswer(result.analytics!.result));
        } else {
          await AiVoice.speak(message);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _thinking = false);
      _add(_ChatEntry.error(e.toString()));
      if (fromVoice && AiSettings.speakReplies)
        await AiVoice.speak("Sorry, something went wrong.");
    }
  }

  String _spokenAnswer(AnalyticsResult result) {
    if (result.isEmpty) return "I couldn't find any payments for that.";
    String label = result.headlineLabel.split(" · ").first;
    String spoken = label + ": " + result.headline + ".";
    if (result.insights.isNotEmpty) spoken += " " + result.insights.first;
    return spoken;
  }

  String _spokenQuestion(AiResolvedTransaction item) {
    String where = item.category == null ? "" : " under " + item.category!.name;
    return "Add " +
        (item.draft.isIncome ? "income of " : "") +
        _money(item) +
        (item.draft.title == "" ? "" : " for " + item.draft.title) +
        where +
        "? Say yes or no.";
  }

  Future<String?> _hear({required Duration listenFor}) async {
    setState(() {
      _listening = true;
      _heard = "";
    });
    _pulse.repeat(reverse: true);
    try {
      return await AiVoice.listenOnce(
        listenFor: listenFor,
        // A short answer (yes/no) needs less waiting than a sentence
        pauseFor: listenFor <= Duration(seconds: 10)
            ? Duration(milliseconds: 2500)
            : Duration(seconds: 4),
        onPartial: (words) {
          if (mounted) setState(() => _heard = words);
        },
      );
    } finally {
      _pulse.stop();
      if (mounted)
        setState(() {
          _listening = false;
          _heard = "";
        });
    }
  }

  // Reads each new entry back and listens for an answer
  Future<void> _confirmByVoice(List<AiResolvedTransaction> items) async {
    setState(() => _voiceBusy = true);
    try {
      for (AiResolvedTransaction item in items) {
        if (!mounted || !item.isPending) continue;

        if (item.needsCategoryChoice) {
          if (item.options.isEmpty) {
            await AiVoice.speak("Which category is " +
                item.draft.title +
                "? Please choose it on the screen.");
            break;
          }
          List<String> names = item.options.map((c) => c.name).toList();
          await AiVoice.speak("Is " +
              item.draft.title +
              " " +
              (names.length == 2
                  ? names[0] + " or " + names[1]
                  : names.sublist(0, names.length - 1).join(", ") +
                      ", or " +
                      names.last) +
              "?");
          String heard = (await _hear(listenFor: Duration(seconds: 7)) ?? "")
              .toLowerCase();
          TransactionCategory? picked = item.options
              .where((c) => heard.contains(c.name.toLowerCase()))
              .firstOrNull;
          if (picked == null) {
            await AiVoice.speak("Please tap the category on the screen.");
            break;
          }
          setState(() {
            item.category = picked;
            item.subcategory = null;
            item.options = [];
          });
        }

        if (!item.canAdd || !item.isPending) continue;
        await AiVoice.speak(_spokenQuestion(item));
        if (!mounted || !item.isPending) continue;
        String? answer = await _hear(listenFor: Duration(seconds: 7));
        if (!mounted || !item.isPending) continue;
        bool? yes = understandYesNo(answer ?? "");
        if (yes == true) {
          if (await _confirm(item)) await AiVoice.speak("Added.");
        } else if (yes == false) {
          _cancel(item);
          await AiVoice.speak("Okay, cancelled.");
        } else {
          await AiVoice.speak(
              "I didn't catch that. Tap Add or Cancel on the screen.");
          break;
        }
      }
    } catch (e) {
      _add(_ChatEntry.error(e.toString()));
    }
    if (mounted) setState(() => _voiceBusy = false);
  }

  Future<void> _listen() async {
    if (_thinking) return;
    if (_listening) {
      await AiVoice.stopListening();
      return;
    }
    if (!AiSettings.isConfigured) {
      _add(_ChatEntry.error(
          "Set up the assistant first: tap the settings icon at the top."));
      return;
    }
    setState(() => _voiceHint = null);
    String? heard;
    try {
      heard = await _hear(listenFor: Duration(seconds: 60));
    } catch (e) {
      if (mounted) setState(() => _voiceHint = e.toString());
      return;
    }
    if (!mounted) return;
    if (heard != null && heard.trim() != "") {
      await _send(heard, fromVoice: true);
    } else {
      setState(() => _voiceHint =
          "I didn't hear anything. Tap the mic and speak, or type instead.");
    }
  }

  Future<bool> _confirm(AiResolvedTransaction item) async {
    if (!item.isPending || !item.canAdd) return false;
    setState(() => item.status = AiDraftStatus.adding);
    try {
      item.added = await addAiTransaction(item);
      setState(() => item.status = AiDraftStatus.added);
      return true;
    } catch (e) {
      setState(() => item.status = AiDraftStatus.pending);
      _add(_ChatEntry.error(e.toString()));
      return false;
    }
  }

  void _cancel(AiResolvedTransaction item) =>
      setState(() => item.status = AiDraftStatus.cancelled);

  Future<void> _undo(AiResolvedTransaction item) async {
    await undoAiTransaction(item);
    setState(() {
      item.added = null;
      item.status = AiDraftStatus.pending;
    });
  }

  Future<void> _edit(AiResolvedTransaction item) async {
    AiVoice.stopSpeaking();
    setState(() => item.status = AiDraftStatus.edited);
    await pushRoute(
      context,
      AddTransactionPage(
        routesToPopAfterDelete: RoutesToPopAfterDelete.None,
        selectedAmount: item.draft.amount,
        selectedIncome: item.draft.isIncome,
        selectedTitle: item.draft.title,
        selectedCategory: item.category,
        selectedSubCategory: item.subcategory,
        selectedWallet: item.wallet,
        selectedDate: item.date,
        selectedNotes: item.draft.note,
        startInitialAddTransactionSequence: false,
      ),
    );
  }

  Future<void> _pickCategory(AiResolvedTransaction item,
      {TransactionCategory? main}) async {
    _CategoryChoice? choice = await openBottomSheet(
      context,
      PopupFramework(
        title: main == null ? "Choose a category" : main.name,
        subtitle: item.draft.title,
        child: _CategoryPicker(income: item.draft.isIncome, startWith: main),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      item.category = choice.category;
      item.subcategory = choice.subcategory;
      item.options = [];
    });
  }

  Future<void> _pickAccount(AiResolvedTransaction item) async {
    TransactionWallet? wallet = await selectWalletPopup(
      context,
      selectedWallet: item.wallet,
      allowEditWallet: false,
    );
    if (wallet != null && mounted) setState(() => item.wallet = wallet);
  }

  void _newChat() {
    AiVoice.stopSpeaking();
    setState(() {
      _entries.clear();
      _history.clear();
    });
  }

  // ---------------------------------------------------------------------------
  // Building blocks
  // ---------------------------------------------------------------------------

  Widget _avatar({double size = 30}) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.tertiary],
        ),
      ),
      child: Icon(Icons.auto_awesome_rounded,
          color: scheme.onPrimary, size: size * 0.55),
    );
  }

  Widget _assistantRow(Widget child) {
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
            child: _avatar(),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }

  Widget _bubble(_ChatEntry entry) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    if (entry.kind == _EntryKind.user) {
      return Padding(
        padding:
            const EdgeInsetsDirectional.only(top: 10, bottom: 4, start: 48),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 15, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadiusDirectional.only(
                topStart: Radius.circular(20),
                topEnd: Radius.circular(20),
                bottomStart: Radius.circular(20),
                bottomEnd: Radius.circular(6),
              ),
            ),
            child: TextFont(
              text: entry.text,
              fontSize: 15.5,
              maxLines: 30,
              textColor: scheme.onPrimary,
            ),
          ),
        ),
      );
    }
    bool error = entry.kind == _EntryKind.error;
    return _assistantRow(
      Container(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: error
              ? getColor(context, "expenseAmount").withOpacity(0.1)
              : getColor(context, "lightDarkAccent"),
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(6),
            topEnd: Radius.circular(20),
            bottomStart: Radius.circular(20),
            bottomEnd: Radius.circular(20),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (error)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8, top: 1),
                child: Icon(
                    _icon(Icons.error_outline_outlined,
                        Icons.error_outline_rounded),
                    size: 18,
                    color: getColor(context, "expenseAmount")),
              ),
            Flexible(
              child: TextFont(
                text: entry.text,
                fontSize: 15.5,
                maxLines: 30,
                textColor: error ? getColor(context, "expenseAmount") : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child, Color? borderColor}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
            color: borderColor ?? getColor(context, "lightDarkAccentHeavy"),
            width: 1.2),
        boxShadow: boxShadowCheck(boxShadowGeneral(context)),
      ),
      child: child,
    );
  }

  Widget _chip({
    required String label,
    IconData? icon,
    Widget? leading,
    VoidCallback? onTap,
    bool selected = false,
    bool warning = false,
  }) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    Color background = warning
        ? getColor(context, "warningOrange").withOpacity(0.15)
        : selected
            ? scheme.secondaryContainer
            : getColor(context, "lightDarkAccent");
    Color? foreground = warning
        ? getColor(context, "warningOrange")
        : selected
            ? scheme.onSecondaryContainer
            : null;
    return Tappable(
      color: background,
      borderRadius: 30,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
            start: leading != null ? 5 : 11, end: 12, top: 6, bottom: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading, SizedBox(width: 6)],
            if (icon != null && leading == null) ...[
              Icon(icon, size: 16, color: foreground ?? _soft(context)),
              SizedBox(width: 6),
            ],
            Flexible(
              child: TextFont(
                text: label,
                fontSize: 14,
                maxLines: 1,
                textColor: foreground,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            if (onTap != null && !selected) ...[
              SizedBox(width: 2),
              Icon(Icons.expand_more_rounded,
                  size: 16, color: foreground ?? _soft(context)),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Draft transaction card
  // ---------------------------------------------------------------------------

  Widget _draftCard(AiResolvedTransaction item) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    AiDraftTransaction draft = item.draft;
    Color amountColor = draft.isIncome
        ? getColor(context, "incomeAmount")
        : getColor(context, "expenseAmount");
    DateTime today = DateTime.now();
    bool isToday = item.date.year == today.year &&
        item.date.month == today.month &&
        item.date.day == today.day;
    bool pending = item.status == AiDraftStatus.pending;

    Widget header = Row(
      children: [
        item.category == null
            ? Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: getColor(context, "warningOrange").withOpacity(0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.help_outline_rounded,
                    color: getColor(context, "warningOrange")),
              )
            : CategoryIcon(
                categoryPk: item.category!.categoryPk,
                category: item.category,
                size: 26,
                sizePadding: 18,
                borderRadius: 14,
                margin: EdgeInsetsDirectional.zero,
                canEditByLongPress: false,
              ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFont(
                text: draft.title == "" ? "(no title)" : draft.title,
                fontSize: 17,
                fontWeight: FontWeight.bold,
                maxLines: 1,
              ),
              SizedBox(height: 2),
              TextFont(
                text: (draft.isIncome ? "Income" : "Expense") +
                    " · " +
                    (isToday
                        ? "Today"
                        : getWordedDateShort(item.date,
                            includeYear: item.date.year != today.year)),
                fontSize: 13,
                textColor: _soft(context),
              ),
            ],
          ),
        ),
        SizedBox(width: 8),
        TextFont(
          text: (draft.isIncome ? "+" : "−") + _money(item),
          fontSize: 19,
          fontWeight: FontWeight.bold,
          textColor: amountColor,
        ),
      ],
    );

    List<Widget> chooser = [];
    if (pending && item.needsCategoryChoice) {
      chooser = [
        SizedBox(height: 14),
        TextFont(
          text: item.options.isEmpty
              ? "Which category should this go in?"
              : "Which category is it?",
          fontSize: 14,
          fontWeight: FontWeight.bold,
        ),
        SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (TransactionCategory option in item.options)
              _chip(
                label: option.name,
                leading: CategoryIcon(
                  categoryPk: option.categoryPk,
                  category: option,
                  size: 14,
                  sizePadding: 8,
                  borderRadius: 20,
                  margin: EdgeInsetsDirectional.zero,
                  canEditByLongPress: false,
                ),
                onTap: () => setState(() {
                  item.category = option;
                  item.subcategory = null;
                  item.options = [];
                }),
                selected: true,
              ),
            _chip(
              label: item.options.isEmpty ? "Choose category" : "Other…",
              icon: _icon(Icons.category_outlined, Icons.category_rounded),
              warning: item.options.isEmpty,
              onTap: () => _pickCategory(item),
            ),
          ],
        ),
      ];
    }

    Widget details = Padding(
      padding: const EdgeInsetsDirectional.only(top: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (item.category != null)
            _chip(
              label: item.categoryLabel,
              icon: _icon(Icons.category_outlined, Icons.category_rounded),
              onTap: pending ? () => _pickCategory(item) : null,
            ),
          _chip(
            label: item.wallet?.name ?? "No account",
            icon: _icon(Icons.account_balance_wallet_outlined,
                Icons.account_balance_wallet_rounded),
            onTap: pending ? () => _pickAccount(item) : null,
          ),
          if ((draft.note ?? "") != "")
            _chip(
                label: draft.note!,
                icon: _icon(Icons.notes_outlined, Icons.notes_rounded)),
        ],
      ),
    );

    Widget actions;
    switch (item.status) {
      case AiDraftStatus.pending:
        actions = Row(
          children: [
            Expanded(
              flex: 3,
              child: Button(
                label: "Add",
                icon: _icon(Icons.check_outlined, Icons.check_rounded),
                expandedLayout: true,
                disabled: !item.canAdd,
                color: scheme.primary,
                textColor: scheme.onPrimary,
                onTap: () {
                  AiVoice.stopSpeaking();
                  AiVoice.stopListening();
                  _confirm(item);
                },
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Button(
                label: "Edit",
                expandedLayout: true,
                color: scheme.secondaryContainer,
                textColor: scheme.onSecondaryContainer,
                onTap: () => _edit(item),
              ),
            ),
            SizedBox(width: 4),
            Tappable(
              borderRadius: 14,
              color: Colors.transparent,
              onTap: () {
                AiVoice.stopSpeaking();
                AiVoice.stopListening();
                _cancel(item);
              },
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12, vertical: 12),
                child: TextFont(
                  text: "Cancel",
                  fontSize: 15,
                  textColor: _soft(context),
                ),
              ),
            ),
          ],
        );
        break;
      case AiDraftStatus.adding:
        actions = Center(
          child: SizedBox(
              height: 26,
              width: 26,
              child: CircularProgressIndicator(strokeWidth: 3)),
        );
        break;
      case AiDraftStatus.added:
        actions = _statusRow(
          icon: Icons.check_circle_rounded,
          color: getColor(context, "incomeAmount"),
          text: "Added",
          action: TextButton(onPressed: () => _undo(item), child: Text("Undo")),
        );
        break;
      case AiDraftStatus.cancelled:
        actions = _statusRow(
          icon: Icons.do_not_disturb_on_outlined,
          color: _soft(context),
          text: "Cancelled",
          action: TextButton(
              onPressed: () =>
                  setState(() => item.status = AiDraftStatus.pending),
              child: Text("Restore")),
        );
        break;
      case AiDraftStatus.edited:
        actions = _statusRow(
          icon: Icons.edit_note_rounded,
          color: _soft(context),
          text: "Opened in the editor. Save it there to add it.",
        );
        break;
    }

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 38, top: 4, bottom: 6),
      child: Opacity(
        opacity: item.status == AiDraftStatus.cancelled ? 0.6 : 1,
        child: _card(
          borderColor: pending
              ? (item.needsCategoryChoice
                  ? getColor(context, "warningOrange").withOpacity(0.6)
                  : scheme.primary.withOpacity(0.45))
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              ...chooser,
              details,
              SizedBox(height: 14),
              actions,
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusRow(
      {required IconData icon,
      required Color color,
      required String text,
      Widget? action}) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        SizedBox(width: 8),
        Expanded(
          child: TextFont(
            text: text,
            fontSize: 15,
            maxLines: 2,
            fontWeight: FontWeight.bold,
            textColor: color == _soft(context) ? color : null,
          ),
        ),
        if (action != null) action,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Answer card for questions
  // ---------------------------------------------------------------------------

  Widget _analyticsCard(AiAnalyticsAnswer answer) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 38, top: 4, bottom: 6),
      child: AiAnalyticsCard(
        answer: answer,
        card: _card,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Welcome, thinking, listening, input
  // ---------------------------------------------------------------------------

  Widget _welcome() {
    Widget suggestion(String text, IconData icon) => Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 8),
          child: Tappable(
            color: getColor(context, "lightDarkAccent"),
            borderRadius: 16,
            onTap: () => _send(text),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(icon,
                      size: 19, color: Theme.of(context).colorScheme.primary),
                  SizedBox(width: 12),
                  Expanded(
                      child: TextFont(text: text, fontSize: 15, maxLines: 2)),
                  Icon(Icons.north_east_rounded,
                      size: 16, color: _soft(context)),
                ],
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: _avatar(size: 64)),
          SizedBox(height: 16),
          Center(
            child: TextFont(
              text: "How can I help?",
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 6),
          Center(
            child: TextFont(
              text:
                  "Add expenses by typing or speaking, or ask about your spending. I always check with you before saving anything.",
              fontSize: 14.5,
              maxLines: 4,
              textAlign: TextAlign.center,
              textColor: _soft(context),
            ),
          ),
          SizedBox(height: 22),
          TextFont(
              text: "Add a payment",
              fontSize: 13,
              fontWeight: FontWeight.bold,
              textColor: _soft(context)),
          SizedBox(height: 8),
          for (String text in _addSuggestions)
            suggestion(
                text, _icon(Icons.add_card_outlined, Icons.add_card_rounded)),
          SizedBox(height: 10),
          TextFont(
              text: "Ask about your money",
              fontSize: 13,
              fontWeight: FontWeight.bold,
              textColor: _soft(context)),
          SizedBox(height: 8),
          for (String text in _askSuggestions)
            suggestion(
                text, _icon(Icons.insights_outlined, Icons.insights_rounded)),
        ],
      ),
    );
  }

  Widget _thinkingRow() {
    return _assistantRow(
      Container(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccent"),
          borderRadius: BorderRadius.circular(20),
        ),
        child: _TypingDots(color: _soft(context)),
      ),
    );
  }

  Widget _listeningPanel() {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: _listen,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              double t = _pulse.value;
              return Container(
                width: 92,
                height: 92,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary.withOpacity(0.10 + 0.10 * t),
                ),
                child: Container(
                  width: 64 + 8 * t,
                  height: 64 + 8 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                  ),
                  child: Icon(Icons.mic_rounded,
                      color: scheme.onPrimary, size: 30),
                ),
              );
            },
          ),
        ),
        SizedBox(height: 10),
        TextFont(
          text: _heard == "" ? "Listening… speak now" : _heard,
          fontSize: _heard == "" ? 15 : 17,
          maxLines: 3,
          textAlign: TextAlign.center,
          textColor: _heard == "" ? _soft(context) : null,
          fontWeight: _heard == "" ? FontWeight.normal : FontWeight.bold,
        ),
        SizedBox(height: 6),
        TextButton.icon(
          onPressed: _listen,
          icon: Icon(Icons.stop_circle_outlined),
          label: Text("Stop"),
        ),
      ],
    );
  }

  Widget _voiceHintBar() {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 0),
      child: Material(
        color: scheme.errorContainer.withOpacity(0.55),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 4, 6),
          child: Row(
            children: [
              Icon(Icons.mic_off_rounded,
                  size: 18, color: scheme.onErrorContainer),
              SizedBox(width: 10),
              Expanded(
                child: TextFont(
                  text: _voiceHint ?? "",
                  fontSize: 13.5,
                  maxLines: 3,
                  textColor: scheme.onErrorContainer,
                ),
              ),
              TextButton(
                onPressed: _listen,
                child: Text("Try again"),
              ),
              IconButton(
                tooltip: "Dismiss",
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded,
                    size: 18, color: scheme.onErrorContainer),
                onPressed: () => setState(() => _voiceHint = null),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const List<(String, IconData, String?)> _quickAsks = [
    ("This month", Icons.insights_rounded, "Show my monthly analysis"),
    (
      "Biggest spend",
      Icons.trending_up_rounded,
      "What was my biggest spend this month?"
    ),
    (
      "Food spend",
      Icons.restaurant_rounded,
      "How much did I spend on food this month?"
    ),
    ("Last month", Icons.history_rounded, "Show my analysis for last month"),
    ("Add expense", Icons.add_card_rounded, null),
  ];

  Widget _quickRow() {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 2),
        children: [
          for (var (label, icon, prompt) in _quickAsks)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Tappable(
                color: scheme.secondaryContainer.withOpacity(
                    Theme.of(context).brightness == Brightness.dark
                        ? 0.55
                        : 0.7),
                borderRadius: 100,
                onTap: _thinking
                    ? null
                    : () {
                        if (prompt != null) {
                          _send(prompt);
                        } else {
                          _input.text = "Spent ";
                          _input.selection = TextSelection.collapsed(
                              offset: _input.text.length);
                          _inputFocus.requestFocus();
                        }
                      },
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: scheme.onSecondaryContainer),
                      SizedBox(width: 6),
                      TextFont(
                        text: label,
                        fontSize: 13.5,
                        textColor: scheme.onSecondaryContainer,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _inputBar() {
    ColorScheme scheme = Theme.of(context).colorScheme;
    bool hasText = _input.text.trim() != "";
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 10),
      child: _listening
          ? _listeningPanel()
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: getColor(context, "lightDarkAccent"),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                          color: getColor(context, "lightDarkAccentHeavy")),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            focusNode: _inputFocus,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (value) => _send(value),
                            style: TextStyle(
                              fontFamily: appStateSettings["font"],
                              fontFamilyFallback: ['Inter'],
                              fontSize: 16,
                              color: getColor(context, "black"),
                            ),
                            decoration: InputDecoration(
                              hintText: "Message or ask a question",
                              hintStyle: TextStyle(color: _soft(context)),
                              border: InputBorder.none,
                              contentPadding:
                                  const EdgeInsetsDirectional.fromSTEB(
                                      18, 14, 18, 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: 8),
                // One button: the mic when the box is empty, send once you type
                Tooltip(
                  message: hasText ? "Send" : "Speak",
                  child: AnimatedOpacity(
                    duration: Duration(milliseconds: 200),
                    opacity: _thinking || (!hasText && _voiceBusy) ? 0.4 : 1,
                    child: Tappable(
                      color: scheme.primary,
                      borderRadius: 100,
                      onTap: _thinking
                          ? null
                          : hasText
                              ? () => _send(_input.text)
                              : _voiceBusy
                                  ? null
                                  : _listen,
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: 180),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            hasText
                                ? Icons.arrow_upward_rounded
                                : Icons.mic_rounded,
                            key: ValueKey(hasText),
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool configured = AiSettings.isConfigured;
    AiProvider provider = AiSettings.provider;
    String model = AiSettings.modelFor(provider).replaceFirst("models/", "");
    bool started = _entries.isNotEmpty;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Row(
          children: [
            _avatar(size: 34),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                      text: "AI Assistant",
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: configured
                              ? getColor(context, "incomeAmount")
                              : getColor(context, "warningOrange"),
                        ),
                      ),
                      SizedBox(width: 6),
                      Flexible(
                        child: TextFont(
                          text: _listening
                              ? "Listening…"
                              : _thinking
                                  ? "Thinking…"
                                  : configured
                                      ? "Ready"
                                      : "Not set up",
                          fontSize: 12,
                          maxLines: 1,
                          textColor: _soft(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (started)
            IconButton(
              tooltip: "New chat",
              icon: Icon(
                  _icon(Icons.add_comment_outlined, Icons.add_comment_rounded)),
              onPressed: _newChat,
            ),
          IconButton(
            tooltip: configured
                ? "AI settings (" + provider.name + " · " + model + ")"
                : "AI settings",
            icon: Icon(_icon(Icons.tune_outlined, Icons.tune_rounded)),
            onPressed: () async {
              await AiVoice.stopListening();
              await pushRoute(context, AiAssistantSettingsPage());
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                if (!configured)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 0),
                    child: Tappable(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: 18,
                      onTap: () async {
                        await pushRoute(context, AiAssistantSettingsPage());
                        if (mounted) setState(() {});
                      },
                      child: Padding(
                        padding: const EdgeInsetsDirectional.all(14),
                        child: Row(
                          children: [
                            Icon(_icon(Icons.key_outlined, Icons.key_rounded),
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSecondaryContainer),
                            SizedBox(width: 12),
                            Expanded(
                              child: TextFont(
                                text:
                                    "Set up first: choose a provider (Groq is free), paste your API key and pick a model.",
                                fontSize: 14,
                                maxLines: 4,
                                textColor: Theme.of(context)
                                    .colorScheme
                                    .onSecondaryContainer,
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSecondaryContainer),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 16),
                    children: [
                      if (!started) _welcome(),
                      for (_ChatEntry entry in _entries)
                        entry.kind == _EntryKind.draft
                            ? _draftCard(entry.draft!)
                            : entry.kind == _EntryKind.analytics
                                ? _analyticsCard(entry.analytics!)
                                : _bubble(entry),
                      if (_thinking) _thinkingRow(),
                    ],
                  ),
                ),
                if (started && !_listening && configured) _quickRow(),
                AnimatedSize(
                  duration: Duration(milliseconds: 200),
                  child: _voiceHint == null || _listening
                      ? SizedBox(width: double.infinity)
                      : _voiceHintBar(),
                ),
                _inputBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------

class AiAnalyticsCard extends StatefulWidget {
  const AiAnalyticsCard({required this.answer, required this.card});
  final AiAnalyticsAnswer answer;
  final Widget Function({required Widget child, Color? borderColor}) card;

  @override
  State<AiAnalyticsCard> createState() => AiAnalyticsCardState();
}

// Secondary text: the app's light grey is too faint on dark backgrounds
Color _soft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withOpacity(0.64)
        : getColor(context, "textLight");

// Category colours for charts, readable on light and dark backgrounds
List<Color> _chartColors(BuildContext context) {
  bool dark = Theme.of(context).brightness == Brightness.dark;
  return [
    Theme.of(context).colorScheme.primary,
    dark ? Color(0xFFFFB074) : Color(0xFFE07B39),
    dark ? Color(0xFF7CC6E8) : Color(0xFF2F8FBF),
    dark ? Color(0xFFD7A2F0) : Color(0xFF9B59B6),
    dark ? Color(0xFF8FD69A) : Color(0xFF3E9C54),
    dark ? Color(0xFFF28B9A) : Color(0xFFD0475E),
  ];
}

class _CategoryDonut extends StatelessWidget {
  const _CategoryDonut({required this.rows, required this.size});
  final List<AnalyticsRow> rows;
  final double size;

  @override
  Widget build(BuildContext context) {
    List<Color> colors = _chartColors(context);
    double total = rows.fold(0.0, (sum, r) => sum + r.amount);
    List<double> values = rows.take(5).map((r) => r.amount).toList();
    double rest = total - values.fold(0.0, (a, b) => a + b);
    return SizedBox(
      width: size,
      height: size,
      child: PieChart(
        PieChartData(
          startDegreeOffset: -90,
          sectionsSpace: 2,
          centerSpaceRadius: size * 0.28,
          pieTouchData: PieTouchData(enabled: false),
          sections: [
            for (int i = 0; i < values.length; i++)
              PieChartSectionData(
                value: values[i],
                color: colors[i % colors.length],
                radius: size * 0.2,
                showTitle: false,
              ),
            if (rest > total * 0.001)
              PieChartSectionData(
                value: rest,
                color: _soft(context).withOpacity(0.4),
                radius: size * 0.2,
                showTitle: false,
              ),
          ],
        ),
        swapAnimationDuration: Duration(milliseconds: 500),
      ),
    );
  }
}

class _SpendingTrend extends StatelessWidget {
  const _SpendingTrend({required this.points, required this.money});
  final List<SpendingPoint> points;
  final String Function(double) money;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    double top = points.map((p) => p.amount).fold(0.0, max);
    if (top <= 0) top = 1;
    int count = points.length;
    // Label only a few bars so the axis stays readable
    Set<int> labelled = {0, count - 1, if (count > 4) (count - 1) ~/ 2};
    double barWidth = (240 / count).clamp(3, 18).toDouble();
    return SizedBox(
      height: 130,
      child: BarChart(
        BarChartData(
          maxY: top * 1.12,
          alignment: BarChartAlignment.spaceBetween,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: top * 1.12 / 2,
            getDrawingHorizontalLine: (_) => FlLine(
              color: getColor(context, "lightDarkAccentHeavy"),
              strokeWidth: 1,
              dashArray: [4, 4],
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, meta) {
                  int i = value.toInt();
                  if (!labelled.contains(i)) return SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(top: 6),
                    child: TextFont(
                      text: points[i].label,
                      fontSize: 11,
                      textColor: _soft(context),
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              tooltipRoundedRadius: 10,
              getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                  BarTooltipItem(
                points[group.x].label + "\n" + money(points[group.x].amount),
                TextStyle(
                  color: scheme.onInverseSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          barGroups: [
            for (int i = 0; i < count; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: points[i].amount,
                    width: barWidth,
                    color: points[i].amount == top
                        ? scheme.primary
                        : scheme.primary.withOpacity(0.45),
                    borderRadius: BorderRadius.vertical(
                        top: Radius.circular(barWidth / 2.5)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class AiAnalyticsCardState extends State<AiAnalyticsCard> {
  bool showAllRows = false;
  bool showAllPayments = false;

  @override
  Widget build(BuildContext context) {
    AnalyticsResult result = widget.answer.result;
    ColorScheme scheme = Theme.of(context).colorScheme;
    AllWallets allWallets = Provider.of<AllWallets>(context);
    List<AnalyticsRow> rows =
        showAllRows ? result.rows : result.rows.take(5).toList();
    double maxRow =
        result.rows.isEmpty ? 1 : result.rows.map((r) => r.amount).reduce(max);
    List<AnalyticsEntry> payments = result.entries
        .where((e) => widget.answer.transactionsById[e.id] != null)
        .toList();
    List<AnalyticsEntry> shownPayments =
        showAllPayments ? payments : payments.take(4).toList();
    // Charts for answers about a period, not for a single payment
    bool aboutOnePayment =
        result.kind == AiQueryKind.max || result.kind == AiQueryKind.min;
    bool showDonut = !aboutOnePayment &&
        result.rows.length >= 2 &&
        result.rows.every((r) => r.amount >= 0);
    List<SpendingPoint> trend =
        aboutOnePayment ? [] : result.spendingOverTime();
    if (trend.where((p) => p.amount > 0).length < 2) trend = [];
    List<Color> colors = _chartColors(context);
    Color rowColor(AnalyticsRow row) {
      int index = result.rows.indexOf(row);
      return index >= 0 && index < 5
          ? colors[index % colors.length]
          : _soft(context).withOpacity(0.5);
    }

    return widget.card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFont(
                      text: result.headlineLabel,
                      fontSize: 13,
                      maxLines: 2,
                      textColor: _soft(context),
                    ),
                    SizedBox(height: 4),
                    TextFont(
                      text: result.headline,
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ],
                ),
              ),
              if (showDonut) _CategoryDonut(rows: result.rows, size: 84),
            ],
          ),
          if (widget.answer.note != null) ...[
            SizedBox(height: 6),
            TextFont(
              text: widget.answer.note!,
              fontSize: 13,
              maxLines: 4,
              textColor: getColor(context, "warningOrange"),
            ),
          ],
          if (result.isEmpty) ...[
            SizedBox(height: 6),
            TextFont(
              text: "No payments match this.",
              fontSize: 14,
              textColor: _soft(context),
            ),
          ],
          if (result.insights.isNotEmpty) ...[
            SizedBox(height: 12),
            for (String insight in result.insights)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
                      child: Icon(Icons.auto_awesome_rounded,
                          size: 14, color: scheme.primary),
                    ),
                    Expanded(
                        child:
                            TextFont(text: insight, fontSize: 14, maxLines: 4)),
                  ],
                ),
              ),
          ],
          if (trend.isNotEmpty) ...[
            SizedBox(height: 8),
            TextFont(
              text:
                  trend.first.byMonth ? "Spending by month" : "Spending by day",
              fontSize: 13,
              fontWeight: FontWeight.bold,
              textColor: _soft(context),
            ),
            SizedBox(height: 8),
            _SpendingTrend(
              points: trend,
              money: (amount) => convertToMoney(allWallets, amount),
            ),
          ],
          if (rows.isNotEmpty) ...[
            SizedBox(height: 12),
            for (AnalyticsRow row in rows)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (showDonut)
                          Container(
                            width: 9,
                            height: 9,
                            margin: const EdgeInsetsDirectional.only(end: 8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: rowColor(row),
                            ),
                          ),
                        Expanded(
                          child: TextFont(
                              text: row.label +
                                  (row.count > 1
                                      ? "  ·  " + row.count.toString()
                                      : ""),
                              fontSize: 14,
                              maxLines: 1),
                        ),
                        TextFont(
                          text: convertToMoney(allWallets, row.amount),
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: maxRow == 0 ? 0 : row.amount / maxRow,
                        minHeight: 6,
                        backgroundColor: getColor(context, "lightDarkAccent"),
                        color: rowColor(row),
                      ),
                    ),
                  ],
                ),
              ),
            if (result.rows.length > 5)
              TextButton(
                onPressed: () => setState(() => showAllRows = !showAllRows),
                child: Text(showAllRows
                    ? "Show less"
                    : "Show all " + result.rows.length.toString()),
              ),
          ],
          if (payments.isNotEmpty) ...[
            SizedBox(height: 8),
            TextFont(
              text: "Payments · tap to open",
              fontSize: 13,
              fontWeight: FontWeight.bold,
              textColor: _soft(context),
            ),
            SizedBox(height: 4),
            for (AnalyticsEntry entry in shownPayments)
              TransactionEntry(
                key: ValueKey("ai" + entry.id),
                // Opens this payment itself, ready to view or edit
                openPage: AddTransactionPage(
                  transaction: widget.answer.transactionsById[entry.id]!,
                  routesToPopAfterDelete: RoutesToPopAfterDelete.One,
                ),
                transaction: widget.answer.transactionsById[entry.id]!,
                listID: "aiAssistant",
                allowSelect: false,
                useHorizontalPaddingConstrained: false,
                customPadding: EdgeInsetsDirectional.zero,
                containerColor: Colors.transparent,
              ),
            if (payments.length > 4)
              TextButton(
                onPressed: () =>
                    setState(() => showAllPayments = !showAllPayments),
                child: Text(showAllPayments
                    ? "Show less"
                    : "Show all " + payments.length.toString() + " payments"),
              ),
          ],
        ],
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.color});
  final Color color;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller =
      AnimationController(vsync: this, duration: Duration(milliseconds: 1000))
        ..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 2.5),
              child: Opacity(
                opacity: 0.35 +
                    0.65 *
                        (0.5 +
                            0.5 * sin((controller.value * 2 * pi) - i * 0.9)),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: widget.color, shape: BoxShape.circle),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Category picker: main categories, then subcategories if there are any
// -----------------------------------------------------------------------------

class _CategoryChoice {
  _CategoryChoice(this.category, this.subcategory);
  final TransactionCategory category;
  final TransactionCategory? subcategory;
}

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.income, this.startWith});
  final bool income;
  final TransactionCategory? startWith;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  List<TransactionCategory>? categories;
  TransactionCategory? main;
  List<TransactionCategory>? subcategories;

  @override
  void initState() {
    super.initState();
    mainCategoriesFor(income: widget.income).then((value) {
      if (mounted) setState(() => categories = value);
    });
    if (widget.startWith != null) _chooseMain(widget.startWith!);
  }

  Future<void> _chooseMain(TransactionCategory category) async {
    List<TransactionCategory> subs = await subcategoriesOf(category);
    if (!mounted) return;
    if (subs.isEmpty) {
      popRoute(context, _CategoryChoice(category, null));
      return;
    }
    setState(() {
      main = category;
      subcategories = subs;
    });
  }

  Widget _tile(TransactionCategory category, VoidCallback onTap) {
    return SizedBox(
      width: 84,
      child: Tappable(
        borderRadius: 16,
        color: Colors.transparent,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
          child: Column(
            children: [
              CategoryIcon(
                categoryPk: category.categoryPk,
                category: category,
                size: 28,
                sizePadding: 16,
                margin: EdgeInsetsDirectional.zero,
                canEditByLongPress: false,
              ),
              SizedBox(height: 6),
              TextFont(
                text: category.name,
                fontSize: 12.5,
                maxLines: 2,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (categories == null && main == null)
      return Padding(
        padding: const EdgeInsetsDirectional.all(30),
        child: Center(child: CircularProgressIndicator()),
      );
    if (main != null && subcategories != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFont(
            text: "Pick a subcategory, or keep just " + main!.name,
            fontSize: 14,
            maxLines: 2,
            textColor: _soft(context),
          ),
          SizedBox(height: 8),
          Wrap(
            children: [
              _tile(
                  main!, () => popRoute(context, _CategoryChoice(main!, null))),
              for (TransactionCategory sub in subcategories!)
                _tile(
                    sub, () => popRoute(context, _CategoryChoice(main!, sub))),
            ],
          ),
        ],
      );
    }
    return Wrap(
      children: [
        for (TransactionCategory category in categories!)
          _tile(category, () => _chooseMain(category)),
      ],
    );
  }
}

/// Long-press a transaction > Ask AI: pick a ready-made question about it
/// (or type one), then the assistant opens and answers it
Future<void> askAiAboutTransaction(
    BuildContext context, String transactionPk) async {
  Transaction transaction;
  try {
    transaction = await database.getTransactionFromPk(transactionPk);
  } catch (_) {
    return;
  }
  TransactionCategory? category;
  try {
    category = await database.getCategoryInstance(transaction.categoryFk);
  } catch (_) {}
  String subject = transaction.name.trim() != ""
      ? transaction.name.trim()
      : (category?.name ?? "this");
  bool income = transaction.income;
  List<String> questions = [
    "How often do I " +
        (income ? "get money from " : "spend on ") +
        subject +
        "?",
    "How much did I " +
        (income ? "get from " : "spend on ") +
        subject +
        " this month?",
    "Show all my payments for " + subject + " in the last 3 months",
    if (category != null && category.name != subject)
      "How much did I spend on " + category.name + " this month?",
  ];
  if (!context.mounted) return;
  TextEditingController custom = TextEditingController();
  String? chosen = await openBottomSheet(
    context,
    PopupFramework(
      title: "Ask AI",
      subtitle: subject,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (String question in questions)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8),
              child: Tappable(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: 14,
                onTap: () => Navigator.of(context).pop(question),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded,
                          size: 18,
                          color: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer),
                      SizedBox(width: 10),
                      Expanded(
                        child: TextFont(
                          text: question,
                          fontSize: 15,
                          maxLines: 3,
                          textColor: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SizedBox(height: 4),
          TextField(
            controller: custom,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            onSubmitted: (text) {
              if (text.trim() != "") Navigator.of(context).pop(text.trim());
            },
            decoration: InputDecoration(
              hintText: "Or ask your own question about " + subject,
              filled: true,
              fillColor: getColor(context, "canvasContainer"),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                icon: Icon(Icons.arrow_upward_rounded),
                onPressed: () {
                  if (custom.text.trim() != "")
                    Navigator.of(context).pop(custom.text.trim());
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (chosen == null || !context.mounted) return;
  pushRoute(context, AiAssistantPage(initialMessage: chosen));
}
