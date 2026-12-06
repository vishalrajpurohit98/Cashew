// Reads bank SMS and UPI app notifications and pulls out a payment:
// amount, money in or out, who it was paid to or received from, and the
// account or card digits. Pure Dart, so it can be tested without a phone.

class DetectedPayment {
  DetectedPayment({
    required this.id,
    required this.amount,
    required this.isDebit,
    required this.time,
    required this.source,
    required this.text,
    this.merchant,
    this.accountDigits,
    this.bank,
    this.kind,
  });

  final String id;
  final double amount;
  // true: money out (expense); false: money in
  final bool isDebit;
  final DateTime time;
  // "SMS" or the app's name, e.g. "Google Pay"
  final String source;
  final String text;
  final String? merchant;
  // Last digits of the account or card, e.g. "1234"
  final String? accountDigits;
  // Bank named in the message, e.g. "Kotak"
  final String? bank;
  // "refund" or "cashback" for money coming back; null otherwise
  final String? kind;

  bool get isRefund => kind != null && !isDebit;

  Map<String, dynamic> toJson() => {
        "id": id,
        "amount": amount,
        "isDebit": isDebit,
        "time": time.millisecondsSinceEpoch,
        "source": source,
        "text": text,
        "merchant": merchant,
        "accountDigits": accountDigits,
        "bank": bank,
        if (kind != null) "kind": kind,
      };

  static DetectedPayment fromJson(Map<String, dynamic> json) => DetectedPayment(
        id: json["id"],
        amount: (json["amount"] as num).toDouble(),
        isDebit: json["isDebit"] == true,
        time: DateTime.fromMillisecondsSinceEpoch(json["time"]),
        source: json["source"] ?? "SMS",
        text: json["text"] ?? "",
        merchant: json["merchant"],
        accountDigits: json["accountDigits"],
        bank: json["bank"],
        kind: json["kind"],
      );
}

final RegExp _refundWords = RegExp(
  r"\b(refund(ed)?|reversal|reversed|reverted|chargeback)\b",
  caseSensitive: false,
);
final RegExp _cashbackWords = RegExp(r"\bcash ?back\b", caseSensitive: false);

const Map<String, String> captureAppNames = {
  "com.google.android.apps.nbu.paisa.user": "Google Pay",
  "com.phonepe.app": "PhonePe",
  "net.one97.paytm": "Paytm",
  "in.org.npci.upiapp": "BHIM",
  "com.dreamplug.androidapp": "CRED",
  "com.mobikwik_new": "MobiKwik",
  "in.amazon.mShop.android.shopping": "Amazon Pay",
  "com.whatsapp": "WhatsApp",
  "com.msf.kbank.mobile": "Kotak",
  "com.snapwork.hdfc": "HDFC Bank",
  "com.sbi.lotusintouch": "SBI YONO",
  "com.csam.icici.bank.imobile": "ICICI iMobile",
  "com.axis.mobile": "Axis Mobile",
  "com.bankofbaroda.mconnect": "Bank of Baroda",
  "com.freecharge.android": "Freecharge",
  "com.google.android.apps.messaging": "Messages",
};

const List<String> _banks = [
  "Kotak",
  "HDFC",
  "ICICI",
  "SBI",
  "Axis",
  "Yes Bank",
  "IDFC",
  "IndusInd",
  "Federal",
  "Bank of Baroda",
  "PNB",
  "Canara",
  "Union Bank",
  "AU Bank",
  "RBL",
  "Paytm Payments Bank",
  "Airtel Payments Bank",
  "OneCard",
  "Amex",
  "Citi",
  "Standard Chartered",
];

// Not a completed payment: OTPs, reminders, offers, failed or future debits,
// and credit card bill payments (those are handled by Pay bill)
final RegExp _ignore = RegExp(
  r"\botp\b|one time password|verification code|will be (debited|credited)|"
  r"is due|due (on|by|date)|minimum (amount|due)|total due|statement|"
  r"\brequest(ed)?\b|collect request|has requested|failed|declined|"
  r"unsuccessful|not (been )?processed|towards your (credit )?card|"
  r"received towards|payment .{0,40}received .{0,20}card|pre-?approved|"
  r"loan offer|offer|cashback of upto|win |congratulations|"
  r"\bmandate\b|autopay (setup|registered)|e-?mandate",
  caseSensitive: false,
);

final RegExp _amount = RegExp(
  r"(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)",
  caseSensitive: false,
);
// SBI style: "debited by 120.0" with no currency word
final RegExp _amountAfterVerb = RegExp(
  r"(?:debited|credited|spent|sent|paid|received)\s+(?:by|for|with|of)?\s*(?:rs\.?|inr|₹)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)",
  caseSensitive: false,
);

