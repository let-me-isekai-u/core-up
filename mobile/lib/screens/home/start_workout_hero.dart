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

  bool _handlingStart = false;

  Future<void> _onStart() async {
    if (_handlingStart) return;
    _handlingStart = true;
    try {
      if (!context.read<AuthProvider>().isAuthenticated) {
        await Navigator.of(
          context,
        ).push(fadeRoute(const WorkoutPreviewScreen.guest()));
      } else {
        setState(() => _busy = true);
        await _decide();
      }
    } finally {
      _handlingStart = false;
      _stopLoading();
    }
  }

  void _stopLoading() {
    if (mounted && _busy) setState(() => _busy = false);
  }

  Future<void> _decide() async {
    final readiness = context.read<ReadinessProvider>();
    final entitlement = context.read<EntitlementProvider>();
    final owner = context.read<AuthProvider>().sessionOwner;
    final loaded = await readiness.load();
    await entitlement.refresh();
    if (!mounted || context.read<AuthProvider>().sessionOwner != owner) return;
    final r = readiness.data;
    if (!loaded || r == null || !entitlement.isKnown) {
      _snack(
        readiness.error ??
            entitlement.error ??
            'Chưa tải được trạng thái hồ sơ. Vui lòng thử lại.',
      );
      return;
    }
    if (r.assessment.incomplete) {
      await _sheet(
        icon: Icons.checklist_rounded,
        title: 'Chọn mức tập trước khi bắt đầu',
        body: 'Trả lời bảng hỏi 7 câu để nhận giáo trình Core theo mức tập.',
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
    if (!entitlement.hasPremium) {
      await _startStandard();
      return;
    }
    await _decidePremium(r);
  }

  Future<void> _decidePremium(SurveyReadiness readiness) async {
    final premium = context.read<PremiumProvider>();
    final loaded = await premium.loadCoachSchedule();
    if (!mounted) return;
    final schedule = premium.coachSchedule;
    if (!loaded || schedule == null) {
      _snack(premium.coachError ?? 'Chưa tải được lịch. Vui lòng thử lại.');
      return;
    }

    final day = schedule.day;
    final blocked =
        readiness.training.needsReview || readiness.scheduledPlanNeedsReview;
    void openCalendar() => Navigator.of(context).push(
      fadeRoute(
        PremiumCalendarScreen(
          initialDate: schedule.status == 'StartsLater'
              ? schedule.startsOn
              : day?.rescheduledTo ?? schedule.today,
        ),
      ),
    );
    final calendar = ('Xem lịch', openCalendar, true);
    final extra =
        schedule.extraWorkoutAllowed &&
            readiness.standardWorkoutAvailable &&
            readiness.training.ready &&
            !blocked
        ? <(String, VoidCallback, bool)>[
            ('Cân nhắc tập thêm', _confirmExtra, false),
          ]
        : <(String, VoidCallback, bool)>[];

    switch (schedule.status) {
      case 'Workout'
          when !blocked &&
              day?.workoutPlanId != null &&
              day?.scheduleDayId != null:
        _stopLoading();
        await Navigator.of(
          context,
        ).push(fadeRoute(WorkoutPreviewScreen.premium(day!)));
        if (mounted) await premium.loadCoachSchedule(refreshAfterChange: true);
        return;
      case 'Rest' || 'Recovery' || 'Completed':
        final completed = schedule.status == 'Completed';
        await _sheet(
          icon: completed ? Icons.verified_rounded : Icons.bedtime_outlined,
          title: switch (schedule.status) {
            'Completed' => 'Bạn đã hoàn thành buổi hôm nay',
            'Rest' => 'Hôm nay là ngày nghỉ',
            _ => 'Hôm nay là ngày phục hồi',
          },
          body: completed
              ? 'Buổi Core theo lịch đã hoàn thành. Hôm nay hệ thống ghi nhận ${day?.actualCompletedSessions ?? 1} buổi tập. Kế hoạch khuyến nghị nghỉ để phục hồi.'
              : 'Kế hoạch khuyến nghị nghỉ Core hôm nay để cơ thể phục hồi.',
          actions: [
            calendar,
            if (blocked)
              (
                'Xem lại điều kiện tập',
                () => openSurvey(context, focus: SurveyFocus.training),
                false,
              ),
            ...extra,
          ],
        );
        return;
      case 'Rescheduled':
        await _sheet(
          icon: Icons.event_repeat_rounded,
          title: 'Buổi hôm nay đã được dời',
          body: day?.rescheduledTo == null
              ? 'Mở lịch để xem ngày tập mới.'
              : 'Buổi Core đã dời sang ${vnDayLabel(day!.rescheduledTo!)}.',
          actions: [calendar],
        );
        return;
    }

    if (blocked) {
      await _sheet(
        icon: Icons.health_and_safety_rounded,
        danger: true,
        title: 'Cần xem lại điều kiện tập',
        body:
            readiness.training.needsReview &&
                readiness.training.warnings.isNotEmpty
            ? readiness.training.warnings.first
            : 'Có thông tin tập luyện cần được xem lại trước khi tiếp tục theo lịch cá nhân.',
        actions: [
          (
            'Xem lại khảo sát',
            () => openSurvey(context, focus: SurveyFocus.training),
            true,
          ),
          if (schedule.startsOn != null) ('Xem lịch', openCalendar, false),
        ],
      );
      return;
    }

    switch (schedule.status) {
      case 'StartsLater' when schedule.startsOn != null:
        await _sheet(
          icon: Icons.event_available_rounded,
          title: 'Lịch của bạn đã được xác nhận',
          body:
              'Kế hoạch bắt đầu vào ${vnDayLabel(schedule.startsOn!)}. '
              'Mở lịch để xem ngày tập, nghỉ và phục hồi.',
          actions: [calendar],
        );
      case 'SyncRequired' || 'Workout':
        await _sheet(
          icon: Icons.sync_rounded,
          title: 'Cần đồng bộ lịch đã xác nhận',
          body:
              'Chưa tải được thông tin buổi tập hiện hành. Bạn có thể tải lại hoặc kiểm tra lịch.',
          actions: [
            (
              'Tải lại lịch',
              () async {
                final ok = await premium.loadCoachSchedule(
                  refreshAfterChange: true,
                );
                if (mounted)
                  _snack(
                    ok && premium.coachSchedule?.status != 'SyncRequired'
                        ? 'Đã tải lại lịch. Hãy bấm Bắt đầu tập để tiếp tục.'
                        : 'Thông tin lịch vẫn chưa đầy đủ. Bạn có thể kiểm tra trong màn Lịch.',
                  );
              },
              true,
            ),
            ('Xem lịch', openCalendar, false),
          ],
        );
      case 'Ended':
        await _sheet(
          icon: Icons.event_available_rounded,
          title: 'Kế hoạch đã kết thúc',
          body: 'Mở lịch để xem các buổi đã ghi nhận trong kế hoạch.',
          actions: [calendar],
        );
      default:
        if (readiness.training.incomplete) {
          await _sheet(
            icon: Icons.checklist_rounded,
            title: 'Hoàn thiện khảo sát để có lịch tập',
            body:
                'Bổ sung thông tin tập luyện và phục hồi để nhận kế hoạch phù hợp.',
            actions: [
              (
                'Bổ sung khảo sát',
                () => openSurvey(context, focus: SurveyFocus.training),
                true,
              ),
            ],
          );
        } else if (readiness.trainingPlanReady) {
          final hasProposal =
              schedule.status == 'ProposalPending' ||
              schedule.status == 'ProposalDeferred';
          await _sheet(
            icon: Icons.event_note_rounded,
            title: hasProposal
                ? 'Đề xuất đang chờ bạn'
                : 'Chưa có lịch đã xác nhận',
            body: hasProposal
                ? 'Mở đề xuất để xem lại kế hoạch đang chờ quyết định.'
                : 'Hồ sơ tập luyện đã sẵn sàng. Bạn có thể xem đề xuất cho kế hoạch tiếp theo.',
            actions: [
              (
                'Xem đề xuất lịch',
                () => Navigator.of(
                  context,
                ).push(fadeRoute(const TrainingProposalScreen())),
                true,
              ),
            ],
          );
        } else {
          _snack('Chưa có buổi tập đã xác nhận hôm nay.');
        }
    }
  }

  Future<void> _confirmExtra() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Tập thêm ngoài lịch?'),
        content: const Text(
          'Đây là buổi Core chuẩn tự chọn. Buổi này không tính vào lịch và có thể ảnh hưởng khả năng hồi phục. '
          'Dừng nếu thấy đau hoặc quá mệt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Nghỉ hôm nay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xem trước buổi tập thêm'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    final premium = context.read<PremiumProvider>();
    final readiness = context.read<ReadinessProvider>();
    final loaded = await readiness.load();
    final calendarLoaded = await premium.loadCoachSchedule();
    if (!mounted) return;
    final r = readiness.data;
    if (!loaded ||
        !calendarLoaded ||
        premium.coachSchedule?.extraWorkoutAllowed != true ||
        r == null ||
        !r.training.ready ||
        r.scheduledPlanNeedsReview ||
        !r.standardWorkoutAvailable) {
      _snack('Hiện chưa có buổi tập thêm phù hợp.');
      return;
    }
    await _startStandard(allowGenerate: false);
  }

  /// Free (or the optional Premium fallback): the backend's standard plan.
  Future<void> _startStandard({bool allowGenerate = true}) async {
    final workout = context.read<WorkoutProvider>();
    if (workout.plan == null || !allowGenerate) await workout.home();
    if (!mounted) return;
    if (workout.plan != null && (allowGenerate || workout.error == null)) {
      _stopLoading();
      await Navigator.of(
        context,
      ).push(fadeRoute(const WorkoutPreviewScreen.free()));
      return;
    }
    if (!allowGenerate) {
      _snack(workout.error ?? 'Chưa tải được giáo trình tập thêm.');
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
    _stopLoading();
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
      final schedule = context.watch<PremiumProvider>().coachSchedule;
      return switch (schedule?.status) {
        'Workout'
            when r?.training.needsReview == true ||
                r?.scheduledPlanNeedsReview == true =>
          'Buổi theo lịch cần xem lại điều kiện tập',
        'Workout' => 'Buổi theo lịch · ${schedule?.planName ?? 'Core'}',
        'Completed' => 'Đã hoàn thành buổi theo lịch hôm nay',
        'Rest' => 'Hôm nay là ngày nghỉ',
        'Recovery' => 'Hôm nay là ngày phục hồi',
        'Rescheduled' => 'Buổi hôm nay đã được dời',
        'StartsLater' when schedule?.startsOn != null =>
          'Lịch đã xác nhận · bắt đầu ${vnShortDate(schedule!.startsOn!)}',
        'SyncRequired' => 'Cần tải lại lịch đã xác nhận',
        _ => 'Xem kế hoạch Core hôm nay',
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
