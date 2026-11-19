// Days on the calendar, not in hours. A day where the clocks change is 23
// or 25 hours long, so `Duration(days: n)` and `difference(...).inDays`
// slip by one around a change (in Canada, twice a year): the day before
// midnight minus 24 hours can still be today, and a window counted back
// in 24-hour steps starts at 1 a.m. These count in calendar days instead.

/// The calendar day of [d], at midnight local time.
DateTime calendarDay(DateTime d) => DateTime(d.year, d.month, d.day);

/// The calendar day [days] after [d] (before it, when negative), at
/// midnight local time.
DateTime addCalendarDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

/// How many calendar days [later] falls after [earlier]; negative when it
/// falls before. The time of day is ignored.
int calendarDaysBetween(DateTime earlier, DateTime later) {
  final a = DateTime.utc(earlier.year, earlier.month, earlier.day);
  final b = DateTime.utc(later.year, later.month, later.day);
  return b.difference(a).inDays;
}