final RegExp _debitWords = RegExp(
  r"\b(debited|spent|sent|paid|withdrawn|withdrawal|purchase|deducted|"
  r"transferred to|txn of|used at|charged)\b",
  caseSensitive: false,
);
final RegExp _creditWords = RegExp(
  r"\b(credited|received|deposited|refund(ed)?|cashback|added to your)\b",
  caseSensitive: false,
);

final RegExp _digits = RegExp(
  r"(?:a/?c|acct|account|card|ac)\s*(?:no\.?|number|ending|ending with)?\s*[:\-]?\s*[x*•.]*\s*([0-9]{3,6})\b",
  caseSensitive: false,
);
final RegExp _digitsLoose =
    RegExp(r"(?:x{2,}|\*{2,}|•{2}\s?)([0-9]{3,6})\b", caseSensitive: false);

double? _number(String raw) => double.tryParse(raw.replaceAll(",", ""));

String _tidyName(String raw) {
  String name = raw
      .replaceAll(RegExp(r"\s+"), " ")
      .replaceAll(RegExp(r"^[\s:,\-]+|[\s:,.\-]+$"), "")
      .trim();
  // "zomato@hdfcbank" -> "zomato"; "paytm.s1abcd@pty" stays readable
  if (name.contains("@")) name = name.split("@").first;
  name = name.replaceAll(RegExp(r"[._]+"), " ").trim();
  if (name.length > 40) name = name.substring(0, 40).trim();
  // ALL CAPS -> Title Case
  if (name == name.toUpperCase() && RegExp(r"[A-Z]").hasMatch(name)) {
    name = name
        .toLowerCase()
        .split(" ")
        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join(" ");
  } else if (name.isNotEmpty && name == name.toLowerCase()) {
    // all lower case (UPI IDs) -> Title Case
    name = name
        .split(" ")
        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join(" ");
  }
  return name;
}

// Words that end a merchant name
const String _stop =
    r"(?=\s+(?:on|via|ref\w*|upi|avl|avbl|bal|not|using|with|from|is|has|thru|through|dated|at\s+\d)\b|[.;,\n(]|$)";

String? _merchant(String text, bool isDebit) {
  // A UPI ID names the payee best: "to zomato@hdfcbank", "from a.b@okaxis"
  RegExp vpa = RegExp(
      (isDebit ? r"\b(?:to|paid to|sent to)" : r"\b(?:from|by)") +
          r"\s+(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9._\-]*@[A-Za-z]+)",
      caseSensitive: false);
  RegExpMatch? upiId = vpa.firstMatch(text);
  if (upiId != null) {
    String name = _tidyName(upiId.group(1)!);
    // Merchant QR codes ("paytmqr28100505@paytm") aren't readable names
    if (name.length >= 2 && !RegExp(r"[0-9]{5,}").hasMatch(name)) return name;
  }
  List<RegExp> patterns = isDebit
      ? [
          RegExp(r"UPI/P2[MA]/[0-9]+/([^/\n]+)", caseSensitive: false),
          RegExp(r";\s*([A-Za-z][A-Za-z0-9 &.'\-]{1,40}?)\s+credited",
              caseSensitive: false),
          RegExp(
              r"\b(?:to|at|trf to|paid to|sent to|towards|for)\s+(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9 &.'@_\-]{1,40}?)" +
                  _stop,
              caseSensitive: false),
          RegExp(r"\bon\s+([A-Z][A-Z0-9 &.'\-]{2,40}?)" + _stop),
        ]
      : [
          RegExp(
              r"\b(?:from|by)\s+(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9 &.'@_\-]{1,40}?)" +
                  _stop,
              caseSensitive: false),
          // Refunds: "refund for your order with Myntra"
          RegExp(
              r"\border\s+(?:with|from|on|at)\s+([A-Za-z0-9][A-Za-z0-9 &.'\-]{1,40}?)" +
                  _stop,
              caseSensitive: false),
        ];
  for (RegExp pattern in patterns) {
    for (RegExpMatch match in pattern.allMatches(text)) {
      String name = _tidyName(match.group(1) ?? "");
      String lower = name.toLowerCase();
      if (name.length < 2) continue;
      // Not a name: dates, digits, bank words, "your account"
      if (RegExp(r"^[0-9\s/:\-]+$").hasMatch(name)) continue;
      if (RegExp(
              r"^(your|you|a/?c|ac|acct|account|card|bank|upi|rs|inr|the|self|date|beneficiary|mobile)\b")
          .hasMatch(lower)) continue;
      if (_banks.any((b) => lower == b.toLowerCase())) continue;
      return name;
    }
  }
  return null;
}

String? _bankIn(String text) {
  String lower = text.toLowerCase();
  for (String bank in _banks) {
    if (RegExp(r"\b" + RegExp.escape(bank.toLowerCase()) + r"\b")
        .hasMatch(lower)) return bank;
  }
  return null;
}

