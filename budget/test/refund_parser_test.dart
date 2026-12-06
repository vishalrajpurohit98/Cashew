import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:flutter_test/flutter_test.dart';

DetectedPayment? read(String text) => parsePaymentMessage(
    text: text, time: DateTime(2026, 12, 5), source: "SMS", id: "r");

void main() {
  test("refunds are money back, not income", () {
    DetectedPayment? p = read(
        "Refund of Rs 450.00 from ZOMATO has been credited to your A/c XX1234 on 05-12-26.");
    expect(p!.isDebit, false);
    expect(p.kind, "refund");
    expect(p.isRefund, true);
    expect(p.amount, 450);
    expect(p.merchant?.toLowerCase(), "zomato");

    DetectedPayment? myntra = read(
        "Your refund of Rs.899 for order with Myntra is processed and credited to a/c XX1234.");
    expect(myntra!.kind, "refund");
    expect(myntra.merchant, "Myntra");

    DetectedPayment? reversal = read(
        "Rs 1,200 reversed to your A/c XX1234 by Amazon Pay. Txn failed earlier.");
    expect(reversal, isNull, reason: "failed-transaction messages are ignored");

    DetectedPayment? reversed = read(
        "INR 1,200.00 credited to A/c XX1234: reversal of UPI txn to Amazon.");
    expect(reversed!.kind, "refund");
  });

  test("cashback", () {
    DetectedPayment? p = read(
        "Cashback of Rs 25 credited to your account XX1234 from PhonePe.");
    expect(p!.kind, "cashback");
    expect(p.isRefund, true);
  });

  test("ordinary payments have no kind", () {
    expect(read("Rs 500 debited from A/c XX1234 to Swiggy")!.kind, isNull);
    expect(read("Rs 50,000 credited to A/c XX1234 from ACME LTD salary")!.kind,
        isNull);
    // A debit mentioning a refund policy is still a debit
    expect(read("Rs 300 debited from A/c XX1234 to Uber")!.isRefund, false);
  });

  test("kind survives saving and merging", () {
    DetectedPayment p = read("Refund of Rs 450 from Zomato credited to A/c XX1234")!;
    expect(DetectedPayment.fromJson(p.toJson()).kind, "refund");
    expect(mergeDuplicates([p]).first.kind, "refund");
  });
}
