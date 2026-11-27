// Read-only view of one finished session. Works for both
// WorkoutSessionResponse (POST /complete) and WorkoutHistoryResponse
// (GET /workout-sessions/history), so a future Home "last workout" card can
// reuse it. Nothing here estimates energy or judges technique.

int? _int(Object? v) =>
    v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

class WorkoutReport {
  WorkoutReport._({
    required this.name,
    required this.status,
    required this.isGuest,
    this.startedAt,
    this.completedAt,
    this.elapsedSeconds,
    this.activeSeconds,
    this.completedExercises,
    this.totalExercises,
    this.completedSets,
    this.totalSets,
    this.estimatedKcal,
    this.unusuallyFastVerified = false,
  });

  factory WorkoutReport.fromSession(Map<String, dynamic> json) {
    final guest = json['isGuest'] == true;
    final rows =
        (json['exercises'] as List?)?.whereType<Map>().toList() ?? const [];
    int? sumRows(String key) => rows.isEmpty
        ? null
        : rows.fold<int>(0, (a, r) => a + (_int(r[key]) ?? 0));
    // Guest sessions only keep the client's active-movement counter locally.
    final elapsed = guest ? null : _int(json['durationSeconds']);
    final active = guest
        ? _int(json['durationSeconds'])
        : _int(json['activeTrainingSeconds']);
    final kcal = json['estimatedEnergyKcal'];
    return WorkoutReport._(
      name:
          json['workoutName']?.toString() ??
          (guest ? 'Core Beginner · Khách' : 'Buổi tập Core'),
      status: json['status']?.toString(),
      isGuest: guest,
      startedAt: DateTime.tryParse(
        json['startedAt']?.toString() ?? '',
      )?.toLocal(),
      completedAt: DateTime.tryParse(
        json['completedAt']?.toString() ?? '',
      )?.toLocal(),
      elapsedSeconds: elapsed,
      // Reject impossible values instead of displaying them.
      activeSeconds:
          active == null || active < 0 || (elapsed != null && active > elapsed)
          ? null
          : active,
      completedExercises:
          _int(json['completedExercises']) ??
          (rows.isEmpty
              ? null
              : rows.where((r) => r['isCompleted'] == true).length),
      totalExercises:
          _int(json['totalExercises']) ?? (rows.isEmpty ? null : rows.length),
      completedSets: _int(json['completedSets']) ?? sumRows('completedSets'),
      totalSets: _int(json['totalSets']) ?? sumRows('targetSets'),
      // PROPOSED contract fields (not in the backend yet): rendered only when
      // the server sends a valid value, never computed on the device.
      estimatedKcal: kcal is num && kcal > 0 ? kcal.toDouble() : null,
      unusuallyFastVerified:
          json['completionPace']?.toString() == 'UnusuallyFast',
    );
  }

  final String name;
  final String? status;
  final bool isGuest;
  final DateTime? startedAt, completedAt;
  final int? elapsedSeconds,
      activeSeconds,
      completedExercises,
      totalExercises,
      completedSets,
      totalSets;
  final double? estimatedKcal;

  /// Only a server-verified pace flag may show the fast-finish Easter egg.
  final bool unusuallyFastVerified;

  bool get serverConfirmed =>
      !isGuest && status == 'Completed' && completedAt != null;
  bool get showFastFinish => unusuallyFastVerified && serverConfirmed;
}
