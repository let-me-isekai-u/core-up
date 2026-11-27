part of '../core_up_screens.dart';

class ExerciseDetailScreen extends StatelessWidget {
  const ExerciseDetailScreen({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final level = item['difficulty']?.toString() ?? 'Beginner';
    final sets = item['defaultSets'];
    final dose = item['defaultDurationSeconds'] != null
        ? '${sets ?? 1} hiệp × ${item['defaultDurationSeconds']} giây'
        : item['defaultReps'] != null
        ? '${sets ?? 1} hiệp × ${item['defaultReps']} lần'
        : null;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            ExerciseVisual(slug: item['slug'].toString()),
            const SizedBox(height: 20),
            Row(
              children: [
                LevelBadge(level, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item['name'].toString(),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusPill(
                  localizeValue(item['muscleGroup'].toString()),
                  color: scheme.primary,
                ),
                StatusPill(localizeValue(level), color: scheme.secondary),
                if (dose != null)
                  StatusPill(
                    dose,
                    color: CoreStatusColors.of(context).recovery,
                    icon: Icons.timer_outlined,
                  ),
                if (item['defaultRestSeconds'] != null)
                  StatusPill(
                    'Nghỉ ${item['defaultRestSeconds']} giây',
                    color: CoreStatusColors.of(context).rest,
                  ),
              ],
            ),
            const SizedBox(height: 22),
            const SectionLabel('HƯỚNG DẪN'),
            ExerciseInstructions(exercise: item),
            const SizedBox(height: 16),
            PrimaryButton(
              label: context.watch<AuthProvider>().isGuest
                  ? 'BẮT ĐẦU GIÁO TRÌNH KHÁCH'
                  : 'ĐÃ XEM HƯỚNG DẪN',
              onTap: () {
                final workout = context.read<WorkoutProvider>();
                if (context.read<AuthProvider>().isGuest) {
                  workout.startGuestWorkout();
                  WorkoutSounds.playWorkoutStart(
                    workout.session?['id']?.toString(),
                  );
                  Navigator.of(context).push(
                    fadeRoute(
                      const WorkoutSessionScreen(
                        onSetCompleted: playSetCompletedCue,
                      ),
                    ),
                  );
                } else {
                  Navigator.of(context).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Seed instructions are "1. … 2. … 3. …"; split for display, wording verbatim.
List<String> instructionSteps(Map<String, dynamic> exercise) =>
    (exercise['instructions'] ??
            exercise['description'] ??
            'Thực hiện đúng kỹ thuật và kiểm soát từng lần lặp.')
        .toString()
        .split(RegExp(r'\s+(?=\d+\.\s)'))
        .map((s) => s.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim())
        .where((s) => s.isNotEmpty)
        .toList();

/// Full numbered guide + safety note. Shown on the detail screen, before the
/// first set and during rest — never while a set is running.
class ExerciseInstructions extends StatelessWidget {
  const ExerciseInstructions({super.key, required this.exercise});
  final Map<String, dynamic> exercise;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final steps = instructionSteps(exercise);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .14),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    steps[i],
                    style: TextStyle(color: scheme.onSurface, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        const NoticeBanner(
          'Dừng khi đau, chóng mặt, khó thở hoặc mất kiểm soát tư thế. Nếu có chấn thương hoặc chưa chắc khả năng tập, hãy hỏi chuyên viên y tế trước khi bắt đầu.',
          tone: NoticeTone.danger,
          title: 'An toàn',
        ),
      ],
    );
  }
}
