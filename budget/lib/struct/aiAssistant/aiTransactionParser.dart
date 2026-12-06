import 'dart:convert';

// Turns what the user typed or said into draft transactions, with the help of
// an AI model. Plain Dart: builds the prompt and reads the model's answer.
// Matching drafts to real categories and accounts happens in aiAssistant.dart.

class AiCategoryInfo {
  const AiCategoryInfo(this.name, {required this.isIncome, this.parent});
  final String name;
  final bool isIncome;

  /// Name of the main category, for subcategories
  final String? parent;
}

class AiAccountInfo {
  const AiAccountInfo(this.name,
      {required this.currency, this.isCreditCard = false});
  final String name;
  final String currency;
  final bool isCreditCard;
}

class AiDraftTransaction {
  AiDraftTransaction({
    required this.amount,
    required this.isIncome,
    required this.title,
    this.category,
    this.subcategory,
    this.account,
    this.date,
    this.note,
    this.categoryOptions = const [],
  });

  /// Always positive; [isIncome] says which way the money went
  double amount;
  bool isIncome;
  String title;
  String? category;
  String? subcategory;
  String? account;
  DateTime? date;
  String? note;

  /// Categories the AI is choosing between when it isn't sure
  List<String> categoryOptions;

  @override
  String toString() =>
      "AiDraftTransaction(${isIncome ? "+" : "-"}$amount, $title, $category, $account, $date)";
}

enum AiQueryKind { total, list, max, min, average, count, breakdown, analysis }

enum AiQueryGroup { category, month, day, title }

/// A question about the user's own data, answered by the app from its
/// database (the transactions themselves are never sent to the AI)
class AiQuery {
  AiQuery({
    required this.kind,
    this.includeExpenses = true,
    this.includeIncome = false,
    this.categories = const [],
    this.search,
    this.account,
    this.from,
    this.to,
    this.groupBy,
    this.limit,
  });

  AiQueryKind kind;
  bool includeExpenses;
  bool includeIncome;
  List<String> categories;
  String? search;
  String? account;
  DateTime? from;
  DateTime? to;
  AiQueryGroup? groupBy;
  int? limit;

  @override
  String toString() =>
      "AiQuery($kind, expenses: $includeExpenses, income: $includeIncome, categories: $categories, search: $search, $from - $to, by: $groupBy)";
}

class AiAssistantReply {
  const AiAssistantReply({
    required this.message,
    required this.transactions,
    this.query,
  });

  /// Text to show (and speak) to the user
  final String message;
  final List<AiDraftTransaction> transactions;
  final AiQuery? query;
}

String _dateString(DateTime date) {
  String two(int value) => value.toString().padLeft(2, "0");
  return "${date.year}-${two(date.month)}-${two(date.day)}";
}

const List<String> _weekdays = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

/// Whether AI replies should be in Hinglish: chosen directly, or "auto" with
/// the app itself set to Hinglish
bool aiRepliesInHinglish(String replyLanguage, String appLocale) {
  if (replyLanguage == "hinglish") return true;
  if (replyLanguage == "en") return false;
  return appLocale == "en_Hing";
}

/// Added to the end of an AI system prompt to set the reply language. Only
/// the human-readable text changes; JSON keys and values stay as asked.
String aiLanguageInstruction(bool hinglish) {
  if (!hinglish) return "";
  return "\n\nLanguage: write every human-readable reply in Hinglish, meaning "
      "everyday Hindi written in English (Roman) letters, mixed with common "
      "English words, the way people text in India. For example: "
      "\"Is mahine Zomato pe ₹2,340 kharch hue, pichhle mahine se ₹400 zyada.\" "
      "Do not use Devanagari script. Keep amounts with the ₹ sign and Indian "
      "digit grouping. Keep any JSON structure, keys, category names, account "
      "names and dates exactly as instructed above; only the wording you write "
      "for the person changes.";
}

