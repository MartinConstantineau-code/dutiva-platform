import 'package:dutiva_wellness/calendar.dart';
import 'package:flutter_test/flutter_test.dart';

// Across Canada's clock changes in 2026 (8 March, 1 November): on a
// machine in a zone that changes, 24-hour steps slip by an hour there;
// calendar days don't, wherever the tests run.
void main() {
  test('adding days lands on midnight, across a clock change', () {
    expect(addCalendarDays(DateTime(2026, 11, 10), -83), DateTime(2026, 8, 19));
    expect(addCalendarDays(DateTime(2026, 3, 9, 0, 30), -1), DateTime(2026, 3, 8));
    expect(addCalendarDays(DateTime(2026, 10, 28, 23, 50), 7), DateTime(2026, 11, 4));
  });

  test('days between count the calendar, not the hours', () {
    expect(calendarDaysBetween(DateTime(2026, 8, 19), DateTime(2026, 11, 10)), 83);
    expect(calendarDaysBetween(DateTime(2026, 3, 8, 23), DateTime(2026, 3, 9, 0, 30)), 1);
    expect(calendarDaysBetween(DateTime(2026, 3, 7), DateTime(2026, 3, 9)), 2);
    expect(calendarDaysBetween(DateTime(2026, 11, 10), DateTime(2026, 8, 19)), -83);
    expect(calendarDaysBetween(DateTime(2026, 11, 1, 1), DateTime(2026, 11, 1, 23)), 0);
  });

  test('a calendar day is its midnight', () {
    expect(calendarDay(DateTime(2026, 11, 1, 23, 59)), DateTime(2026, 11, 1));
  });
}
