// Fixtures mirror WorkoutSessionResponse for parsing only.
import 'package:core_up_mobile/models/workout/workout_report.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _session({Object? active = 420, Object? extra}) => {
  'workoutName': 'Core chuẩn',
  'status': 'Completed',
  'startedAt': '2026-11-27T06:00:00Z',
  'completedAt': '2026-11-27T06:12:00Z',
  'durationSeconds': 720,
  'activeTrainingSeconds': active,
  'totalExercises': 6,
  'completedExercises': 6,
  'totalSets': 8,
  'completedSets': 8,
  if (extra is Map<String, dynamic>) ...extra,
};

void main() {
  test('normal completion uses server values and no energy estimate', () {
    final r = WorkoutReport.fromSession(_session());
    expect(r.serverConfirmed, isTrue);
    expect(r.activeSeconds, 420);
    expect(r.elapsedSeconds, 720);
    expect(r.completedSets, 8);
    expect(r.estimatedKcal, isNull);
    expect(r.showFastFinish, isFalse);
  });

  test('resumed or impossible active time is shown as missing', () {
    expect(
      WorkoutReport.fromSession(_session(active: null)).activeSeconds,
      isNull,
    );
    expect(
      WorkoutReport.fromSession(_session(active: 9999)).activeSeconds,
      isNull,
    );
  });

  test('energy and fast-finish appear only when the server sends them', () {
    final r = WorkoutReport.fromSession(
      _session(
        extra: {'estimatedEnergyKcal': 38.4, 'completionPace': 'UnusuallyFast'},
      ),
    );
    expect(r.estimatedKcal, closeTo(38.4, .01));
    expect(r.showFastFinish, isTrue);
    final cancelled = WorkoutReport.fromSession(
      _session(
        extra: {'status': 'Cancelled', 'completionPace': 'UnusuallyFast'},
      ),
    );
    expect(cancelled.showFastFinish, isFalse);
  });

  test(
    'guest session counts local rows and never claims server confirmation',
    () {
      final r = WorkoutReport.fromSession({
        'isGuest': true,
        'durationSeconds': 61,
        'exercises': [
          {'isCompleted': true, 'completedSets': 1, 'targetSets': 1},
          {'isCompleted': false, 'targetSets': 2},
        ],
      });
      expect(r.serverConfirmed, isFalse);
      expect(r.activeSeconds, 61);
      expect(r.elapsedSeconds, isNull);
      expect(r.completedExercises, 1);
      expect(r.totalSets, 3);
    },
  );
}
