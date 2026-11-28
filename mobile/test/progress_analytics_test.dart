import 'package:core_up_mobile/models/workout/progress_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

ProgressSession _s(DateTime at, int seconds) =>
    ProgressSession(at: at, seconds: seconds);

void main() {
  test('ranges cover week (Mon–Sun), month and quarter', () {
    final day = DateTime(2026, 11, 28); // Saturday
    final week = ProgressRange.containing(ProgressPeriod.week, day);
    expect(week.start, DateTime(2026, 11, 23));
    expect(week.end, DateTime(2026, 11, 30));
    final month = ProgressRange.containing(ProgressPeriod.month, day);
    expect(month.start, DateTime(2026, 11, 1));
    expect(month.end, DateTime(2026, 12, 1));
    final quarter = ProgressRange.containing(ProgressPeriod.quarter, day);
    expect(quarter.start, DateTime(2026, 10, 1));
    expect(quarter.end, DateTime(2027, 1, 1));
    expect(quarter.shift(1).start, DateTime(2027, 1, 1));
    expect(month.shift(-11).start, DateTime(2025, 12, 1));
    expect(week.shift(-1).start, DateTime(2026, 11, 16));
  });

  test('buckets sum exactly the sessions inside the range', () {
    final sessions = [
      _s(DateTime(2026, 11, 2, 8), 600), // Mon wk1 (Nov 1 is Sun)
      _s(DateTime(2026, 11, 2, 19), 300),
      _s(DateTime(2026, 11, 20, 7), 1200),
      _s(DateTime(2026, 10, 31, 7), 999), // outside month
    ];
    final month = ProgressRange.containing(
      ProgressPeriod.month,
      DateTime(2026, 11, 10),
    );
    final buckets = bucketsFor(month, sessions);
    expect(buckets.first.label, 'Tuần 1');
    expect(buckets.first.start, DateTime(2026, 11, 1));
    expect(buckets.first.end, DateTime(2026, 11, 2)); // Sunday only
    expect(buckets.fold<int>(0, (a, b) => a + b.sessions), 3);
    expect(buckets.fold<int>(0, (a, b) => a + b.seconds), 2100);
    expect(buckets.last.end, DateTime(2026, 12, 1));

    final week = bucketsFor(
      ProgressRange.containing(ProgressPeriod.week, DateTime(2026, 11, 2)),
      sessions,
    );
    expect(week.length, 7);
    expect(week[0].sessions, 2);
    expect(week[0].minutes, 15);

    final quarter = bucketsFor(
      ProgressRange.containing(ProgressPeriod.quarter, DateTime(2026, 11, 2)),
      sessions,
    );
    expect(quarter.map((b) => b.sessions), [1, 3, 0]);
  });

  test('schedule breakdown groups are disjoint and mirror backend planned', () {
    final b = ScheduleBreakdown.fromStatuses([
      'Completed',
      'Completed',
      'Missed',
      'Workout',
      'Rest',
      'Recovery',
      'Rescheduled',
      'Unplanned',
    ]);
    expect(b.planned, 4);
    expect(b.due, 3);
    expect(b.total, 7);
  });

  test('weekly facts are null without data and factual otherwise', () {
    expect(
      lastWeekFacts(
        const PeriodTotals(0, 0, 0),
        const PeriodTotals(0, 0, 0),
      ),
      isNull,
    );
    final text = lastWeekFacts(
      const PeriodTotals(4, 3600, 4),
      const PeriodTotals(3, 3000, 3),
      schedule: ScheduleBreakdown.fromStatuses([
        'Completed',
        'Completed',
        'Completed',
        'Completed',
        'Missed',
      ]),
    )!;
    expect(text, contains('4/5 buổi theo lịch'));
    expect(text, contains('tổng 60 phút'));
    expect(text, contains('nhiều hơn 10 phút'));
    expect(text, isNot(contains('kcal')));
  });
}
