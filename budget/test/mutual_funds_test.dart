import 'package:budget/struct/mutualFunds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the latest NAV answer', () {
    FundPrice? price = parseLatestNav(
        '{"meta":{"scheme_code":122639},"data":[{"date":"02-12-2026","nav":"96.50980"}],"status":"SUCCESS"}');
    expect(price!.nav, closeTo(96.5098, 1e-9));
    expect(price.date, "02-12-2026");
    expect(parseLatestNav('{"data":[]}'), isNull);
    expect(parseLatestNav('not json'), isNull);
  });

  test('portfolio totals and SIP', () {
    FundHolding a =
        FundHolding(code: 1, name: "A", units: 100, invested: 8000);
    FundHolding b =
        FundHolding(code: 2, name: "B", units: 10, invested: 1000);
    var totals = portfolioTotals(
        [a, b], {1: FundPrice(96.5, "x"), 2: FundPrice(90, "x")});
    expect(totals.value, 9650 + 900);
    expect(totals.invested, 9000);
    expect(totals.gain, 1550);
    expect(totals.gainPercent, closeTo(17.22, 0.01));
    logSip(a, 5000, 100);
    expect(a.units, 150);
    expect(a.invested, 13000);
    // A fund without a price counts at what was invested
    expect(portfolioTotals([b], {}).value, 1000);
  });
}
