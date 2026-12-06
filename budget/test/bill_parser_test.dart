import 'package:budget/struct/paymentCapture/billParser.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime received = DateTime(2026, 12, 1, 10);

DetectedBill? bill(String text, {String sender = ""}) =>
    parseBillMessage(text: text, time: received, id: "b", sender: sender);

void main() {
  test("credit card statement", () {
    DetectedBill? b = bill(
        "Your HDFC Bank Credit Card XX1234 statement is generated. Total Amt Due: Rs.12,340.50, Min Amt Due: Rs.620.00, Payment Due Date: 15-12-2026.");
    expect(b, isNotNull);
    expect(b!.kind, BillKind.creditCard);
    expect(b.amount, 12340.50);
    expect(b.minimumDue, 620);
    expect(b.dueDate, DateTime(2026, 12, 15));
    expect(b.name, "HDFC card XX1234");
  });

  test("card bill with a month name and no year", () {
    DetectedBill? b = bill(
        "ICICI Bank Credit Card XX9876: Total amount due INR 4,500. Minimum due INR 225. Pay by 5th Jan to avoid charges.");
    expect(b!.amount, 4500);
    expect(b.minimumDue, 225);
    expect(b.dueDate, DateTime(2027, 1, 5));
  });

  test("electricity, phone and broadband", () {
    DetectedBill? power = bill(
        "Dear Customer, your BESCOM bill of Rs 1,845 for Acct 1234567890 is due on 20/12/2026. Pay online at bescom.co.in",
        sender: "VM-BESCOM");
    expect(power!.kind, BillKind.electricity);
    expect(power.name, "BESCOM");
    expect(power.amount, 1845);
    expect(power.dueDate, DateTime(2026, 12, 20));

    DetectedBill? phone = bill(
        "Your Airtel Postpaid bill for 98XXXXXX10 of Rs. 599.00 is due on 18-Dec-26. Pay now on Airtel Thanks app.",
        sender: "AD-AIRTEL");
    expect(phone!.kind, BillKind.phone);
    expect(phone.name, "Airtel");
    expect(phone.amount, 599);
    expect(phone.dueDate, DateTime(2026, 12, 18));

    DetectedBill? net = bill(
        "ACT Fibernet: Your bill amount Rs 1,180 is payable by Dec 10, 2026.");
    expect(net!.kind, BillKind.broadband);
    expect(net.dueDate, DateTime(2026, 12, 10));
  });

  test("not bills", () {
    expect(bill("Rs 500 debited from A/c XX1234 to Swiggy on 01-12-26"), isNull);
    expect(bill("Your OTP for payment of Rs 1200 due today is 123456"), isNull);
    expect(
        bill("Payment of Rs 12,340 received towards your credit card XX1234. Thank you."),
        isNull);
    expect(bill("Get cashback offer up to Rs 500, valid till 31-12-2026"), isNull);
    // A bill without a due date can't be reminded about
    expect(bill("Your Airtel bill of Rs 599 is generated."), isNull);
  });

  test("bill paid messages", () {
    var paid = parseBillPaid(
        "Payment of Rs 12,340.00 received towards your HDFC Bank Credit Card XX1234. Thank you.");
    expect(paid!.digits, "1234");
    expect(paid.amount, 12340);
    var airtel = parseBillPaid("Thank you for paying your Airtel bill of Rs 599.");
    expect(airtel!.name, "Airtel");
    expect(parseBillPaid("Rs 599 debited from A/c XX1234"), isNull);
  });

  test("the same bill has one key", () {
    DetectedBill a = bill(
        "HDFC Credit Card XX1234: Total due Rs 12,340, due by 15-12-2026")!;
    DetectedBill b = bill(
        "Reminder: HDFC Credit Card XX1234 payment of Rs 12,340 is due on 15 Dec 2026")!;
    expect(a.sameBillKey, b.sameBillKey);
  });
}
