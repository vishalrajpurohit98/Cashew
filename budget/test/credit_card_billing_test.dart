import 'package:budget/struct/creditCardBilling.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime d(int y, int m, int day, [int hour = 12]) =>
      DateTime(y, m, day, hour);

  group('bill dates', () {
    test('a purchase belongs to the bill generated on or after it', () {
      // Bill day 10
      expect(billDateForPurchase(d(2026, 11, 25), 10), DateTime(2026, 12, 10));
      expect(billDateForPurchase(d(2026, 12, 9), 10), DateTime(2026, 12, 10));
      // On the bill day itself: that day's bill, even late at night
      expect(billDateForPurchase(DateTime(2026, 12, 10, 23, 59), 10),
          DateTime(2026, 12, 10));
      expect(billDateForPurchase(d(2026, 12, 11), 10), DateTime(2027, 1, 10));
      // Across the year end
      expect(billDateForPurchase(d(2026, 12, 31), 10), DateTime(2027, 1, 10));
    });

    test('a bill day past the end of a short month uses its last day', () {
      expect(billDateInMonth(2027, 2, 31), DateTime(2027, 2, 28));
      expect(billDateInMonth(2028, 2, 30), DateTime(2028, 2, 29)); // leap year
      expect(billDateInMonth(2026, 4, 31), DateTime(2026, 4, 30));
      expect(billDateInMonth(2026, 5, 31), DateTime(2026, 5, 31));
      expect(billDateForPurchase(d(2027, 2, 27), 31), DateTime(2027, 2, 28));
      expect(billDateForPurchase(d(2027, 3, 1), 31), DateTime(2027, 3, 31));
      expect(billDateInMonth(2026, 0, 15), DateTime(2025, 12, 15));
      expect(billDateInMonth(2026, 13, 15), DateTime(2027, 1, 15));
    });

    test('last generated and next bill', () {
      // Before the bill day: last bill was last month
      expect(lastGeneratedBillDate(d(2026, 12, 5), 10), DateTime(2026, 11, 10));
      // On the bill day: today's bill is still open, so the last one was last month
      expect(
          lastGeneratedBillDate(d(2026, 12, 10), 10), DateTime(2026, 11, 10));
      // After the bill day: this month's bill has been generated
      expect(
          lastGeneratedBillDate(d(2026, 12, 11), 10), DateTime(2026, 12, 10));
      expect(lastGeneratedBillDate(d(2027, 1, 3), 10), DateTime(2026, 12, 10));
      expect(nextBillDate(d(2026, 12, 10), 10), DateTime(2026, 12, 10));
      expect(nextBillDate(d(2026, 12, 11), 10), DateTime(2027, 1, 10));
    });

    test('due date is the bill date plus the buffer days', () {
      expect(
          dueDateForBill(DateTime(2026, 12, 10), 20), DateTime(2026, 12, 30));
      expect(dueDateForBill(DateTime(2026, 12, 20), 20), DateTime(2027, 1, 9));
      expect(dueDateForBill(DateTime(2027, 2, 28), 3), DateTime(2027, 3, 3));
      expect(dueDateForBill(DateTime(2026, 12, 10), 0), DateTime(2026, 12, 10));
    });
  });

  group('card status (limit 50,000, bill day 10, 20 buffer days)', () {
    CreditCardStatus status(List<CardEntry> entries, DateTime today) =>
        calculateCreditCardStatus(
          entries: entries,
          creditLimit: 50000,
          billDay: 10,
          bufferDays: 20,
          today: today,
        );

    test('a new card has its full limit', () {
      CreditCardStatus s = status([], d(2026, 12, 2));
      expect(s.totalOwed, 0);
      expect(s.billedDue, 0);
      expect(s.unbilled, 0);
      expect(s.availableLimit, 50000);
      expect(s.isOverdue, isFalse);
    });

    test('purchases are unbilled until the bill day has passed', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -3000),
        CardEntry(d(2026, 12, 10), -2000), // on the bill day
        CardEntry(d(2026, 12, 11), -500), // next cycle
      ];
      CreditCardStatus before = status(entries.sublist(0, 2), d(2026, 12, 10));
      expect(before.billedDue, 0);
      expect(before.unbilled, 5000);
      expect(before.nextBillDate, DateTime(2026, 12, 10));
      expect(before.nextBillDueDate, DateTime(2026, 12, 30));

      CreditCardStatus after = status(entries, d(2026, 12, 15));
      expect(after.billedDue, 5000);
      expect(after.unbilled, 500);
      expect(after.totalOwed, 5500);
      expect(after.availableLimit, 44500);
      expect(after.lastBillDate, DateTime(2026, 12, 10));
      expect(after.lastBillDueDate, DateTime(2026, 12, 30));
      expect(after.daysUntilDue, 15);
      expect(after.isOverdue, isFalse);
      expect(after.nextBillDate, DateTime(2027, 1, 10));
    });

    test('paying the full bill restores the limit for that amount', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 12), -500),
        CardEntry(d(2026, 12, 20), 5000), // bill paid
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 21));
      expect(s.billedDue, 0);
      expect(s.unbilled, 500);
      expect(s.availableLimit, 49500);
      expect(s.isOverdue, isFalse);
    });

    test('paying everything owed brings back the full limit', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 12), -500),
        CardEntry(d(2026, 12, 20), 5500),
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 21));
      expect(s.totalOwed, 0);
      expect(s.billedDue, 0);
      expect(s.unbilled, 0);
      expect(s.availableLimit, 50000);
    });

    test('a part payment leaves the rest of the bill due', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 20), 2000),
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 21));
      expect(s.billedDue, 3000);
      expect(s.availableLimit, 47000);
    });

    test('an unpaid bill becomes overdue after its due date', () {
      List<CardEntry> entries = [CardEntry(d(2026, 11, 25), -5000)];
      expect(status(entries, d(2026, 12, 30)).isOverdue, isFalse);
      CreditCardStatus late = status(entries, d(2026, 12, 31));
      expect(late.isOverdue, isTrue);
      expect(late.daysUntilDue, -1);
    });

    test('an unpaid older bill rolls into the next bill', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 5), -1000), // Nov bill, never paid
        CardEntry(d(2026, 11, 25), -2000), // Dec bill
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 15));
      expect(s.billedDue, 3000);
      expect(s.lastBillDueDate, DateTime(2026, 12, 30));
    });

    test('a payment made before the bill day reduces that bill', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 5), 1000),
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 15));
      expect(s.billedDue, 4000);
      expect(s.unbilled, 0);
    });

    test('a refund after the bill day goes against the bill first', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 12), -800),
        CardEntry(d(2026, 12, 14), 300), // refund
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 15));
      expect(s.billedDue, 4700);
      expect(s.unbilled, 800);
      expect(s.totalOwed, 5500);
    });

    test('paying more than owed leaves a credit balance', () {
      List<CardEntry> entries = [
        CardEntry(d(2026, 11, 25), -5000),
        CardEntry(d(2026, 12, 20), 6000),
      ];
      CreditCardStatus s = status(entries, d(2026, 12, 21));
      expect(s.totalOwed, 0);
      expect(s.creditBalance, 1000);
      expect(s.billedDue, 0);
      expect(s.unbilled, 0);
      expect(s.availableLimit, 51000);
    });

    test('spending over the limit shows a negative available limit', () {
      CreditCardStatus s =
          status([CardEntry(d(2026, 12, 1), -52000)], d(2026, 12, 2));
      expect(s.availableLimit, -2000);
      expect(s.usedFraction, 1);
    });

    test('amounts are rounded to the card\'s decimals', () {
      CreditCardStatus s = status([
        CardEntry(d(2026, 11, 25), -0.1),
        CardEntry(d(2026, 11, 26), -0.2),
      ], d(2026, 12, 15));
      expect(s.billedDue, 0.3);
      expect(s.unbilled, 0);
    });
  });
}
