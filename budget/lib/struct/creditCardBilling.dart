import 'dart:math';

// Bill cycle maths for credit card accounts. Plain Dart, no database or
// Flutter, so it can be tested on its own (test/credit_card_billing_test.dart).
//
// How a card works here
//  - Every month the bill is generated on the bill day (1 to 31). In a month
//    that is too short, it is generated on the last day of that month.
//  - A purchase belongs to the bill generated on or after its date, so a
//    purchase made on the bill day itself is part of that day's bill.
//  - A bill is due [bufferDays] days after it is generated.
//  - Payments and refunds are applied to the latest bill first; anything left
//    over reduces what has not been billed yet.
//  - Available limit = credit limit - everything owed (billed + unbilled).

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// The day the bill is generated in the given month
DateTime billDateInMonth(int year, int month, int billDay) {
  // DateTime normalises month 0 / 13 into the neighbouring year
  DateTime first = DateTime(year, month, 1);
  int day = min(max(billDay, 1), _daysInMonth(first.year, first.month));
  return DateTime(first.year, first.month, day);
}

/// The bill a purchase made on [date] belongs to: the first bill date that
/// is on or after it
DateTime billDateForPurchase(DateTime date, int billDay) {
  DateTime day = _dateOnly(date);
  DateTime thisMonth = billDateInMonth(day.year, day.month, billDay);
  if (!day.isAfter(thisMonth)) return thisMonth;
  return billDateInMonth(day.year, day.month + 1, billDay);
}

/// The most recent bill that has already been generated as of [today]
/// (the latest bill date strictly before today)
DateTime lastGeneratedBillDate(DateTime today, int billDay) {
  DateTime day = _dateOnly(today);
  DateTime thisMonth = billDateInMonth(day.year, day.month, billDay);
  if (thisMonth.isBefore(day)) return thisMonth;
  return billDateInMonth(day.year, day.month - 1, billDay);
}

/// The next bill to be generated as of [today] (today counts, since today's
/// purchases still go on it)
DateTime nextBillDate(DateTime today, int billDay) {
  return billDateForPurchase(today, billDay);
}

DateTime dueDateForBill(DateTime billDate, int bufferDays) {
  DateTime bill = _dateOnly(billDate);
  return DateTime(bill.year, bill.month, bill.day + max(bufferDays, 0));
}

class CardEntry {
  const CardEntry(this.date, this.amount);
  final DateTime date;

  /// Negative for purchases and fees, positive for payments and refunds
  final double amount;
}

class CreditCardStatus {
  const CreditCardStatus({
    required this.creditLimit,
    required this.totalOwed,
    required this.billedDue,
    required this.unbilled,
    required this.creditBalance,
    required this.lastBillDate,
    required this.lastBillDueDate,
    required this.nextBillDate,
    required this.nextBillDueDate,
    required this.isOverdue,
    required this.daysUntilDue,
  });

  final double creditLimit;

  /// Everything currently owed on the card (billed + unbilled)
  final double totalOwed;

  /// What is left to pay of the latest generated bill
  final double billedDue;

  /// Purchases since the latest bill, not billed yet
  final double unbilled;

  /// Money paid in beyond what is owed
  final double creditBalance;

  final DateTime lastBillDate;
  final DateTime lastBillDueDate;
  final DateTime nextBillDate;
  final DateTime nextBillDueDate;

  /// The latest bill is not fully paid and its due date has passed
  final bool isOverdue;

  /// Days from today to the due date of the latest bill (negative if overdue)
  final int daysUntilDue;

  double get availableLimit => creditLimit - totalOwed + creditBalance;

  /// Share of the limit in use, from 0 to 1
  double get usedFraction =>
      creditLimit <= 0 ? 0 : (totalOwed / creditLimit).clamp(0, 1).toDouble();
}

CreditCardStatus calculateCreditCardStatus({
  required List<CardEntry> entries,
  required double creditLimit,
  required int billDay,
  required int bufferDays,
  required DateTime today,
  int decimals = 2,
}) {
  double round(double value) {
    double factor = pow(10, decimals).toDouble();
    double rounded = (value * factor).roundToDouble() / factor;
    return rounded == 0 ? 0 : rounded; // no -0
  }

  DateTime day = _dateOnly(today);
  DateTime lastBill = lastGeneratedBillDate(day, billDay);

  double balance = 0;
  double balanceAtLastBill = 0;
  double creditsSinceLastBill = 0;
  for (CardEntry entry in entries) {
    balance += entry.amount;
    if (!_dateOnly(entry.date).isAfter(lastBill)) {
      balanceAtLastBill += entry.amount;
    } else if (entry.amount > 0) {
      creditsSinceLastBill += entry.amount;
    }
  }

  double totalOwed = round(max(0, -balance));
  double creditBalance = round(max(0, balance));
  double owedAtLastBill = max(0, -balanceAtLastBill);
  double billedDue = round(max(0, owedAtLastBill - creditsSinceLastBill));
  // Never more than what is owed in total (can happen with rounding)
  billedDue = min(billedDue, totalOwed);
  double unbilled = round(max(0, totalOwed - billedDue));

  DateTime lastDue = dueDateForBill(lastBill, bufferDays);
  DateTime next = nextBillDate(day, billDay);

  return CreditCardStatus(
    creditLimit: creditLimit,
    totalOwed: totalOwed,
    billedDue: billedDue,
    unbilled: unbilled,
    creditBalance: creditBalance,
    lastBillDate: lastBill,
    lastBillDueDate: lastDue,
    nextBillDate: next,
    nextBillDueDate: dueDateForBill(next, bufferDays),
    isOverdue: billedDue > 0 && day.isAfter(lastDue),
    daysUntilDue: DateTime.utc(lastDue.year, lastDue.month, lastDue.day)
        .difference(DateTime.utc(day.year, day.month, day.day))
        .inDays,
  );
}
