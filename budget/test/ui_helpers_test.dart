import 'package:budget/pages/homePage/homePageSummary.dart';
import 'package:budget/widgets/homeSyncButton.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime now = DateTime(2026, 12, 3, 9, 30);

  test('due wording', () {
    expect(dueInWords(DateTime(2026, 12, 3, 20), today: now), "due today");
    expect(dueInWords(DateTime(2026, 12, 4), today: now), "due tomorrow");
    expect(dueInWords(DateTime(2026, 12, 6), today: now), "due in 3 days");
    expect(dueInWords(DateTime(2026, 12, 2), today: now),
        "overdue since yesterday");
    expect(dueInWords(DateTime(2026, 11, 20), today: now), "overdue");
  });

  test('synced time ago', () {
    expect(shortTimeAgo(now.subtract(Duration(seconds: 20)), now: now),
        "just now");
    expect(shortTimeAgo(now.subtract(Duration(minutes: 5)), now: now),
        "5m ago");
    expect(shortTimeAgo(now.subtract(Duration(hours: 3)), now: now), "3h ago");
    expect(shortTimeAgo(now.subtract(Duration(days: 2)), now: now), "2d ago");
  });
}
