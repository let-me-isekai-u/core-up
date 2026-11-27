part of '../core_up_screens.dart';

/// Post-workout report. Every number comes from the finished session the
/// backend returned (or the local Guest session); missing values say so.
class WorkoutCompleteScreen extends StatefulWidget {
  const WorkoutCompleteScreen({super.key});
  @override
  State<WorkoutCompleteScreen> createState() => _WorkoutCompleteScreenState();
}

class _WorkoutCompleteScreenState extends State<WorkoutCompleteScreen> {
  var second = false;
  Timer? timer;
  bool _debugPreview = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      timer?.cancel();
      timer = null;
      second = false;
      return;
    }
    // Gentle two-pose loop (no flashing); stops with reduced motion.
    timer ??= Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted) setState(() => second = !second);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  static String _clock(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final session = context.watch<WorkoutProvider>().session;
    final report = session == null ? null : WorkoutReport.fromSession(session);
    final guest = report?.isGuest ?? false;
    final scheme = Theme.of(context).colorScheme;
    final status = CoreStatusColors.of(context);
    final done = report?.completedAt;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Center(
              child: SizedBox(
                height: 150,
                child: Image.asset(
                  second
                      ? 'assets/workout_completed_hero2.png'
                      : 'assets/workout_completed_hero.png',
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => const CoreUpIllustration(
                    CoreIllustration.success,
                    size: 140,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: const Text(
                'Hoàn thành buổi tập!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                report?.name ?? 'Buổi tập Core',
                if (done != null) '${vnDayLabel(done)} · ${_clock(done)}',
              ].join('\n'),
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 10),
            Center(
              child: guest
                  ? StatusPill(
                      'Chế độ khách · không lưu',
                      color: scheme.onSurfaceVariant,
                      icon: Icons.person_outline_rounded,
                    )
                  : report?.serverConfirmed == true
                  ? StatusPill(
                      'Đã lưu · máy chủ xác nhận hoàn thành',
                      color: status.success,
                      icon: Icons.verified_rounded,
                    )
                  : StatusPill(
                      'Chưa có xác nhận hoàn thành',
                      color: status.warning,
                      icon: Icons.hourglass_empty_rounded,
                    ),
            ),
            const SizedBox(height: 18),
            if (report != null) _ReportGrid(report: report),
            const SizedBox(height: 4),
            Text(
              'Thời gian phiên tính từ lúc bắt đầu đến khi kết thúc, gồm cả nghỉ và tạm dừng. Thời gian nghỉ chưa được ghi riêng.',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            if (report != null && (report.showFastFinish || _debugPreview)) ...[
              const SizedBox(height: 16),
              FastFinishEasterEgg(preview: !report.showFastFinish),
            ],
            if (kDebugMode && report?.showFastFinish != true)
              TextButton.icon(
                onPressed: () => setState(() => _debugPreview = !_debugPreview),
                icon: const Icon(Icons.bug_report_outlined, size: 18),
                label: Text(
                  _debugPreview
                      ? 'Ẩn xem trước Easter egg (debug)'
                      : 'Xem trước Easter egg (debug)',
                ),
              ),
            const SizedBox(height: 12),
            if (guest)
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bạn đang dùng chế độ khách',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Kết quả này sẽ không được lưu. Đăng nhập để theo dõi lịch sử và chọn giáo trình chuẩn theo mức.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => openLogin(context),
                      child: const Text('ĐĂNG NHẬP CHO BUỔI TẬP SAU'),
                    ),
                  ],
                ),
              ),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                  fadeRoute(const ShellScreen(initialTab: 1)),
                  (_) => false,
                ),
                child: const Text('XEM TIẾN ĐỘ'),
              ),
              const SizedBox(height: 10),
            ],
            PrimaryButton(
              label: 'VỀ TRANG CHỦ',
              onTap: () => Navigator.of(context).pushAndRemoveUntil(
                fadeRoute(const ShellScreen()),
                (_) => false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportGrid extends StatelessWidget {
  const _ReportGrid({required this.report});
  final WorkoutReport report;

  @override
  Widget build(BuildContext context) {
    String count(int? done, int? total) => done == null
        ? 'Chưa có dữ liệu'
        : total == null
        ? '$done'
        : '$done / $total';
    final tiles = <(IconData, String, String)>[
      (
        Icons.timer_outlined,
        'Vận động thực tế',
        report.activeSeconds == null
            ? 'Chưa có dữ liệu'
            : formatDuration(report.activeSeconds!),
      ),
      if (!report.isGuest)
        (
          Icons.schedule_rounded,
          'Thời gian phiên',
          report.elapsedSeconds == null
              ? 'Chưa có dữ liệu'
              : formatDuration(report.elapsedSeconds!),
        ),
      (
        Icons.fitness_center_rounded,
        'Bài tập',
        count(report.completedExercises, report.totalExercises),
      ),
      (
        Icons.repeat_rounded,
        'Hiệp',
        count(report.completedSets, report.totalSets),
      ),
      (
        Icons.local_fire_department_outlined,
        'Calo ước tính',
        report.estimatedKcal == null
            ? 'Chưa có dữ liệu ước tính'
            : '~${report.estimatedKcal!.round()} kcal',
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= 340 &&
            MediaQuery.textScalerOf(context).scale(16) <= 22;
        final width = wide
            ? (constraints.maxWidth - 10) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (icon, label, value) in tiles)
              SizedBox(
                width: width,
                child: Semantics(
                  container: true,
                  label: '$label: $value',
                  child: ExcludeSemantics(
                    child: SurfaceCard(
                      margin: EdgeInsets.zero,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconTile(icon, size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  value,
                                  style: TextStyle(
                                    fontSize: value.startsWith('Chưa')
                                        ? 13
                                        : 18,
                                    fontWeight: value.startsWith('Chưa')
                                        ? FontWeight.w600
                                        : FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Playful, non-punitive reaction to an unusually fast finish. Shown only when
/// the server flags the session (or as a debug-only preview). It never changes
/// stats, status, schedule or energy values.
class FastFinishEasterEgg extends StatelessWidget {
  const FastFinishEasterEgg({super.key, this.preview = false});
  final bool preview;
  static const asset = 'assets/images/fast_finish_meme.png';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warm = CoreStatusColors.of(context).premium;
    return SurfaceCard(
      color: warm.withValues(alpha: .08),
      borderColor: warm.withValues(alpha: .45),
      child: Column(
        children: [
          if (preview)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: StatusPill(
                'Xem trước · debug',
                color: scheme.onSurfaceVariant,
                icon: Icons.bug_report_outlined,
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: AspectRatio(
                aspectRatio: 528 / 500,
                child: Image.asset(
                  asset,
                  fit: BoxFit.cover,
                  cacheWidth: (220 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  semanticLabel: 'Ảnh meme: chú mèo cười lớn và chỉ tay',
                  errorBuilder: (_, __, ___) => ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: const Center(
                      child: Text('😹', style: TextStyle(fontSize: 56)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Ơ kìa, có gì đó sai sai... 😹',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Bạn vừa ăn gian vài set tập phải không? Nhanh thế này thì cơ bụng còn chưa kịp khởi động!',
            textAlign: TextAlign.center,
            style: TextStyle(height: 1.4),
          ),
          const SizedBox(height: 6),
          Text(
            'Buổi tập vẫn được ghi nhận. Lần sau nhớ vận động đủ thời gian và đúng khả năng nhé!',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
