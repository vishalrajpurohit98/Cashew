// Bills from SMS: "Your HDFC Credit Card XX1234 statement: total due
// Rs 12,340, min due Rs 620, due by 15-Dec-26", electricity, phone,
// broadband, gas, insurance and EMI reminders. Also notices that a bill
// was paid, so its reminders stop. Pure Dart, so it can be tested.

enum BillKind {
  creditCard,
  electricity,
  phone,
  broadband,
  gas,
  water,
  insurance,
  loan,
  other
}

const Map<BillKind, String> billKindNames = {
  BillKind.creditCard: "Credit card bill",
  BillKind.electricity: "Electricity bill",
  BillKind.phone: "Phone bill",
  BillKind.broadband: "Broadband bill",
  BillKind.gas: "Gas bill",
  BillKind.water: "Water bill",
  BillKind.insurance: "Insurance premium",
  BillKind.loan: "Loan EMI",
  BillKind.other: "Bill",
};

class DetectedBill {
  DetectedBill({
    required this.id,
    required this.kind,
    required this.name,
    required this.amount,
    required this.dueDate,
    required this.received,
    required this.text,
    this.minimumDue,
    this.accountDigits,
    this.paid = false,
  });

  final String id;
  final BillKind kind;

  /// e.g. "HDFC card XX1234", "Airtel", "BESCOM"
  final String name;
  final double amount;
  final double? minimumDue;
  final DateTime dueDate;
  final DateTime received;
  final String text;
  final String? accountDigits;
  final bool paid;

  /// Bills for the same thing and due date are the same bill
  String get sameBillKey =>
      kind.name +
      "|" +
      (accountDigits ?? name.toLowerCase()) +
      "|" +
      dueDate.year.toString() +
      "-" +
      dueDate.month.toString() +
      "-" +
      dueDate.day.toString();

  DetectedBill copyWith({bool? paid}) => DetectedBill(
        id: id,
        kind: kind,
        name: name,
        amount: amount,
        minimumDue: minimumDue,
        dueDate: dueDate,
        received: received,
        text: text,
        accountDigits: accountDigits,
        paid: paid ?? this.paid,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "kind": kind.name,
        "name": name,
        "amount": amount,
        "minimumDue": minimumDue,
        "dueDate": dueDate.millisecondsSinceEpoch,
        "received": received.millisecondsSinceEpoch,
        "text": text,
        "accountDigits": accountDigits,
        "paid": paid,
      };

  static DetectedBill fromJson(Map<String, dynamic> json) => DetectedBill(
        id: json["id"],
        kind: BillKind.values.firstWhere((k) => k.name == json["kind"],
            orElse: () => BillKind.other),
        name: json["name"] ?? "Bill",
        amount: (json["amount"] as num).toDouble(),
        minimumDue: (json["minimumDue"] as num?)?.toDouble(),
        dueDate: DateTime.fromMillisecondsSinceEpoch(json["dueDate"]),
        received: DateTime.fromMillisecondsSinceEpoch(json["received"]),
        text: json["text"] ?? "",
        accountDigits: json["accountDigits"],
        paid: json["paid"] == true,
      );
}

const List<String> _monthShort = [
  "jan",
  "feb",
  "mar",
  "apr",
  "may",
  "jun",
  "jul",
  "aug",
  "sep",
  "oct",
  "nov",
  "dec",
];

final RegExp _money = RegExp(
    r"(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)",
    caseSensitive: false);

double? _number(String raw) => double.tryParse(raw.replaceAll(",", ""));

/// Words that say a bill is waiting to be paid
final RegExp _billWords = RegExp(
  r"\b(due|payable|pay by|last date|bill (amount|generated|of|for|is)|"
  r"statement|amount due|outstanding|premium|emi)\b",
  caseSensitive: false,
);

/// Not a bill reminder: OTPs, offers, and payments already made
final RegExp _notABill = RegExp(
  r"\botp\b|verification code|cashback|offer|win |congratulations|"
  r"pre-?approved|\bloan offer\b|has been (paid|received)|"
  r"(payment|amount) of .{0,30}(received|credited|successful)|"
  r"thank you for (your |the )?payment|successfully paid|is paid|"
  r"(debited|deducted) (from|for)",
  caseSensitive: false,
);

/// A payment towards a bill: "Payment of Rs 12,340 received towards your
/// credit card XX1234", "Thank you for paying your Airtel bill"
final RegExp _billPaid = RegExp(
  r"(payment|amount) of .{0,40}(received|credited) .{0,30}(card|bill|account)|"
  r"received towards|thank you for (your |the )?payment|"
  r"thank you for paying|bill .{0,20}(has been )?paid|successfully paid",
  caseSensitive: false,
);

