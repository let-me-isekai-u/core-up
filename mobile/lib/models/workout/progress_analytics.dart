/// Pure aggregation of the signed-in user's own backend records for the
/// Progress dashboard. Nothing here invents values: every number is a count or
/// a sum over sessions/calendar days returned by the API. No kcal, no scores.
library;

enum ProgressPeriod { week, month, quarter }

enum ProgressMetric { sessions, minutes }

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime weekStartOf(DateTime d) {
  final day = dateOnly(d);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

String _dm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

const _weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _weekdayLong = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ Nhật',
];

/// Half-open local-date range [start, end).
class ProgressRange {
  const ProgressRange._(this.period, this.start, this.end);

  factory ProgressRange.containing(ProgressPeriod period, DateTime day) {
    final d = dateOnly(day);
    switch (period) {
      case ProgressPeriod.week:
        final start = weekStartOf(d);
        return ProgressRange._(period, start, start.add(const Duration(days: 7)));
      case ProgressPeriod.month:
        return ProgressRange._(
          period,
          DateTime(d.year, d.month),
          DateTime(d.year, d.month + 1),
        );
      case ProgressPeriod.quarter:
        final first = ((d.month - 1) ~/ 3) * 3 + 1;
        return ProgressRange._(
          period,
          DateTime(d.year, first),
          DateTime(d.year, first + 3),
        );
    }
  }

  final ProgressPeriod period;
  final DateTime start, end;

  DateTime get lastDay => end.subtract(const Duration(days: 1));

  ProgressRange shift(int delta) => switch (period) {
    ProgressPeriod.week => ProgressRange.containing(
      period,
      start.add(Duration(days: 7 * delta)),
    ),
    ProgressPeriod.month => ProgressRange.containing(
      period,
      DateTime(start.year, start.month + delta),
    ),
    ProgressPeriod.quarter => ProgressRange.containing(
      period,
      DateTime(start.year, start.month + 3 * delta),
    ),
  };

  bool contains(DateTime day) {
    final d = dateOnly(day);
    return !d.isBefore(start) && d.isBefore(end);
  }

  /// Months (as first-of-month dates) touched by this range, for calendar calls.
  List<DateTime> get months {
    final out = <DateTime>[];
    var m = DateTime(start.year, start.month);
    while (m.isBefore(end)) {
      out.add(m);
      m = DateTime(m.year, m.month + 1);
    }
    return out;
  }

  String get label => switch (period) {
    ProgressPeriod.week => '${_dm(start)} – ${_dm(lastDay)}/${lastDay.year}',
    ProgressPeriod.month => 'Tháng ${start.month}/${start.year}',
    ProgressPeriod.quarter =>
      'Quý ${(start.month - 1) ~/ 3 + 1}/${start.year} '
          '(T${start.month}–T${lastDay.month})',
  };

  @override
  bool operator ==(Object other) =>
      other is ProgressRange &&
      other.period == period &&
      other.start == start;

  @override
  int get hashCode => Object.hash(period, start);
}

/// One completed session from /api/workout-sessions/history.
class ProgressSession {
  const ProgressSession({
    required this.at,
    required this.seconds,
    this.name,
  });

  final DateTime at; // local time of completion (or start if missing)
  final int seconds;
  final String? name;

  DateTime get day => dateOnly(at);

  static ProgressSession? fromJson(Map<String, dynamic> j) {
    final at = DateTime.tryParse(
      (j['completedAt'] ?? j['startedAt'])?.toString() ?? '',
    );
    if (at == null) return null;
    final raw = j['durationSeconds'];
    final seconds = raw is num ? raw.round() : int.tryParse('$raw') ?? 0;
    return ProgressSession(
      at: at.toLocal(),
      seconds: seconds < 0 ? 0 : seconds,
      name: j['workoutName']?.toString(),
    );
  }

  static List<ProgressSession> parseAll(Iterable<Map<String, dynamic>> rows) {
    final out = <ProgressSession>[];
    for (final row in rows) {
      final s = ProgressSession.fromJson(row);
      if (s != null) out.add(s);
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }
}

class ProgressBucket {
  const ProgressBucket({
    required this.label,
    required this.longLabel,
    required this.start,
    required this.end,
    required this.sessions,
    required this.seconds,
  });

  final String label, longLabel;
  final DateTime start, end;
  final int sessions, seconds;

  int get minutes => (seconds / 60).round();