/// A payment in [text], or null if it isn't a completed payment
DetectedPayment? parsePaymentMessage({
  required String text,
  required DateTime time,
  required String source,
  required String id,
  String title = "",
}) {
  String all = (title.trim().isEmpty ? "" : title.trim() + ". ") + text.trim();
  if (all.isEmpty || _ignore.hasMatch(all)) return null;

  RegExpMatch? debit = _debitWords.firstMatch(all);
  RegExpMatch? credit = _creditWords.firstMatch(all);
  if (debit == null && credit == null) return null;
  // Whichever is mentioned first decides (ICICI: "debited ... X credited")
  bool isDebit =
      credit == null || (debit != null && debit.start < credit.start);

  double? amount;
  RegExpMatch? amountMatch = _amount.firstMatch(all);
  if (amountMatch != null) amount = _number(amountMatch.group(1)!);
  if (amount == null) {
    RegExpMatch? alt = _amountAfterVerb.firstMatch(all);
    if (alt != null) amount = _number(alt.group(1)!);
  }
  if (amount == null || amount <= 0) return null;

  String? digits = _digits.firstMatch(all)?.group(1) ??
      _digitsLoose.firstMatch(all)?.group(1);

  String? merchant = _merchant(all, isDebit);
  // Notifications often have the payee as the title ("Zomato")
  if (merchant == null && title.trim().isNotEmpty) {
    String t = title.trim();
    if (!_amount.hasMatch(t) &&
        !_debitWords.hasMatch(t) &&
        !_creditWords.hasMatch(t) &&
        t.length <= 40) merchant = _tidyName(t);
  }

  return DetectedPayment(
    id: id,
    amount: amount,
    isDebit: isDebit,
    time: time,
    source: source,
    text: all,
    merchant: merchant,
    accountDigits: digits,
    bank: _bankIn(all),
    kind: isDebit
        ? null
        : _refundWords.hasMatch(all)
            ? "refund"
            : _cashbackWords.hasMatch(all)
                ? "cashback"
                : null,
  );
}

/// Bank and payment SMS come from short codes like "VM-KOTAKB", not
/// personal phone numbers
bool looksLikeBankSender(String address) =>
    RegExp(r"[A-Za-z]").hasMatch(address) &&
    !RegExp(r"^\+?[0-9 ]{8,}$").hasMatch(address);

/// The same payment often arrives as an SMS and an app notification: keep
/// one (the SMS, which names the account) and borrow the other's payee
List<DetectedPayment> mergeDuplicates(List<DetectedPayment> payments,
    {Duration window = const Duration(minutes: 10)}) {
  List<DetectedPayment> sorted = [...payments]..sort((a, b) =>
      (a.source == "SMS" ? 0 : 1).compareTo(b.source == "SMS" ? 0 : 1));
  List<DetectedPayment> kept = [];
  for (DetectedPayment p in sorted) {
    int index = kept.indexWhere((k) =>
        k.isDebit == p.isDebit &&
        (k.amount - p.amount).abs() < 0.01 &&
        k.time.difference(p.time).abs() <= window &&
        // Two SMS about the same amount from the same account are two payments
        !(k.source == p.source && k.id != p.id));
    if (index == -1) {
      kept.add(p);
    } else if (kept[index].merchant == null && p.merchant != null) {
      DetectedPayment k = kept[index];
      kept[index] = DetectedPayment(
        id: k.id,
        amount: k.amount,
        isDebit: k.isDebit,
        time: k.time,
        source: k.source,
        text: k.text,
        merchant: p.merchant,
        accountDigits: k.accountDigits ?? p.accountDigits,
        bank: k.bank ?? p.bank,
        kind: k.kind ?? p.kind,
      );
    }
  }
  kept.sort((a, b) => b.time.compareTo(a.time));
  return kept;
}

/// Auto-category rules: the category of the longest rule word found in
/// [text] (exact rules must match the whole text). Returns the rule's
/// category key, or null.
String? matchCategoryRule(
    String text, List<({String word, String categoryPk, bool exact})> rules) {
  String lower = text.toLowerCase().trim();
  if (lower.isEmpty) return null;
  ({String word, String categoryPk, bool exact})? best;
  for (var rule in rules) {
    String word = rule.word.toLowerCase().trim();
    if (word.length < 2) continue;
    bool hit = rule.exact
        ? lower == word
        : RegExp(r"(^|[^a-z0-9])" + RegExp.escape(word) + r"($|[^a-z0-9])")
                .hasMatch(lower) ||
            (word.length >= 5 && lower.contains(word));
    if (hit && (best == null || word.length > best.word.length)) best = rule;
  }
  return best?.categoryPk;
}