final RegExp _cardDigits = RegExp(
    r"(?:card|a/?c|account|ac)\s*(?:no\.?|number|ending|ending with)?\s*[:\-]?\s*[x*•.]*\s*([0-9]{4})\b",
    caseSensitive: false);

const Map<String, BillKind> _providers = {
  // Electricity
  "bescom": BillKind.electricity, "msedcl": BillKind.electricity,
  "mahadiscom": BillKind.electricity, "tata power": BillKind.electricity,
  "adani electricity": BillKind.electricity, "bses": BillKind.electricity,
  "tneb": BillKind.electricity, "tangedco": BillKind.electricity,
  "kseb": BillKind.electricity, "cesc": BillKind.electricity,
  "uppcl": BillKind.electricity, "torrent power": BillKind.electricity,
  "tsspdcl": BillKind.electricity, "apspdcl": BillKind.electricity,
  "wbsedcl": BillKind.electricity, "pspcl": BillKind.electricity,
  "jvvnl": BillKind.electricity, "electricity": BillKind.electricity,
  // Phone
  "airtel": BillKind.phone, "jio": BillKind.phone, "vodafone": BillKind.phone,
  "vi ": BillKind.phone, "bsnl": BillKind.phone, "postpaid": BillKind.phone,
  // Broadband
  "act fibernet": BillKind.broadband, "broadband": BillKind.broadband,
  "fiber": BillKind.broadband, "hathway": BillKind.broadband,
  // Gas
  "indraprastha gas": BillKind.gas, "igl": BillKind.gas, "mgl": BillKind.gas,
  "mahanagar gas": BillKind.gas, "piped gas": BillKind.gas, "png": BillKind.gas,
  // Water
  "water": BillKind.water, "bwssb": BillKind.water,
  // Insurance and loans
  "premium": BillKind.insurance, "policy": BillKind.insurance,
  "lic": BillKind.insurance, "emi": BillKind.loan, "loan": BillKind.loan,
};

const Map<String, String> _providerNames = {
  "bescom": "BESCOM",
  "msedcl": "MSEDCL",
  "mahadiscom": "MSEDCL",
  "tata power": "Tata Power",
  "adani electricity": "Adani Electricity",
  "bses": "BSES",
  "tneb": "TNEB",
  "tangedco": "TANGEDCO",
  "kseb": "KSEB",
  "cesc": "CESC",
  "uppcl": "UPPCL",
  "torrent power": "Torrent Power",
  "tsspdcl": "TSSPDCL",
  "apspdcl": "APSPDCL",
  "wbsedcl": "WBSEDCL",
  "pspcl": "PSPCL",
  "jvvnl": "JVVNL",
  "airtel": "Airtel",
  "jio": "Jio",
  "vodafone": "Vi",
  "vi ": "Vi",
  "bsnl": "BSNL",
  "act fibernet": "ACT Fibernet",
  "hathway": "Hathway",
  "indraprastha gas": "IGL",
  "igl": "IGL",
  "mgl": "MGL",
  "mahanagar gas": "MGL",
  "bwssb": "BWSSB",
  "lic": "LIC",
};

const List<String> _banks = [
  "HDFC",
  "ICICI",
  "SBI",
  "Axis",
  "Kotak",
  "IDFC",
  "Yes Bank",
  "IndusInd",
  "AU",
  "RBL",
  "Federal",
  "OneCard",
  "Amex",
  "American Express",
  "Standard Chartered",
  "HSBC",
  "Citi",
  "BOB",
  "Bank of Baroda",
  "PNB",
];

String? _bank(String text) {
  for (String bank in _banks)
    if (RegExp(r"\b" + RegExp.escape(bank) + r"\b", caseSensitive: false)
        .hasMatch(text)) return bank;
  return null;
}

/// The due date in [text]. A date without a year is the next one after
/// [received].
DateTime? parseDueDate(String text, DateTime received) {
  String lower = text.toLowerCase();
  // Look after "due"/"pay by"/"last date" first, then anywhere
  int start = RegExp(r"due|pay by|payable by|last date|before")
          .firstMatch(lower)
          ?.start ??
      0;
  for (String part in [lower.substring(start), lower]) {
    DateTime? date = _firstDate(part, received);
    if (date != null) return date;
  }
  return null;
}