String buildAiSystemPrompt({
  required List<AiCategoryInfo> categories,
  required List<AiAccountInfo> accounts,
  required String defaultAccount,
  required DateTime today,
}) {
  String categoryLines = categories
      .map((c) =>
          "- ${c.name}${c.parent != null ? " (inside ${c.parent})" : ""} [${c.isIncome ? "income" : "expense"}]")
      .join("\n");
  String accountLines = accounts
      .map((a) =>
          "- ${a.name} (${a.currency.toUpperCase()}${a.isCreditCard ? ", credit card" : ""})")
      .join("\n");

  DateTime monthStart = DateTime(today.year, today.month, 1);
  DateTime lastMonthStart = DateTime(today.year, today.month - 1, 1);
  DateTime lastMonthEnd = DateTime(today.year, today.month, 0);
  return """
You are the assistant inside a personal expense tracker. You do two things:
1. Record payments the user tells you about, in English, Hindi or Hinglish
   ("Spent 300 at Zomato", "Zomato 500", "zomato pe 300 kharch kiye",
   "kal petrol 1200", "got salary 50000", "uber 150 and chai 20").
2. Answer questions about their spending ("show my monthly analysis",
   "what was my biggest spend?", "how much did I spend on food?",
   "zomato pe kitna gaya is mahine?"). You never see their data: you describe
   the question as a "query" and the app works out the answer.

Answer with JSON only, in this shape:
{
  "message": "short, friendly reply in the user's language style",
  "transactions": [
    {
      "amount": 300,
      "type": "expense",
      "title": "Zomato",
      "category": "Dining",
      "categoryOptions": [],
      "subcategory": null,
      "account": null,
      "date": "${_dateString(today)}",
      "note": ""
    }
  ],
  "query": null
}

Recording payments:
- amount: a positive number only, no currency symbol. "1.5k" = 1500, "2 lakh" = 200000.
- type: "expense" for money spent or paid, "income" for money received.
- title: the merchant, person or short description, in Title Case (Zomato, Uber, Petrol). Keep it short.
- category: the closest category from the list below, using its exact name.
  Food delivery and restaurants (Zomato, Swiggy) go to the food or dining category.
  Use a subcategory only if one clearly fits, with its exact name.
- categoryOptions: if two or more categories fit about equally well (for example
  "Dining" or "Groceries" for "Blinkit"), set "category": null and list the 2 to 4
  best candidates here, best first, using exact names. Otherwise [].
  If nothing fits at all, use "category": null and [].
- account: only when the user names an account or card (for example "on HDFC card"),
  using the exact name from the list. Otherwise null.
- date: YYYY-MM-DD. Today is ${_dateString(today)} (${_weekdays[today.weekday - 1]}).
  "yesterday"/"kal" (about the past) = the day before; "parso" = 2 days ago;
  a weekday name = its most recent past date. Default to today.
- If the amount is missing, record nothing and ask for it.
- Never invent payments the user did not mention.
- "message" briefly says what you understood, e.g. "Zomato, 300 under Dining. Shall I add it?"
  If you gave categoryOptions, ask which one, e.g. "Is Blinkit Dining or Groceries?"

Answering questions: set "transactions": [] and "query" to
{
  "kind": "total" | "list" | "max" | "min" | "average" | "count" | "breakdown" | "analysis",
  "type": "expense" | "income" | "both",
  "categories": [],
  "search": null,
  "account": null,
  "from": "YYYY-MM-DD" or null,
  "to": "YYYY-MM-DD" or null,
  "groupBy": "category" | "month" | "day" | "title" | null,
  "limit": null
}
- kind: "total" for how much; "list" to show the payments; "max"/"min" for the
  biggest/smallest single payment; "average"; "count" for how many; "breakdown"
  to split a total (with groupBy); "analysis" for an overview or monthly analysis.
- categories: exact names from the list. For a broad idea, include EVERY category and
  subcategory that belongs to it, e.g. food = dining, restaurants, groceries, snacks,
  food delivery, pizza... Empty means all categories.
- search: a merchant or word to match in titles (e.g. "zomato"), otherwise null.
- from/to: the period asked about. "this month" = ${_dateString(monthStart)} to ${_dateString(today)};
  "last month" = ${_dateString(lastMonthStart)} to ${_dateString(lastMonthEnd)}; "this year" from
  ${today.year}-01-01. If no period is given: "analysis" covers this month, everything
  else covers all time (from and to null).
- "message" says briefly what you are looking up, e.g. "Here is your spending on food this month."

If the message is neither (a greeting or something unclear), set "transactions": []
and "query": null and reply briefly in "message", mentioning what you can do.

Categories:
$categoryLines

Accounts (default when none is named: $defaultAccount):
$accountLines
""";
}

