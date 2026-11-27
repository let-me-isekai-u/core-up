part of '../core_up_screens.dart';

/// The main Home action. Always visible for every tier; what happens on tap
/// is decided from real state (auth, readiness, today's schedule, Free plan)
/// and never from "Premium is active" alone. It only navigates: no schedule
/// change, no session is created before the preview's own start button.
class StartWorkoutHero extends StatefulWidget {
  const StartWorkoutHero({super.key});
  @override
  State<StartWorkoutHero> createState() => _StartWorkoutHeroState();
}

class _StartWorkoutHeroState extends State<StartWorkoutHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _nudge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  int _nudges = 0;
  bool _busy = false, _pressed = false;

  @override
  void initState() {
    super.initState();
    // Three gentle nudges on arrival, then still: attention without flashing.
    _nudge.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _nudge.reverse();
      } else if (status == AnimationStatus.dismissed && ++_nudges < 3) {
        _nudge.forward();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) _nudge.forward();
    });
  }

  @override
  void dispose() {
    _nudge.dispose();
    super.dispose();
  }

  // ───────────── decision ─────────────

  Future<void> _onStart() async {
    if (_busy) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      // Guest: the default Core plan, no survey and no measurements.
      await Navigator.of(
        context,
      ).push(fadeRoute(const WorkoutPreviewScreen.guest()));
      return;
    }
    setState(() => _busy = true);
    try {
      await _decide();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide() async {
    final readiness = context.read<ReadinessProvider>();
    if (readiness.data == null) await readiness.load();
    if (!mounted) return;
    final r = readiness.data;
    if (r == null) {
      _snack(
        readiness.error ?? 'Chưa tải được trạng thái hồ sơ. Vui lòng thử lại.',
      );
      return;
    }
    if (r.assessment.incomplete) {
      await _sheet(
        icon: Icons.checklist_rounded,
        title: 'Chọn mức tập trước khi bắt đầu',
        body:
            'Trả lời bảng hỏi ngắn 7 câu để nhận giáo trình Core chuẩn theo mức. Không cần chiều cao, cân nặng hay BMI.',
        actions: [
          (
            'Bổ sung khảo sát',
            () => openSurvey(context, focus: SurveyFocus.assessment),
            true,
          ),
        ],
      );
      return;
    }
    if (!context.read<EntitlementProvider>().hasPremium) {
      await _startStandard();
      return;
    }
    await _decidePremium(r);
  }

  Future<void> _decidePremium(SurveyReadiness r) async {
    final premium = context.read<PremiumProvider>();
    if (premium.calendar == null)
      await premium.loadCalendar(
        period: CalendarPeriod.week,
        date: DateTime.now(),
      );
    if (!mounted) return;
    final calendar = premium.calendar;
    if (calendar == null) {
      _snack(
        premium.calendarError ??
            'Chưa tải được lịch hôm nay. Vui lòng thử lại.',
      );
      return;
    }
    final day = calendar.dayOf(calendar.today);
    // The standard Free plan stays available to Premium only when the server says so.
    final standard = r.standardWorkoutAvailable
        ? <(String, VoidCallback, bool)>[
            (
              'Tập giáo trình chuẩn (không tính vào lịch)',
              _startStandard,
              false,
            ),
          ]
        : <(String, VoidCallback, bool)>[];
    switch (day?.status) {
      case 'Workout'
          when day?.workoutPlanId != null && day?.scheduleDayId != null:
        await Navigator.of(
          context,
        ).push(fadeRoute(WorkoutPreviewScreen.premium(day!)));
        if (mounted)
          await premium.loadCalendar(
            period: CalendarPeriod.week,
            date: DateTime.now(),
          );
      case 'Completed':
        await _sheet(
          icon: Icons.verified_rounded,
          title: 'Bạn đã hoàn thành buổi hôm nay',
          body:
              'Buổi Core theo lịch hôm nay đã được ghi nhận. Nghỉ ngơi để cơ thể phục hồi cho buổi tiếp theo.',
          actions: standard,
        );
      case 'Rest' || 'Recovery':
        await _sheet(
          icon: Icons.bedtime_outlined,
          title: day?.status == 'Rest'
              ? 'Hôm nay là ngày nghỉ Core'
              : 'Hôm nay là ngày phục hồi',
          body:
              'Lịch Premium của bạn không có buổi Core hôm nay. Lịch sẽ không bị thay đổi. '
              'Nếu vẫn muốn vận động, hãy chọn mức nhẹ và dừng khi đau hoặc mệt.',
          actions: standard,
        );
      case 'Rescheduled':
        await _sheet(
          icon: Icons.event_repeat_rounded,
          title: 'Buổi hôm nay đã được dời',
          body: day?.rescheduledTo == null
              ? 'Xem lịch để biết ngày tập mới.'
              : 'Buổi Core đã dời sang ${vnDayLabel(day!.rescheduledTo!)}.',
          actions: [
            (
              'Xem lịch',
              () => Navigator.of(
                context,
              ).push(fadeRoute(const PremiumCalendarScreen())),
              true,
            ),
            ...standard,
          ],
        );
      default:
        if (r.training.needsReview) {
          await _sheet(
            icon: Icons.health_and_safety_rounded,
            danger: true,
            title: 'Lịch cá nhân hóa đang tạm dừng',
            body: r.training.warnings.isEmpty
                ? 'Có lưu ý an toàn trong câu trả lời gần đây. Hãy trao đổi với chuyên viên y tế trước khi tập.'
                : r.training.warnings.first,
            actions: [('Xem lại khảo sát', () => openSurvey(context), true)],
          );
        } else if (r.actionableSections.isNotEmpty) {
          await _sheet(
            icon: Icons.error_outline_rounded,
            title: 'Hoàn thiện hồ sơ để có lịch tập',
            body:
                'Lịch Premium cần thêm thông tin từ khảo sát. Quyền Premium vẫn hoạt động.',
            actions: [
              ('Bổ sung khảo sát', () => openSurvey(context), true),
              ...standard,
            ],
          );
        } else if (r.trainingPlanReady) {
          await _sheet(
            icon: Icons.tune_rounded,
            title: 'Chưa có lịch cho hôm nay',
            body:
                'Hồ sơ đã đủ. Xem đề xuất lịch 4 tuần rồi tự chấp nhận hoặc từ chối.',
            actions: [
              (
                'Xem đề xuất lịch',
                () => Navigator.of(
                  context,
                ).push(fadeRoute(const TrainingProposalScreen())),
                true,
              ),
              ...standard,
            ],
          );
        } else if (standard.isNotEmpty) {
          await _startStandard();
        } else {
          _snack('Chưa có buổi tập khả dụng hôm nay.');
        }
    }
  }

  /// Free (or the optional Premium fallback): the backend's standard plan.
  Future<void> _startStandard() async {
    final workout = context.read<WorkoutProvider>();
    if (workout.plan == null) await workout.home();
    if (!mounted) return;
    if (workout.plan != null) {
      await Navigator.of(
        context,
      ).push(fadeRoute(const WorkoutPreviewScreen.free()));
      return;
    }
    await _sheet(
      icon: Icons.auto_awesome_outlined,
      title: 'Chưa có giáo trình',
      body:
          workout.error ??
          'Tạo giáo trình Core chuẩn theo mức bạn đã xác nhận.',
      actions: [
        (
          'Tạo giáo trình chuẩn',
          () async {
            final ok = await workout.generate();
            if (!mounted) return;
            if (ok) {
              await Navigator.of(
                context,
              ).push(fadeRoute(const WorkoutPreviewScreen.free()));
            } else {
              _snack(workout.error ?? 'Chưa tạo được giáo trình.');
            }
          },
          true,
        ),
      ],
    );
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _sheet({
    required IconData icon,
    required String title,
    required String body,
    required List<(String, VoidCallback, bool)> actions,
    bool danger = false,
  }) async {
    final status = CoreStatusColors.of(context);
    final color = danger ? status.danger : status.warning;
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconTile(icon, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                body,
                style: TextStyle(
                  color: Theme.of(sheet).colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              for (final (label, action, primary) in actions) ...[
                primary
                    ? PrimaryButton(
                        label: label,
                        onTap: () => Navigator.pop(sheet, action),
                      )
                    : SecondaryButton(
                        label: label,
                        onTap: () => Navigator.pop(sheet, action),
                      ),
                const SizedBox(height: 8),
              ],
              TextButton(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Để sau'),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) chosen();
  }

  // ───────────── UI ─────────────

  String _hint() {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAuthenticated)
      return 'Giáo trình mẫu · 6 bài · không cần đăng nhập';
    final r = context.watch<ReadinessProvider>().data;
    if (r != null && r.assessment.incomplete)
      return 'Chọn mức tập (khoảng 2 phút) rồi bắt đầu';
    if (context.watch<EntitlementProvider>().hasPremium) {
      final calendar = context.watch<PremiumProvider>().calendar;
      return switch (calendar?.dayOf(calendar.today)?.status) {
        'Workout' => 'Buổi Core theo lịch hôm nay',
        'Completed' => 'Đã hoàn thành buổi theo lịch hôm nay',
        'Rest' => 'Hôm nay nghỉ theo lịch',
        'Recovery' => 'Hôm nay là ngày phục hồi',
        'Rescheduled' => 'Buổi hôm nay đã được dời',
        _ =>
          r != null && r.actionableSections.isNotEmpty
              ? 'Hoàn thiện hồ sơ để có lịch tập'
              : 'Xem buổi tập khả dụng hôm nay',
      };
    }
    final plan = context.watch<WorkoutProvider>().plan;
    if (plan == null) return 'Giáo trình Core chuẩn theo mức của bạn';
    final count = (plan['exercises'] as List?)?.length ?? 0;
    return 'Core chuẩn · $count bài · khoảng ${plan['estimatedDurationMinutes']} phút';
  }

  @override
  Widget build(BuildContext context) {
    final hint = _hint();
    return LayoutBuilder(
      builder: (context, constraints) {
        final bigText = MediaQuery.textScalerOf(context).scale(20) > 30;
        final hands = constraints.maxWidth >= 330 && !bigText;
        final handWidth = constraints.maxWidth >= 400 ? 54.0 : 44.0;
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            children: [
              Row(
                children: [
                  if (hands)
                    _AnimatedHand(
                      animation: _nudge,
                      width: handWidth,
                      mirror: false,
                    ),
                  Expanded(child: _button(context, hint)),
                  if (hands)
                    _AnimatedHand(
                      animation: _nudge,
                      width: handWidth,
                      mirror: true,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ExcludeSemantics(
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _button(BuildContext context, String hint) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(26);
    return Semantics(
      button: true,
      label: 'Bắt đầu tập. $hint',
      excludeSemantics: true,
      onTap: _onStart,
      child: AnimatedScale(
        scale: _pressed ? .97 : 1,
        duration: motion(context, 120),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff36a2ff), Color(0xff1468e6), Color(0xff0b3f9e)],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: .28),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: .45),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: _busy ? null : _onStart,
              onHighlightChanged: (v) => setState(() => _pressed = v),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 76),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .2),
                          shape: BoxShape.circle,
                        ),
                        child: _busy
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                      ),
                      const SizedBox(width: 12),
                      const Flexible(
                        child: Text(
                          'BẮT ĐẦU TẬP',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hands sit beside the button (never over it) and ignore all touches.
class _AnimatedHand extends StatelessWidget {
  const _AnimatedHand({
    required this.animation,
    required this.width,
    required this.mirror,
  });
  final Animation<double> animation;
  final double width;
  final bool mirror;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Transform.translate(
        offset: Offset(
          (mirror ? -5 : 5) * Curves.easeInOut.transform(animation.value),
          0,
        ),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.only(left: mirror ? 6 : 0, right: mirror ? 0 : 6),
        child: PointingHand(width: width, mirror: mirror),
      ),
    ),
  );
}