DateTime? _firstDate(String text, DateTime received) {
  int year(String? raw) {
    if (raw == null) return -1;
    int y = int.parse(raw);
    return y < 100 ? 2000 + y : y;
  }

  DateTime? build(int day, int month, int y) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    if (y == -1) {
      DateTime guess = DateTime(received.year, month, day);
      // Without a year, the next such date (allowing a reminder sent late)
      if (guess.isBefore(DateTime(received.year, received.month, received.day)
          .subtract(Duration(days: 20))))
        guess = DateTime(received.year + 1, month, day);
      return guess;
    }
    return DateTime(y, month, day);
  }

  // 15-12-2026, 15/12/26, 15.12.2026
  RegExpMatch? numeric =
      RegExp(r"\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b").firstMatch(text);
  // 15-Dec-26, 15 Dec 2026, 15th Dec, 15 december
  RegExpMatch? dayMonth = RegExp(
          r"\b(\d{1,2})(?:st|nd|rd|th)?[\s\-/]*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[\s,\-/]*(\d{2,4})?\b")
      .firstMatch(text);
  // Dec 15, 2026
  RegExpMatch? monthDay = RegExp(
          r"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s*(\d{4}))?\b")
      .firstMatch(text);
  List<(int, DateTime?)> found = [
    if (numeric != null)
      (
        numeric.start,
        build(int.parse(numeric.group(1)!), int.parse(numeric.group(2)!),
            year(numeric.group(3)))
      ),
    if (dayMonth != null)
      (
        dayMonth.start,
        build(
            int.parse(dayMonth.group(1)!),
            _monthShort.indexOf(dayMonth.group(2)!) + 1,
            year(dayMonth.group(3)))
      ),
    if (monthDay != null)
      (
        monthDay.start,
        build(
            int.parse(monthDay.group(2)!),
            _monthShort.indexOf(monthDay.group(1)!) + 1,
            year(monthDay.group(3)))
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  for (var (_, date) in found) if (date != null) return date;
  return null;
}

/// A bill reminder in [text], or null
DetectedBill? parseBillMessage({
  required String text,
  required DateTime time,
  required String id,
  String sender = "",
}) {
  String all = text.trim();
  if (all.isEmpty || !_billWords.hasMatch(all) || _notABill.hasMatch(all))
    return null;
  String lower = all.toLowerCase() + " ";

  // The bill amount: "total due", "amount due", "bill amount", else the
  // first amount that isn't the minimum due
  double? amount;
  double? minimum;
  RegExpMatch? minMatch = RegExp(
          r"min(?:imum)?\.?\s*(?:amount\s*|amt\.?\s*)?(?:due|payable)?\s*(?:of|is|:|-)?\s*(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)",
          caseSensitive: false)
      .firstMatch(all);
  if (minMatch != null) minimum = _number(minMatch.group(1)!);
  RegExpMatch? totalMatch = RegExp(
          r"(?:total|amount|bill|outstanding|premium|emi)\s*(?:amount\s*|amt\.?\s*)?(?:due|payable|of|is|:)?\s*(?:of|is|:|-)?\s*(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)",
          caseSensitive: false)
      .firstMatch(all);
  if (totalMatch != null &&
      (minMatch == null || totalMatch.start != minMatch.start))
    amount = _number(totalMatch.group(1)!);
  if (amount == null) {
    for (RegExpMatch m in _money.allMatches(all)) {
      if (minMatch != null &&
          m.start >= minMatch.start &&
          m.end <= minMatch.end) continue;
      amount = _number(m.group(1)!);
      break;
    }
  }
  if (amount == null || amount <= 0) return null;

  DateTime? due = parseDueDate(all, time);
  if (due == null) return null;

  String? digits = _cardDigits.firstMatch(all)?.group(1);
  BillKind kind = BillKind.other;
  String? provider;
  if (RegExp(r"credit card|\bcard\b", caseSensitive: false).hasMatch(all)) {
    kind = BillKind.creditCard;
  } else {
    for (MapEntry<String, BillKind> entry in _providers.entries) {
      if (lower.contains(entry.key) ||
          sender.toLowerCase().contains(entry.key.trim())) {
        kind = entry.value;
        provider = _providerNames[entry.key];
        break;
      }
    }
  }
  String name;
  if (kind == BillKind.creditCard) {
    String bank = _bank(all) ?? "Credit";
    name = bank + " card" + (digits == null ? "" : " XX" + digits);
  } else {
    name = provider ?? _bank(all) ?? billKindNames[kind]!;
  }

  return DetectedBill(
    id: id,
    kind: kind,
    name: name,
    amount: amount,
    minimumDue: minimum,
    dueDate: due,
    received: time,
    text: all,
    accountDigits: digits,
  );
}

/// A message saying a bill was paid: the card digits (or provider name) and
/// amount, so the matching bill can be marked paid
({String? digits, String? name, double? amount})? parseBillPaid(String text) {
  if (!_billPaid.hasMatch(text)) return null;
  String lower = text.toLowerCase() + " ";
  String? name;
  for (String key in _providerNames.keys)
    if (lower.contains(key)) {
      name = _providerNames[key];
      break;
    }
  RegExpMatch? money = _money.firstMatch(text);
  return (
    digits: _cardDigits.firstMatch(text)?.group(1),
    name: name,
    amount: money == null ? null : _number(money.group(1)!),
  );
}
