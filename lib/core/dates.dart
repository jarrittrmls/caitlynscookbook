import 'package:intl/intl.dart';

import 'json.dart';

/// Calendar helpers for the planner. All dates are local calendar days
/// (midnight), never times.
DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// The first day of the week containing [d]. [startsOn] uses DateTime's
/// numbering: monday = 1 ... sunday = 7.
DateTime weekStartFor(DateTime d, int startsOn) {
  final day = dayOnly(d);
  final back = (day.weekday - startsOn) % 7;
  return DateTime(day.year, day.month, day.day - back);
}

/// The 7 days starting at [start]. Built from year/month/day so daylight
/// saving changes never shift a day.
List<DateTime> weekDays(DateTime start) => [
      for (var i = 0; i < 7; i++) DateTime(start.year, start.month, start.day + i),
    ];

DateTime addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "Dec 14 – 20", or "Dec 28 – Jan 3" across months.
String weekLabel(DateTime start) {
  final end = addDays(start, 6);
  final first = DateFormat.MMMd().format(start);
  final last = start.month == end.month
      ? DateFormat.d().format(end)
      : DateFormat.MMMd().format(end);
  return '$first – $last';
}

/// "Thursday 18"
String dayHeading(DateTime d) => DateFormat('EEEE d').format(d);

/// "Thu, Dec 18"
String shortDate(DateTime d) => DateFormat('EEE, MMM d').format(d);

/// "Thu"
String weekdayShort(DateTime d) => DateFormat.E().format(d);

/// One letter per weekday for the week strip: S M T W T F S.
String weekdayLetter(DateTime d) => DateFormat.E().format(d).substring(0, 1);

/// The Firestore key for a day, "2026-12-18".
String keyOf(DateTime d) => dateKey(d);
