import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:flutter_test/flutter_test.dart';

DetectedPayment? sms(String text) => parsePaymentMessage(
    text: text, time: DateTime(2026, 12, 3, 10), source: "SMS", id: text);

void main() {
  group('bank SMS', () {
    test('Kotak UPI sent', () {
      var p = sms(
          "Sent Rs.500.00 from Kotak Bank AC X1234 to zomato@hdfcbank on 03-12-26.UPI Ref 123456789012. Not you, https://kotak.com/KBANKT/Fraud")!;
      expect(p.amount, 500);
      expect(p.isDebit, isTrue);
      expect(p.merchant, "Zomato");
      expect(p.accountDigits, "1234");
      expect(p.bank, "Kotak");
    });
    test('Kotak UPI received', () {
      var p = sms(
          "Received Rs.1,000.00 in your Kotak Bank AC X1234 from rahul.sharma@okaxis on 03-12-26.UPI Ref:334455667788.")!;
      expect(p.amount, 1000);
      expect(p.isDebit, isFalse);
      expect(p.merchant, "Rahul Sharma");
    });
    test('HDFC UPI sent, multi-line', () {
      var p = sms(
          "Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 03/12/26\nRef 334455667788\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808")!;
      expect(p.amount, 250);
      expect(p.merchant, "Swiggy");
      expect(p.accountDigits, "1234");
      expect(p.bank, "HDFC");
    });
    test('HDFC credit card spend', () {
      var p = sms(
          "Spent Rs.1,299.00 On HDFC Bank Card 5678 At AMAZON PAY INDIA On 2026-12-03:10:15:22.Not You? To Block+Reissue Call 18002586161/SMS BLOCK CC 5678 to 7308080808")!;
      expect(p.amount, 1299);
      expect(p.isDebit, isTrue);
      expect(p.merchant, "Amazon Pay India");
      expect(p.accountDigits, "5678");
    });
    test('SBI UPI debit without Rs', () {
      var p = sms(
          "Dear UPI user A/C X1234 debited by 120.0 on date 03Dec26 trf to METRO RAIL Refno 334455667788. If not u? call 1800111109. -SBI")!;
      expect(p.amount, 120);
      expect(p.isDebit, isTrue);
      expect(p.merchant, "Metro Rail");
      expect(p.bank, "SBI");
    });
    test('ICICI debit names the payee as credited', () {
      var p = sms(
          "ICICI Bank Acct XX123 debited for Rs 89.00 on 03-Dec-26; BIGBASKET credited. UPI:334455667788. Call 18002662 for dispute.")!;
      expect(p.amount, 89);
      expect(p.isDebit, isTrue);
      expect(p.merchant, "Bigbasket");
    });
    test('ICICI card, available limit is not the amount', () {
      var p = sms(
          "INR 2,500.00 spent using ICICI Bank Card XX9876 on 03-Dec-26 on IRCTC. Avl Limit: INR 47,500.00. If not you, call 1800 2662")!;
      expect(p.amount, 2500);
      expect(p.merchant, "Irctc");
      expect(p.accountDigits, "9876");
    });
    test('Axis UPI P2M', () {
      var p = sms(
          "INR 450.00 debited\nA/c no. XX1234\n03-12-26, 10:20:11\nUPI/P2M/334455667788/UBER INDIA\nNot you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank")!;
      expect(p.amount, 450);
      expect(p.merchant, "Uber India");
      expect(p.accountDigits, "1234");
    });
  });

  group('ignored messages', () {
    for (String text in [
      "123456 is your OTP for txn of Rs.500 at AMAZON. Do not share it with anyone.",
      "Your a/c XX1234 will be debited Rs 1000 on 05-12 for SIP.",
      "Rs.4,520.00 is due on your HDFC Credit Card ending 5678 by 10-12-26.",
      "Payment of Rs 5,000 received towards your credit card ending 5678. Thank you.",
      "Rahul has requested Rs.200 from you on Google Pay.",
      "Your txn of Rs.300 at SWIGGY failed. Amount will be refunded if debited.",
      "Get a pre-approved loan of Rs 5,00,000 at 10.5%!",
      "Hi, your order is on the way.",
    ]) {
      test(text.length > 30 ? text.substring(0, 30) : text,
          () => expect(sms(text), isNull));
    }
  });

  group('UPI app notifications', () {
    test('Google Pay', () {
      var p = parsePaymentMessage(
          title: "Zomato",
          text: "₹350.00 paid to Zomato",
          time: DateTime(2026, 12, 3),
          source: "Google Pay",
          id: "g1")!;
      expect(p.amount, 350);
      expect(p.isDebit, isTrue);
      expect(p.merchant, "Zomato");
    });
    test('PhonePe received', () {
      var p = parsePaymentMessage(
          title: "Received ₹500",
          text: "Received ₹500 from Rahul Sharma",
          time: DateTime(2026, 12, 3),
          source: "PhonePe",
          id: "p1")!;
      expect(p.isDebit, isFalse);
      expect(p.merchant, "Rahul Sharma");
    });
    test('Paytm paid', () {
      var p = parsePaymentMessage(
          text: "Paid Rs.50 to Chai Point",
          time: DateTime(2026, 12, 3),
          source: "Paytm",
          id: "t1")!;
      expect(p.amount, 50);
      expect(p.merchant, "Chai Point");
    });
  });

  test('bank senders vs people', () {
    expect(looksLikeBankSender("VM-KOTAKB"), isTrue);
    expect(looksLikeBankSender("JD-SBIUPI-S"), isTrue);
    expect(looksLikeBankSender("+919876543210"), isFalse);
  });

  test('SMS and notification for the same payment become one', () {
    DateTime t = DateTime(2026, 12, 3, 10);
    var a = parsePaymentMessage(
        text: "Sent Rs.350.00 from Kotak Bank AC X1234 on 03-12-26.UPI Ref 1",
        time: t,
        source: "SMS",
        id: "s")!;
    var b = parsePaymentMessage(
        title: "Zomato",
        text: "₹350 paid to Zomato",
        time: t.add(Duration(minutes: 1)),
        source: "Google Pay",
        id: "g")!;
    var c = parsePaymentMessage(
        text: "Sent Rs.350.00 from Kotak Bank AC X1234 to ola@ybl.UPI Ref 2",
        time: t.add(Duration(minutes: 2)),
        source: "SMS",
        id: "s2")!;
    var merged = mergeDuplicates([b, a, c]);
    expect(merged.length, 2);
    var first = merged.firstWhere((p) => p.id == "s");
    expect(first.merchant, "Zomato");
    expect(first.accountDigits, "1234");
  });

  test('auto-category rules pick the longest word', () {
    var rules = [
      (word: "zomato", categoryPk: "dining", exact: false),
      (word: "uber", categoryPk: "travel", exact: false),
      (word: "uber eats", categoryPk: "dining", exact: false),
      (word: "metro", categoryPk: "metro", exact: false),
    ];
    expect(matchCategoryRule("Zomato", rules), "dining");
    expect(matchCategoryRule("Uber India", rules), "travel");
    expect(matchCategoryRule("UBER EATS ORDER", rules), "dining");
    expect(matchCategoryRule("Metro Rail", rules), "metro");
    expect(matchCategoryRule("Swiggy", rules), isNull);
    expect(matchCategoryRule("Suberb store", rules), isNull);
  });
}
