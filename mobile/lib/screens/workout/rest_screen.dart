part of '../core_up_screens.dart';

/// The session owns the clock, pause state and transition guard.
class RestScreen extends StatelessWidget {
  const RestScreen({
    super.key,
    required this.remaining,
    required this.next,
    required this.paused,
    required this.onStart,
    required this.onAddTime,
    this.total = 0,
    this.betweenSets = false,
    this.nextSet = 1,
  });
  final int remaining, total, nextSet;
  final bool betweenSets;
  final Map<String, dynamic> next;
  final bool paused;
  final VoidCallback onStart, onAddTime;

  @override
  Widget build(BuildContext context) {
    final exercise = Map<String, dynamic>.from(next['exercise']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('NGHỈ'),
        Center(
          child: ProgressRing(
            size: 200,
            value: total <= 0 ? 0 : remaining / total,
            color: CoreStatusColors.of(context).recovery,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatDuration(remaining),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 46,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (paused)
                  Text(
                    'Đang tạm dừng',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          onPressed: paused ? null : onStart,
          child: const Text('BẮT ĐẦU NGAY'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: onAddTime,
          child: const Text('+5 GIÂY'),
        ),
        const SizedBox(height: 24),
        SectionLabel(
          betweenSets
              ? 'HIỆP TIẾP THEO · HIỆP $nextSet / ${next['targetSets']}'
              : 'BÀI TIẾP THEO',
        ),
        Text(
          exercise['name'].toString(),
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          '${localizeValue(exercise['difficulty']?.toString() ?? 'Beginner')} · '
          '${next['targetSets']} hiệp × ${next['targetReps'] ?? next['targetDurationSeconds']} ${next['targetDurationSeconds'] == null ? 'lần' : 'giây'}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        // Demonstration loop pauses with the rest clock.
        ExerciseVisual(slug: exercise['slug'].toString(), playing: !paused),
        const SizedBox(height: 18),
        const SectionLabel('CÁCH THỰC HIỆN'),
        ExerciseInstructions(exercise: exercise),
      ],
    );
  }
}
