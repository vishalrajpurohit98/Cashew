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

  @override
  String toString() =>
      "AiDraftTransaction(${isIncome ? "+" : "-"}$amount, $title, $category, $account, $date)";
}

class AiAssistantReply {
  const AiAssistantReply({required this.message, required this.transactions});

  /// Text to show (and speak) to the user
  final String message;
  final List<AiDraftTransaction> transactions;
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

  return """
You are the assistant inside a personal expense tracker. The user tells you
about money they spent or received, in English, Hindi or Hinglish (for example
"Spent 300 at Zomato", "Zomato 500", "zomato pe 300 kharch kiye",
"kal petrol 1200", "got salary 50000", "uber 150 and chai 20").

Turn each payment they mention into a transaction. Answer with JSON only:
{
  "message": "short, friendly reply in the user's language style",
  "transactions": [
    {
      "amount": 300,
      "type": "expense",
      "title": "Zomato",
      "category": "Dining",
      "subcategory": null,
      "account": null,
      "date": "${_dateString(today)}",
      "note": ""
    }
  ]
}

Rules:
- amount: a positive number only, no currency symbol. "1.5k" = 1500, "2 lakh" = 200000.
- type: "expense" for money spent or paid, "income" for money received.
- title: the merchant, person or short description, in Title Case (Zomato, Uber, Petrol). Keep it short.
- category: choose the closest from the list below, using its exact name.
  Food delivery and restaurants (Zomato, Swiggy) go to the food or dining category.
  Use a subcategory only if one clearly fits, with its exact name.
  If nothing fits, use null.
- account: only when the user names an account or card (for example "on HDFC card"),
  using the exact name from the list. Otherwise null.
- date: YYYY-MM-DD. Today is ${_dateString(today)} (${_weekdays[today.weekday - 1]}).
  "yesterday"/"kal" (about the past) = the day before; "parso" = 2 days ago;
  a weekday name = its most recent past date. Default to today.
- If the user says nothing about money to record (a question, greeting or
  something unclear), return "transactions": [] and answer or ask briefly in "message".
- If the amount is missing, return no transaction and ask for the amount.
- Never invent payments the user did not mention.
- The "message" should briefly describe what you understood, for example
  "Zomato, 300 under Food. Shall I add it?"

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
      ));
    }
  }

  String message = _cleanText(json["message"] ?? json["reply"]) ??
      (drafts.isEmpty ? "Sorry, I didn't get that. Try again?" : "");
  return AiAssistantReply(message: message, transactions: drafts);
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
