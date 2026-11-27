part of '../core_up_screens.dart';

enum PreviewKind { guest, free, premium }

/// The only pre-workout surface that lists exercises: what to prepare, every
/// movement with its dose, and safety notes. The workout engine is unchanged;
/// "Bắt đầu tập" calls the same start endpoints as before.
class WorkoutPreviewScreen extends StatefulWidget {
  const WorkoutPreviewScreen.guest({super.key})
    : kind = PreviewKind.guest,
      day = null;
  const WorkoutPreviewScreen.free({super.key})
    : kind = PreviewKind.free,
      day = null;
  const WorkoutPreviewScreen.premium(CalendarDay this.day, {super.key})
    : kind = PreviewKind.premium;
  final PreviewKind kind;
  final CalendarDay? day;
  @override
  State<WorkoutPreviewScreen> createState() => _WorkoutPreviewScreenState();
}

class _WorkoutPreviewScreenState extends State<WorkoutPreviewScreen> {
  Map<String, dynamic>? _plan;
  bool _loading = true, _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final workout = context.read<WorkoutProvider>();
    Map<String, dynamic>? plan;
    switch (widget.kind) {
      case PreviewKind.guest:
        final rows = guestExercises.take(6).toList();
        plan = {
          'name': 'Core Beginner · Khách',
          'difficulty': 'Beginner',
          'estimatedDurationMinutes': null,
          'exercises': [
            for (var i = 0; i < rows.length; i++)
              {
                'order': i + 1,
                'exercise': rows[i],
                'sets': rows[i]['defaultSets'],
                'reps': rows[i]['defaultReps'],
                'durationSeconds': rows[i]['defaultDurationSeconds'],
                'restSeconds': rows[i]['defaultRestSeconds'],
              },
          ],
        };
      case PreviewKind.free:
        if (workout.plan == null) await workout.home();
        plan = workout.plan;
        if (plan == null && mounted)
          _error =
              workout.error ??
              'Chưa có giáo trình. Hãy tạo kế hoạch ở Trang chủ.';
      case PreviewKind.premium:
        plan = await workout.fetchPlan(widget.day!.workoutPlanId!);
        if (plan == null && mounted)
          _error = workout.error ?? 'Chưa tải được buổi tập theo lịch.';
    }
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _loading = false;
    });
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    final workout = context.read<WorkoutProvider>();
    var ok = true;
    switch (widget.kind) {
      case PreviewKind.guest:
        workout.startGuestWorkout();
      case PreviewKind.free:
        ok = await workout.start();
      case PreviewKind.premium:
        ok = await workout.startScheduled(
          workoutPlanId: widget.day!.workoutPlanId!,
          scheduleDayId: widget.day!.scheduleDayId!,
        );
    }
    if (!mounted) return;
    setState(() => _starting = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            workout.error ?? 'Chưa bắt đầu được buổi tập. Vui lòng thử lại.',
          ),
        ),
      );
      return;
    }
    // The session really started (local Guest session or server start OK):
    // "Okay, let's go!" once per session id, even after retries.
    WorkoutSounds.playWorkoutStart(workout.session?['id']?.toString());
    await Navigator.of(context).pushReplacement(
      fadeRoute(
        const WorkoutSessionScreen(onSetCompleted: playSetCompletedCue),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plan = _plan;
    final rows =
        (plan?['exercises'] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList()
          ..sort(
            (a, b) => ((a['order'] as num?) ?? 0).compareTo(
              (b['order'] as num?) ?? 0,
            ),
          );
    final level = plan?['difficulty']?.toString() ?? 'Beginner';
    final minutes = plan?['estimatedDurationMinutes'];
    return Scaffold(
      appBar: AppBar(title: const Text('Xem trước buổi tập')),
      body: SafeArea(
        child: _loading
            ? const Padding(padding: EdgeInsets.all(20), child: SkeletonList())
            : plan == null
            ? ErrorState(
                message: _error ?? 'Không có buổi tập.',
                onRetry: _load,
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Row(
                    children: [
                      LevelBadge(level, size: 44),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.kind == PreviewKind.premium
                                  ? 'Buổi Core theo lịch'
                                  : (plan['name']?.toString() ??
                                        'Buổi tập Core'),
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                localizeValue(level),
                                '${rows.length} bài',
                                if (minutes != null) '~$minutes phút',
                              ].join(' · '),
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const NoticeBanner(
                    'Chuẩn bị thảm tập và khoảng trống quanh người. Dừng khi đau, chóng mặt, khó thở hoặc mất kiểm soát tư thế. Không nín thở hay cố tập qua đau.',
                    tone: NoticeTone.danger,
                    title: 'Trước khi bắt đầu',
                  ),
                  const SizedBox(height: 4),
                  SectionLabel('CÁC BÀI TRONG BUỔI · ${rows.length}'),
                  for (final row in rows) _PreviewRow(row: row),
                  const SizedBox(height: 8),
                  Text(
                    'Hướng dẫn đầy đủ hiện trước hiệp đầu và trong lúc nghỉ. Khi đang tập chỉ còn đồng hồ và nút xác nhận.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: 'BẮT ĐẦU TẬP',
                    icon: Icons.play_arrow_rounded,
                    loading: _starting,
                    onTap: _start,
                  ),
                ],
              ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final exercise = Map<String, dynamic>.from(row['exercise'] as Map);
    final timed = row['durationSeconds'] != null;
    final dose =
        '${row['sets'] ?? 1} hiệp × ${timed ? '${row['durationSeconds']} giây' : '${row['reps'] ?? 0} lần'}';
    return SurfaceCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => Navigator.of(
        context,
      ).push(fadeRoute(ExerciseDetailScreen(item: exercise))),
      child: Row(
        children: [
          ExerciseThumbnail(slug: exercise['slug'].toString()),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['order'] ?? ''}. ${exercise['name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  '$dose · nghỉ ${row['restSeconds'] ?? 0} giây',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.info_outline_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            semanticLabel: 'Xem hướng dẫn',
          ),
        ],
      ),
    );
  }
}
