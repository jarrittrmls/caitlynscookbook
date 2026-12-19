import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/dates.dart';

void main() {
  test('weekStartFor honours the first day of the week', () {
    final fri = DateTime(2026, 12, 18); // a Friday
    expect(weekStartFor(fri, DateTime.sunday), DateTime(2026, 12, 13));
    expect(weekStartFor(fri, DateTime.monday), DateTime(2026, 12, 14));
    // A Sunday with weeks starting Sunday is its own week start.
    expect(weekStartFor(DateTime(2026, 12, 13, 18), DateTime.sunday),
        DateTime(2026, 12, 13));
    // A Sunday with weeks starting Monday belongs to the previous week.
    expect(weekStartFor(DateTime(2026, 12, 20), DateTime.monday),
        DateTime(2026, 12, 14));
  });

  test('weekDays crosses months and years', () {
    final days = weekDays(DateTime(2026, 12, 28));
    expect(days.first, DateTime(2026, 12, 28));
    expect(days.last, DateTime(2027, 1, 3));
    expect(days.length, 7);
  });

  test('labels', () {
    expect(weekLabel(DateTime(2026, 12, 13)), 'Dec 13 – 19');
    expect(weekLabel(DateTime(2026, 12, 28)), 'Dec 28 – Jan 3');
    expect(dayHeading(DateTime(2026, 12, 18)), 'Friday 18');
    expect(weekdayLetter(DateTime(2026, 12, 18)), 'F');
    expect(weekdayShort(DateTime(2026, 12, 18)), 'Fri');
    expect(keyOf(DateTime(2027, 1, 3)), '2027-01-03');
  });
}