/// Finds the JSON object in a model's answer, even when the model wrapped it
/// in ``` fences or added text around it
Map<String, dynamic>? extractJsonObject(String text) {
  String trimmed = text.trim();
  try {
    dynamic direct = jsonDecode(trimmed);
    if (direct is Map<String, dynamic>) return direct;
  } catch (_) {}

  RegExpMatch? fenced =
      RegExp(r"```(?:json)?\s*([\s\S]*?)```", caseSensitive: false)
          .firstMatch(trimmed);
  if (fenced != null) {
    try {
      dynamic inner = jsonDecode(fenced.group(1)!.trim());
      if (inner is Map<String, dynamic>) return inner;
    } catch (_) {}
  }

  int start = trimmed.indexOf("{");
  int end = trimmed.lastIndexOf("}");
  if (start != -1 && end > start) {
    try {
      dynamic inner = jsonDecode(trimmed.substring(start, end + 1));
      if (inner is Map<String, dynamic>) return inner;
    } catch (_) {}
  }
  return null;
}

double? _parseAmount(dynamic value) {
  if (value is num) return value.toDouble().abs();
  if (value is String) {
    String cleaned = value.toLowerCase().replaceAll(RegExp(r"[^0-9.kl]"), "");
    double multiplier = 1;
    if (cleaned.endsWith("k")) {
      multiplier = 1000;
      cleaned = cleaned.substring(0, cleaned.length - 1);
    } else if (cleaned.endsWith("l")) {
      multiplier = 100000;
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    double? parsed = double.tryParse(cleaned);
    if (parsed != null) return (parsed * multiplier).abs();
  }
  return null;
}

String? _cleanText(dynamic value) {
  if (value == null) return null;
  String text = value.toString().trim();
  if (text == "" ||
      text.toLowerCase() == "null" ||
      text.toLowerCase() == "none") return null;
  return text;
}

DateTime? _parseDate(dynamic value, DateTime today) {
  String? text = _cleanText(value);
  if (text == null) return null;
  DateTime? parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  // Ignore nonsense such as dates far in the future
  if (parsed.isAfter(today.add(Duration(days: 366)))) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

AiAssistantReply parseAiReply(String content, {required DateTime today}) {
  Map<String, dynamic>? json = extractJsonObject(content);
  if (json == null) {
    // Not JSON: show whatever the model said, add nothing
    String message = content.trim();
    return AiAssistantReply(
      message: message == "" ? "Sorry, I didn't get that. Try again?" : message,
      transactions: [],
    );
  }

  List<AiDraftTransaction> drafts = [];
  dynamic list = json["transactions"] ?? json["transaction"];
  if (list is Map) list = [list];
  if (list is List) {
    for (dynamic entry in list) {
      if (entry is! Map) continue;
      double? amount = _parseAmount(entry["amount"]);
      if (amount == null || amount == 0) continue;
      String type = (entry["type"] ?? "expense").toString().toLowerCase();
      String title = _cleanText(entry["title"] ?? entry["name"]) ?? "";
      drafts.add(AiDraftTransaction(
        amount: amount,
        isIncome: type.startsWith("inc"),
        title: title,
        category: _cleanText(entry["category"]),
        subcategory: _cleanText(entry["subcategory"]),
        account: _cleanText(entry["account"]),
        date: _parseDate(entry["date"], today),
        note: _cleanText(entry["note"]),
        categoryOptions:
            _textList(entry["categoryOptions"] ?? entry["options"]),
      ));
    }
  }

  AiQuery? query = drafts.isEmpty ? _parseQuery(json["query"], today) : null;

  String message = _cleanText(json["message"] ?? json["reply"]) ??
      (drafts.isEmpty && query == null
          ? "Sorry, I didn't get that. Try again?"
          : "");
  return AiAssistantReply(message: message, transactions: drafts, query: query);
}

List<String> _textList(dynamic value) {
  if (value is String) value = [value];
  if (value is! List) return [];
  List<String> result = [];
  for (dynamic entry in value) {
    String? text = _cleanText(entry);
    if (text != null && !result.contains(text)) result.add(text);
  }
  return result;
}

AiQuery? _parseQuery(dynamic value, DateTime today) {
  if (value is! Map) return null;
  String kindText = (value["kind"] ?? "total").toString().toLowerCase();
  AiQueryKind kind = AiQueryKind.values.firstWhere(
    (k) => k.name == kindText,
    orElse: () => kindText.contains("max") || kindText.contains("big")
        ? AiQueryKind.max
        : kindText.contains("analy") || kindText.contains("summary")
            ? AiQueryKind.analysis
            : AiQueryKind.total,
  );
  String type = (value["type"] ?? "expense").toString().toLowerCase();
  String? group = _cleanText(value["groupBy"])?.toLowerCase();
  dynamic limit = value["limit"];

  DateTime? from = _parseDate(value["from"], today);
  DateTime? to = _parseDate(value["to"], today);
  if (from != null && to != null && to.isBefore(from)) {
    DateTime swap = from;
    from = to;
    to = swap;
  }
  return AiQuery(
    kind: kind,
    includeExpenses: type != "income",
    includeIncome: type == "income" || type == "both",
    categories: _textList(value["categories"] ?? value["category"]),
    search: _cleanText(value["search"]),
    account: _cleanText(value["account"]),
    from: from,
    to: to,
    groupBy: group == null
        ? null
        : AiQueryGroup.values
            .where((g) => g.name == group || group.startsWith(g.name))
            .firstOrNull,
    limit: limit is num ? limit.toInt().clamp(1, 200) : null,
  );
}

// ---------------------------------------------------------------------------
// Spoken yes / no, in English and Hinglish
// ---------------------------------------------------------------------------

const List<String> _yesPhrases = [
  "yes",
  "yeah",
  "yep",
  "yup",
  "ya",
  "haan",
  "han",
  "haa",
  "ha",
  "hanji",
  "haanji",
  "ji",
  "ok",
  "okay",
  "sure",
  "confirm",
  "confirmed",
  "correct",
  "right",
  "add it",
  "add",
  "do it",
  "go ahead",
  "done",
  "theek hai",
  "thik hai",
  "theek",
  "thik",
  "sahi",
  "sahi hai",
  "kar do",
  "add karo",
  "add kar do",
  "daal do",
  "dal do",
  "bilkul",
  "हाँ",
  "हां",
  "हा",
  "जी",
  "ठीक है",
  "सही",
];

const List<String> _noPhrases = [
  "no",
  "nope",
  "nah",
  "not",
  "don't",
  "dont",
  "do not",
  "cancel",
  "stop",
  "wrong",
  "nahi",
  "nahin",
  "nai",
  "na",
  "mat",
  "mat karo",
  "galat",
  "ruko",
  "rehne do",
  "rahne do",
  "chhodo",
  "chodo",
  "नहीं",
  "नही",
  "मत",
  "गलत",
];

bool _containsPhrase(String text, String phrase) {
  if (RegExp(r"[ऀ-ॿ]").hasMatch(phrase)) return text.contains(phrase);
  return RegExp(r"(^|[^a-z])" + RegExp.escape(phrase) + r"($|[^a-z])")
      .hasMatch(text);
}

/// true for yes, false for no, null when unclear
bool? understandYesNo(String spoken) {
  String text = spoken.toLowerCase().trim();
  if (text == "") return null;
  bool yes = _yesPhrases.any((phrase) => _containsPhrase(text, phrase));
  bool no = _noPhrases.any((phrase) => _containsPhrase(text, phrase));
  if (yes == no) return null;
  return yes;
}