  num value(ProgressMetric metric) =>
      metric == ProgressMetric.sessions ? sessions : minutes;
}

class PeriodTotals {
  const PeriodTotals(this.sessions, this.seconds, this.activeDays);
  final int sessions, seconds, activeDays;
  int get minutes => (seconds / 60).round();
}

PeriodTotals totalsFor(
  DateTime start,
  DateTime end,
  List<ProgressSession> sessions,
) {
  var count = 0, seconds = 0;
  final days = <DateTime>{};
  for (final s in sessions) {
    final d = s.day;
    if (d.isBefore(start) || !d.isBefore(end)) continue;
    count++;
    seconds += s.seconds;
    days.add(d);
  }
  return PeriodTotals(count, seconds, days.length);
}

List<ProgressBucket> bucketsFor(
  ProgressRange range,
  List<ProgressSession> sessions,
) {
  ProgressBucket make(String label, String longLabel, DateTime s, DateTime e) {
    final t = totalsFor(s, e, sessions);
    return ProgressBucket(
      label: label,
      longLabel: longLabel,
      start: s,
      end: e,
      sessions: t.sessions,
      seconds: t.seconds,
    );
  }

  switch (range.period) {
    case ProgressPeriod.week:
      return [
        for (var i = 0; i < 7; i++)
          make(
            _weekdayShort[i],
            '${_weekdayLong[i]} ${_dm(range.start.add(Duration(days: i)))}',
            range.start.add(Duration(days: i)),
            range.start.add(Duration(days: i + 1)),
          ),
      ];
    case ProgressPeriod.month:
      final out = <ProgressBucket>[];
      var cursor = range.start;
      var index = 1;
      while (cursor.isBefore(range.end)) {
        var next = weekStartOf(cursor).add(const Duration(days: 7));
        if (next.isAfter(range.end)) next = range.end;
        final last = next.subtract(const Duration(days: 1));
        out.add(
          make(
            'Tuần $index',
            'Tuần $index (${_dm(cursor)} – ${_dm(last)})',
            cursor,
            next,
          ),
        );
        cursor = next;
        index++;
      }
      return out;
    case ProgressPeriod.quarter:
      return [
        for (final m in range.months)
          make(
            'Th${m.month}',
            'Tháng ${m.month}/${m.year}',
            m,
            DateTime(m.year, m.month + 1),
          ),
      ];
  }
}

/// Day-status counts from /api/premium/calendar. Each local day has exactly one
/// backend status, so the groups never overlap.
class ScheduleBreakdown {
  const ScheduleBreakdown({
    required this.completed,
    required this.missed,
    required this.upcoming,
    required this.rest,
    required this.recovery,
    required this.rescheduled,
  });

  static ScheduleBreakdown fromStatuses(Iterable<String> statuses) {
    var completed = 0, missed = 0, upcoming = 0;
    var rest = 0, recovery = 0, rescheduled = 0;
    for (final s in statuses) {
      switch (s) {
        case 'Completed':
          completed++;
        case 'Missed':
          missed++;
        case 'Workout':
          upcoming++;
        case 'Rest':
          rest++;
        case 'Recovery':
          recovery++;
        case 'Rescheduled':
          rescheduled++;
      }
    }
    return ScheduleBreakdown(
      completed: completed,
      missed: missed,
      upcoming: upcoming,
      rest: rest,
      recovery: recovery,
      rescheduled: rescheduled,
    );
  }

  final int completed, missed, upcoming, rest, recovery, rescheduled;

  /// Same definition as the backend review: completed + remaining + missed.
  int get planned => completed + missed + upcoming;

  /// Sessions whose date has passed or been completed.
  int get due => completed + missed;

  int get total => planned + rest + recovery + rescheduled;
}

String _signedMinutes(int delta) => delta == 0
    ? 'bằng'
    : delta > 0
    ? 'nhiều hơn $delta phút so với'
    : 'ít hơn ${-delta} phút so với';

/// Factual sentences about last week, built only from counted records.
/// Returns null when there is nothing to compare.
String? lastWeekFacts(
  PeriodTotals lastWeek,
  PeriodTotals weekBefore, {
  ScheduleBreakdown? schedule,
}) {
  if (lastWeek.sessions == 0 &&
      weekBefore.sessions == 0 &&
      (schedule == null || schedule.planned == 0)) {
    return null;
  }
  final parts = <String>[];
  if (schedule != null && schedule.planned > 0) {
    parts.add(
      'Bạn hoàn thành ${schedule.completed}/${schedule.planned} buổi theo lịch.',
    );
  }
  parts.add(
    lastWeek.sessions == 0
        ? 'Tuần trước chưa có buổi tập hoàn thành nào được ghi nhận.'
        : 'Tuần trước có ${lastWeek.sessions} buổi hoàn thành trong '
              '${lastWeek.activeDays} ngày, tổng ${lastWeek.minutes} phút.',
  );
  if (weekBefore.sessions > 0 || lastWeek.sessions > 0) {
    parts.add(
      'Thời lượng ${_signedMinutes(lastWeek.minutes - weekBefore.minutes)} '
      'tuần trước đó (${weekBefore.minutes} phút, ${weekBefore.sessions} buổi).',
    );
  }
  return parts.join(' ');
}
