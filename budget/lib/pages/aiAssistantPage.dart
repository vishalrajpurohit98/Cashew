import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/aiAssistantSettingsPage.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/aiAssistant/aiVoice.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Chat with the AI assistant to add transactions by typing or speaking.
// Nothing is saved until you confirm it, by tapping Add or saying yes.

enum _EntryKind { user, assistant, error, draft }

class _ChatEntry {
  _ChatEntry.user(this.text)
      : kind = _EntryKind.user,
        draft = null;
  _ChatEntry.assistant(this.text)
      : kind = _EntryKind.assistant,
        draft = null;
  _ChatEntry.error(this.text)
      : kind = _EntryKind.error,
        draft = null;
  _ChatEntry.draft(AiResolvedTransaction this.draft)
      : kind = _EntryKind.draft,
        text = "";

  final _EntryKind kind;
  final String text;
  final AiResolvedTransaction? draft;
}

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({this.startListening = false, super.key});

  /// Start voice input straight away (from the home screen widget)
  final bool startListening;

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_ChatEntry> _entries = [];
  final List<AiChatMessage> _history = [];
  bool _thinking = false;
  bool _listening = false;
  bool _voiceConfirming = false;

  IconData _icon(IconData outlined, IconData rounded) =>
      appStateSettings["outlinedIcons"] ? outlined : rounded;

  @override
  void initState() {
    super.initState();
    _entries.add(_ChatEntry.assistant(
        "Tell me what you spent or received, for example \"Spent 300 at Zomato\" or \"kal petrol 1200\". I'll ask before adding anything."));
    if (widget.startListening) {
      Future.delayed(Duration(milliseconds: 600), () {
        if (mounted && AiSettings.isConfigured) _listen();
      });
    }
  }

  @override
  void dispose() {
    AiVoice.stopListening();
    AiVoice.stopSpeaking();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    Future.delayed(Duration(milliseconds: 80), () {
      if (_scroll.hasClients)
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  void _add(_ChatEntry entry) {
    setState(() {
      _entries.add(entry);
    });
    _scrollToEnd();
  }

  String _money(AiResolvedTransaction item) {
    return convertToMoney(
      Provider.of<AllWallets>(context, listen: false),
      item.draft.amount,
      currencyKey: item.wallet?.currency,
      decimals: item.wallet?.decimals,
    );
  }

  String _spokenQuestion(AiResolvedTransaction item) {
    String what = item.draft.isIncome ? "income of " : "";
    String where = item.category == null ? "" : " under " + item.category!.name;
    return "Add " +
        what +
        _money(item) +
        (item.draft.title == "" ? "" : " for " + item.draft.title) +
        where +
        "? Say yes or no.";
  }

  Future<void> _send(String text, {bool fromVoice = false}) async {
    text = text.trim();
    if (text == "" || _thinking) return;
    if (!AiSettings.isConfigured) {
      _add(_ChatEntry.error(
          "Set up the assistant first: tap the settings icon at the top, choose a provider, add your API key and pick a model."));
      return;
    }
    _input.clear();
    _add(_ChatEntry.user(text));
    setState(() {
      _thinking = true;
    });

    try {
      AiTurnResult result = await askAiAssistant(
        message: text,
        history: _history.length > 8
            ? _history.sublist(_history.length - 8)
            : List.of(_history),
        allWallets: Provider.of<AllWallets>(context, listen: false),
      );
      _history.add(AiChatMessage("user", text));
      String message = result.message;
      if (message == "" && result.transactions.isNotEmpty)
        message = result.transactions.length == 1
            ? "Shall I add this?"
            : "Shall I add these?";
      _history.add(AiChatMessage("assistant", message));
      if (!mounted) return;
      setState(() {
        _thinking = false;
      });
      _add(_ChatEntry.assistant(message));
      for (AiResolvedTransaction item in result.transactions) {
        _add(_ChatEntry.draft(item));
      }

      if (fromVoice && AiSettings.speakReplies) {
        if (result.transactions.isEmpty) {
          await AiVoice.speak(message);
        } else {
          await _confirmByVoice(result.transactions);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _thinking = false;
      });
      _add(_ChatEntry.error(e.toString()));
      if (fromVoice && AiSettings.speakReplies)
        await AiVoice.speak("Sorry, something went wrong.");
    }
  }

  // Reads each new entry back and listens for yes or no
  Future<void> _confirmByVoice(List<AiResolvedTransaction> items) async {
    setState(() {
      _voiceConfirming = true;
    });
    try {
      for (AiResolvedTransaction item in items) {
        if (!mounted || !item.isPending) continue;
        if (!item.canAdd) {
          await AiVoice.speak("I couldn't find a category for " +
              item.draft.title +
              ". Tap Edit to choose one.");
          continue;
        }
        await AiVoice.speak(_spokenQuestion(item));
        if (!mounted || !item.isPending) continue;
        setState(() {
          _listening = true;
        });
        String? answer;
        try {
          answer = await AiVoice.listenOnce(
            listenFor: Duration(seconds: 7),
            pauseFor: Duration(seconds: 2),
            onPartial: (words) => setState(() {
              _input.text = words;
            }),
          );
        } finally {
          if (mounted)
            setState(() {
              _listening = false;
              _input.clear();
            });
        }
        if (!mounted || !item.isPending) continue;
        bool? yes = understandYesNo(answer ?? "");
        if (yes == true) {
          bool added = await _confirm(item);
          if (added) await AiVoice.speak("Added.");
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
      if (mounted) _add(_ChatEntry.error(e.toString()));
    }
    if (mounted)
      setState(() {
        _voiceConfirming = false;
      });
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
    setState(() {
      _listening = true;
    });
    String? heard;
    try {
      heard = await AiVoice.listenOnce(
        onPartial: (words) => setState(() {
          _input.text = words;
        }),
      );
    } catch (e) {
      _add(_ChatEntry.error(e.toString()));
    }
    if (!mounted) return;
    setState(() {
      _listening = false;
    });
    if (heard != null && heard.trim() != "") {
      await _send(heard, fromVoice: true);
    } else {
      _input.clear();
    }
  }

  Future<bool> _confirm(AiResolvedTransaction item) async {
    if (!item.isPending) return false;
    setState(() {
      item.status = AiDraftStatus.adding;
    });
    try {
      item.added = await addAiTransaction(item);
      setState(() {
        item.status = AiDraftStatus.added;
      });
      return true;
    } catch (e) {
      setState(() {
        item.status = AiDraftStatus.pending;
      });
      _add(_ChatEntry.error(e.toString()));
      return false;
    }
  }

  void _cancel(AiResolvedTransaction item) {
    setState(() {
      item.status = AiDraftStatus.cancelled;
    });
  }

  Future<void> _undo(AiResolvedTransaction item) async {
    await undoAiTransaction(item);
    setState(() {
      item.added = null;
      item.status = AiDraftStatus.pending;
    });
  }

  Future<void> _edit(AiResolvedTransaction item) async {
    AiVoice.stopSpeaking();
    setState(() {
      item.status = AiDraftStatus.edited;
    });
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
        // Everything is filled in already, open the form directly
        startInitialAddTransactionSequence: false,
      ),
    );
  }

  // ---------------------------------------------------------------------------

  Widget _bubble(_ChatEntry entry) {
    bool mine = entry.kind == _EntryKind.user;
    bool error = entry.kind == _EntryKind.error;
    Color background = mine
        ? Theme.of(context).colorScheme.primary
        : error
            ? getColor(context, "expenseAmount").withOpacity(0.12)
            : getColor(context, "lightDarkAccent");
    Color? textColor = mine
        ? Theme.of(context).colorScheme.onPrimary
        : error
            ? getColor(context, "expenseAmount")
            : null;
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(maxWidth: 320),
        margin: const EdgeInsetsDirectional.symmetric(vertical: 4),
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(18),
            topEnd: Radius.circular(18),
            bottomStart: Radius.circular(mine ? 18 : 4),
            bottomEnd: Radius.circular(mine ? 4 : 18),
          ),
        ),
        child: TextFont(
          text: entry.text,
          fontSize: 15,
          maxLines: 30,
          textColor: textColor,
        ),
      ),
    );
  }

  Widget _detail(IconData icon, String text, {Color? color}) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color ?? getColor(context, "textLight")),
          SizedBox(width: 6),
          Expanded(
            child: TextFont(
              text: text,
              fontSize: 14,
              maxLines: 2,
              textColor: color ?? getColor(context, "textLight"),
            ),
          ),
        ],
      ),
    );
  }

  Widget _draftCard(AiResolvedTransaction item) {
    AiDraftTransaction draft = item.draft;
    Color amountColor = draft.isIncome
        ? getColor(context, "incomeAmount")
        : getColor(context, "expenseAmount");
    DateTime today = DateTime.now();
    bool isToday = item.date.year == today.year &&
        item.date.month == today.month &&
        item.date.day == today.day;

    Widget actions;
    switch (item.status) {
      case AiDraftStatus.pending:
        actions = Row(
          children: [
            Expanded(
              child: Button(
                label: "Add",
                icon: _icon(Icons.check_outlined, Icons.check_rounded),
                expandedLayout: true,
                disabled: !item.canAdd,
                onTap: () {
                  AiVoice.stopSpeaking();
                  AiVoice.stopListening();
                  _confirm(item);
                },
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Button(
                label: "Edit",
                expandedLayout: true,
                color: Theme.of(context).colorScheme.secondaryContainer,
                textColor: Theme.of(context).colorScheme.onSecondaryContainer,
                onTap: () => _edit(item),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Button(
                label: "Cancel",
                expandedLayout: true,
                color: getColor(context, "lightDarkAccentHeavy"),
                textColor: getColor(context, "black"),
                onTap: () {
                  AiVoice.stopSpeaking();
                  AiVoice.stopListening();
                  _cancel(item);
                },
              ),
            ),
          ],
        );
        break;
      case AiDraftStatus.adding:
        actions = Center(
          child: SizedBox(
              height: 24,
              width: 24,
              child: CircularProgressIndicator(strokeWidth: 3)),
        );
        break;
      case AiDraftStatus.added:
        actions = Row(
          children: [
            Icon(_icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
                color: getColor(context, "incomeAmount"), size: 20),
            SizedBox(width: 6),
            Expanded(
                child: TextFont(
                    text: "Added", fontSize: 15, fontWeight: FontWeight.bold)),
            LowKeyButtonLocal(onTap: () => _undo(item), text: "Undo"),
          ],
        );
        break;
      case AiDraftStatus.cancelled:
        actions = TextFont(
          text: "Cancelled",
          fontSize: 15,
          textColor: getColor(context, "textLight"),
        );
        break;
      case AiDraftStatus.edited:
        actions = TextFont(
          text: "Opened in the editor. Save it there to add it.",
          fontSize: 14,
          maxLines: 2,
          textColor: getColor(context, "textLight"),
        );
        break;
    }

    return Container(
      margin: const EdgeInsetsDirectional.symmetric(vertical: 6),
      padding: const EdgeInsetsDirectional.all(14),
      decoration: BoxDecoration(
        color: getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: item.status == AiDraftStatus.pending
                ? Theme.of(context).colorScheme.primary.withOpacity(0.5)
                : getColor(context, "dividerColor"),
            width: 1.5),
      ),
      child: Opacity(
        opacity: item.status == AiDraftStatus.cancelled ? 0.55 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFont(
                    text: draft.title == "" ? "(no title)" : draft.title,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    maxLines: 2,
                  ),
                ),
                SizedBox(width: 10),
                TextFont(
                  text: (draft.isIncome ? "+" : "−") + _money(item),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  textColor: amountColor,
                ),
              ],
            ),
            SizedBox(height: 4),
            item.category == null
                ? _detail(
                    _icon(Icons.warning_amber_outlined,
                        Icons.warning_amber_rounded),
                    "No matching category. Tap Edit to choose one.",
                    color: getColor(context, "warningOrange"))
                : _detail(
                    _icon(Icons.category_outlined, Icons.category_rounded),
                    item.categoryLabel),
            _detail(
                _icon(Icons.account_balance_wallet_outlined,
                    Icons.account_balance_wallet_rounded),
                item.wallet?.name ?? "No account"),
            _detail(
                _icon(Icons.event_outlined, Icons.event_rounded),
                isToday
                    ? "Today"
                    : getWordedDateShort(item.date,
                        includeYear: item.date.year != today.year)),
            if ((draft.note ?? "") != "")
              _detail(_icon(Icons.notes_outlined, Icons.notes_rounded),
                  draft.note!),
            SizedBox(height: 12),
            actions,
          ],
        ),
      ),
    );
  }

  Widget _inputBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.background,
          border:
              Border(top: BorderSide(color: getColor(context, "dividerColor"))),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                enabled: !_listening,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (value) => _send(value),
                style: TextStyle(
                  fontFamily: appStateSettings["font"],
                  fontFamilyFallback: ['Inter'],
                  fontSize: 16,
                ),
                decoration: InputDecoration(
                  hintText: _listening ? "Listening..." : "Spent 300 at Zomato",
                  filled: true,
                  fillColor: getColor(context, "lightDarkAccent"),
                  contentPadding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            SizedBox(width: 6),
            _roundButton(
              icon: _listening
                  ? _icon(Icons.stop_outlined, Icons.stop_rounded)
                  : _icon(Icons.mic_outlined, Icons.mic_rounded),
              highlighted: _listening,
              onTap: _voiceConfirming ? null : _listen,
              label: _listening ? "Stop listening" : "Speak",
            ),
            SizedBox(width: 4),
            _roundButton(
              icon: _icon(Icons.send_outlined, Icons.send_rounded),
              onTap: _thinking || _listening ? null : () => _send(_input.text),
              label: "Send",
            ),
          ],
        ),
      ),
    );
  }

  Widget _roundButton({
    required IconData icon,
    required VoidCallback? onTap,
    required String label,
    bool highlighted = false,
  }) {
    Color background = highlighted
        ? getColor(context, "expenseAmount")
        : Theme.of(context).colorScheme.primary;
    return Semantics(
      label: label,
      button: true,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Tappable(
          color: background,
          borderRadius: 100,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: Colors.white),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool configured = AiSettings.isConfigured;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.background,
        surfaceTintColor: Colors.transparent,
        title: TextFont(
            text: "AI assistant", fontSize: 20, fontWeight: FontWeight.bold),
        actions: [
          IconButton(
            tooltip: "AI assistant settings",
            icon: Icon(_icon(Icons.settings_outlined, Icons.settings_rounded)),
            onPressed: () async {
              await AiVoice.stopListening();
              await pushRoute(context, AiAssistantSettingsPage());
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (!configured)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 0),
              child: Tappable(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: 16,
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
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 16),
              children: [
                for (_ChatEntry entry in _entries)
                  entry.kind == _EntryKind.draft
                      ? _draftCard(entry.draft!)
                      : _bubble(entry),
                if (_thinking)
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2.5)),
                        SizedBox(width: 10),
                        TextFont(
                            text: "Thinking...",
                            fontSize: 14,
                            textColor: getColor(context, "textLight")),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _inputBar(),
        ],
      ),
    );
  }
}

class LowKeyButtonLocal extends StatelessWidget {
  const LowKeyButtonLocal({required this.onTap, required this.text, super.key});
  final VoidCallback onTap;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Tappable(
      borderRadius: 10,
      color: Colors.transparent,
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 6),
        child: TextFont(
          text: text,
          fontSize: 15,
          fontWeight: FontWeight.bold,
          textColor: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
