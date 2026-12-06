import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:flutter_test/flutter_test.dart';

// A bank SMS can be caught as it arrives and again from the inbox: both
// must get the same id so it is offered once.
void main() {
  const String sms =
      "Rs.450.00 debited from A/c XX1234 on 06-12-26 to VPA zomato@icici. Avl Bal Rs.12,000";

  test("an SMS gets the same id however it was caught", () {
    expect(smsId(sms), smsId(sms));
    expect(smsId("  " + sms + "\n"), smsId(sms));
    expect(smsId(sms), startsWith("sms:"));
    expect(smsId(sms), isNot(smsId(sms.replaceFirst("450", "451"))));
  });

  test("the live SMS and the inbox copy become one payment", () {
    DateTime time = DateTime(2026, 12, 6, 10, 30);
    DetectedPayment? live = parsePaymentMessage(
        text: sms, time: time, source: "SMS", id: smsId(sms));
    DetectedPayment? inbox = parsePaymentMessage(
        text: sms,
        time: time.add(Duration(seconds: 20)),
        source: "SMS",
        id: smsId(sms));
    expect(live, isNotNull);
    expect(mergeDuplicates([live!, inbox!]).length, 1);
  });
}
