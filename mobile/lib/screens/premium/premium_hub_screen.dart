part of '../core_up_screens.dart';

/// Premium data is requested after the backend verifies access.
class PremiumHubScreen extends StatefulWidget {
  const PremiumHubScreen({super.key});
  @override
  State<PremiumHubScreen> createState() => _PremiumHubScreenState();
}

class _PremiumHubScreenState extends State<PremiumHubScreen>
    with WidgetsBindingObserver {
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      _load(force: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) return;
    final entitlement = context.read<EntitlementProvider>();
    if (force) await entitlement.refresh();
    if (!mounted || !entitlement.hasPremium) return;
    _loadedFor = auth.sessionOwner;
    final premium = context.read<PremiumProvider>();
    await Future.wait([
      premium.loadCheckIns(),
      premium.loadCalendar(period: CalendarPeriod.week, date: DateTime.now()),
      premium.loadReminder(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAuthenticated) return const SizedBox.shrink();
    final entitlement = context.watch<EntitlementProvider>();
    if (entitlement.hasPremium && _loadedFor != auth.sessionOwner) {
      _loadedFor = auth.sessionOwner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final Widget body;
    if (!entitlement.loaded && entitlement.error != null) {
      body = ErrorState(
        message: entitlement.error!,
        onRetry: () => entitlement.refresh(),
      );
    } else if (!entitlement.isKnown && !entitlement.hasPremium) {
      body = const SkeletonList();
    } else if (!entitlement.hasPremium) {
      body = PremiumLockedView(status: entitlement.status);
    } else {
      body = const _PremiumDashboard();
    }
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ScreenHeader(
              'Premium',
              subtitle: entitlement.hasPremium
                  ? 'Lịch tập, phục hồi và dinh dưỡng của bạn'
                  : null,
              trailing: entitlement.hasPremium
                  ? _EntitlementPill(expiresAt: entitlement.expiresAt)
                  : null,
            ),
            body,
          ],
        ),
      ),
    );
  }
}

class _EntitlementPill extends StatelessWidget {
  const _EntitlementPill({this.expiresAt});
  final DateTime? expiresAt;
  @override
  Widget build(BuildContext context) {
    final local = expiresAt?.toLocal();
    return Semantics(
      label: local == null
          ? 'Premium đang hoạt động'
          : 'Premium đến ${formatVietnameseDate(local)}',
      child: StatusPill(
        local == null ? 'Premium' : 'Đến ${vnShortDate(local)}/${local.year}',
        color: CoreStatusColors.of(context).premium,
        icon: Icons.workspace_premium_rounded,
      ),
    );
  }
}

class _PremiumDashboard extends StatelessWidget {
  const _PremiumDashboard();
  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final reminder = premium.reminder;
    final today = DateTime.now();
    final reminderDue =
        reminder != null &&
        reminder.enabled &&
        premium.checkInsLoaded &&
        premium.thisWeekCheckIn == null &&
        reminder.dayOfWeek == weekdayName(today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reminderDue)
          const NoticeBanner(
            'Hôm nay là ngày bạn đặt lịch check-in. Check-in giúp đề xuất và lịch phản ánh mức hồi phục hiện tại.',
            title: 'Đến lịch check-in',
          ),
        const ReadinessBanner(),
        const SectionLabel('HÔM NAY'),
        const PremiumTodayCard(),
        const SizedBox(height: AppSpace.md),
        const SectionLabel('CHECK-IN TUẦN NÀY'),
        const _CheckInSummaryCard(),
        const SizedBox(height: AppSpace.md),
        const SectionLabel('CÔNG CỤ PREMIUM'),
        _ActionCard(
          icon: Icons.assignment_ind_outlined,
          title: 'Hồ sơ luyện tập',
          subtitle: 'Khả năng tập, thời gian rảnh, phục hồi và dinh dưỡng',
          onTap: () => openSurvey(context, focus: SurveyFocus.training),
        ),
        _ActionCard(
          icon: Icons.tune_rounded,
          title: 'Đề xuất giáo trình',
          subtitle: premium.proposal?.state == null
              ? 'Tạo lịch Core 4 tuần từ check-in và ngày rảnh'
              : 'Đề xuất gần nhất: ${proposalStateLabel(premium.proposal!.state)}',
          onTap: () => Navigator.of(
            context,
          ).push(fadeRoute(const TrainingProposalScreen())),
        ),
        _ActionCard(
          icon: Icons.calendar_month_rounded,
          title: 'Lịch tập & phục hồi',
          subtitle: 'Xem ngày, tuần, tháng; dời buổi sang ngày nghỉ',
          onTap: () async {
            await Navigator.of(
              context,
            ).push(fadeRoute(const PremiumCalendarScreen()));
            if (context.mounted) {
              await context.read<PremiumProvider>().loadCalendar(
                period: CalendarPeriod.week,
                date: DateTime.now(),
              );
            }
          },
        ),
        _ActionCard(
          icon: Icons.restaurant_menu_rounded,
          title: 'Dinh dưỡng tổng quát',
          subtitle: 'Ước tính REE và giỏ thực phẩm minh họa ngày 1',
          onTap: () => Navigator.of(
            context,
          ).push(fadeRoute(const NutritionGuidanceScreen())),
        ),
        _ActionCard(
          icon: Icons.notifications_none_rounded,
          title: 'Lịch nhắc check-in',
          subtitle: premium.reminderError != null
              ? 'Chưa tải được lịch nhắc. Nhấn để thử lại.'
              : reminder == null
              ? 'Đang tải…'
              : reminder.enabled
              ? 'Mỗi ${weekdayShort[reminder.dayOfWeek] ?? reminder.dayOfWeek} lúc ${reminder.localTime?.split(":").take(2).join(":") ?? ''}'
              : 'Chưa bật',
          onTap: premium.reminderError != null
              ? premium.loadReminder
              : reminder == null
              ? null
              : () => _editReminder(context),
        ),
      ],
    );
  }

  Future<void> _editReminder(BuildContext context) async {
    final premium = context.read<PremiumProvider>();
    final current = premium.reminder!;
    var enabled = current.enabled;
    var day = current.dayOfWeek ?? 'Monday';
    final parts = (current.localTime ?? '08:00').split(':');
    var time = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0,
    );
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Lịch nhắc check-in',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Lời nhắc xuất hiện trong tab Premium. Tính năng này chưa gửi thông báo đẩy.',
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bật nhắc hằng tuần'),
                  value: enabled,
                  onChanged: (v) => setSheet(() => enabled = v),
                ),
                if (enabled) ...[
                  ChoiceRow<String>(
                    options: [
                      for (final d in weekdayNames) (d, weekdayShort[d]!),
                    ],
                    value: day,
                    allowClear: false,
                    onChanged: (v) => setSheet(() => day = v ?? day),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.schedule_rounded),
                    title: Text('Lúc ${time.format(sheetContext)}'),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: sheetContext,
                        initialTime: time,
                      );
                      if (picked != null && sheetContext.mounted)
                        setSheet(() => time = picked);
                    },
                  ),
                ],
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'LƯU',
                  onTap: () => Navigator.pop(sheetContext, true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true || !context.mounted) return;
    final hh = time.hour.toString().padLeft(2, '0'),
        mm = time.minute.toString().padLeft(2, '0');
    final ok = await premium.saveReminder(
      enabled: enabled,
      dayOfWeek: day,
      localTime: '$hh:$mm:00',
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Đã lưu lịch nhắc.'
              : premium.error ?? 'Chưa lưu được lịch nhắc.',
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SurfaceCard(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 14),
    child: Row(
      children: [
        IconTile(icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        Icon(
          Icons.chevron_right_rounded,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ],
    ),
  );
}

class _CheckInSummaryCard extends StatelessWidget {
  const _CheckInSummaryCard();
  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    if (!premium.checkInsLoaded && premium.loadingCheckIns)
      return const SkeletonBox(height: 110, radius: AppRadius.lg);
    if (!premium.checkInsLoaded && premium.checkInError != null) {
      return SurfaceCard(
        child: Row(
          children: [
            Expanded(child: Text(premium.checkInError!)),
            TextButton(
              onPressed: premium.loadCheckIns,
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    final week = premium.thisWeekCheckIn;
    final latest = premium.latestCheckIn;
    final status = CoreStatusColors.of(context);
    Future<void> open() async {
      final created = await Navigator.of(
        context,
      ).push<bool>(fadeRoute(const WeeklyCheckInScreen()));
      if (created == true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu check-in tuần này.')),
        );
      }
    }

    if (week == null) {
      final stale =
          latest?.recordedAtUtc == null ||
          DateTime.now().toUtc().difference(latest!.recordedAtUtc!).inDays >=
              14;
      return SurfaceCard(
        child: Row(
          children: [
            const CoreUpIllustration(CoreIllustration.checkIn, size: 76),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bạn chưa check-in tuần này',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    stale
                        ? 'Đề xuất và buổi Premium cần check-in phục hồi trong 14 ngày.'
                        : 'Mất khoảng 1 phút. Mọi trường số đo đều tùy chọn.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: open,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Check-in'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DayStatusGlyph(
                DayGlyph.completed,
                color: status.success,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đã check-in ${week.localDate == null ? '' : vnDayLabel(week.localDate!)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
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
                recoveryLabel(week.recovery),
                color: week.recovery == 'Recovered'
                    ? status.recovery
                    : status.warning,
                icon: Icons.self_improvement_rounded,
              ),
              if (week.painOrLimitation != null)
                StatusPill(
                  week.painOrLimitation!
                      ? 'Có đau/hạn chế'
                      : 'Không đau/hạn chế',
                  color: week.painOrLimitation!
                      ? status.danger
                      : status.success,
                ),
              if (week.fatigue != null)
                StatusPill(
                  'Mệt ${week.fatigue}/5',
                  color: Theme.of(context).colorScheme.primary,
                ),
              if (week.sleepQuality != null)
                StatusPill(
                  'Ngủ ${week.sleepQuality}/5',
                  color: Theme.of(context).colorScheme.primary,
                ),
              if (week.rpe != null)
                StatusPill(
                  'RPE ${week.rpe}/10',
                  color: Theme.of(context).colorScheme.primary,
                ),
              if (week.weightKg != null)
                StatusPill('${week.weightKg} kg', color: status.rest),
            ],
          ),
          if (week.painOrLimitation == true) ...[
            const SizedBox(height: 10),
            const NoticeBanner(
              'Dừng các động tác gây đau và trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập.',
              tone: NoticeTone.danger,
            ),
          ],
        ],
      ),
    );
  }
}

/// Today's Premium schedule with a week strip. Used on the Premium tab and Home.
class PremiumTodayCard extends StatefulWidget {
  const PremiumTodayCard({super.key, this.compact = false});
  final bool compact;
  @override
  State<PremiumTodayCard> createState() => _PremiumTodayCardState();
}

class _PremiumTodayCardState extends State<PremiumTodayCard> {
  bool _starting = false;

  /// Opens the dedicated preview (exercises + safety) before any session starts.
  Future<void> _start(CalendarDay day) async {
    if (_starting) return;
    setState(() => _starting = true);
    await Navigator.of(
      context,
    ).push(fadeRoute(WorkoutPreviewScreen.premium(day)));
    if (!mounted) return;
    setState(() => _starting = false);
    await context.read<PremiumProvider>().loadCalendar(
      period: CalendarPeriod.week,
      date: DateTime.now(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final calendar = premium.calendar;
    final scheme = Theme.of(context).colorScheme;
    if (calendar == null) {
      if (premium.calendarError != null) {
        return SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(premium.calendarError!),
              TextButton(
                onPressed: () => premium.loadCalendar(
                  period: CalendarPeriod.week,
                  date: DateTime.now(),
                ),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        );
      }
      return const SkeletonBox(height: 168, radius: AppRadius.lg);
    }
    final today = calendar.today;
    final day = calendar.dayOf(today);
    final status = day?.status ?? 'Unplanned';
    final readiness = context.watch<ReadinessProvider>().data;
    final (label, color, glyph) = scheduleStatusStyle(context, status);
    // A month/day view loaded elsewhere may not contain this week; show what we have.
    final strip = calendar.days.length == 7 ? calendar.days : <CalendarDay>[];
    final String message = switch (status) {
      'Workout' =>
        'Buổi Core theo lịch đã sẵn sàng. Nghỉ hoặc dừng khi đau hay mất kiểm soát kỹ thuật.',
      'Completed' => 'Bạn đã hoàn thành buổi theo lịch hôm nay.',
      'Rest' => 'Hôm nay là ngày nghỉ Core theo lịch.',
      'Recovery' => 'Ngày phục hồi: lịch không có buổi Core hôm nay.',
      'Rescheduled' =>
        day?.rescheduledTo == null
            ? 'Buổi hôm nay đã được dời.'
            : 'Buổi hôm nay đã dời sang ${vnDayLabel(day!.rescheduledTo!)}.',
      _ =>
        readiness?.trainingPlanReady == true
            ? 'Chưa có lịch Premium. Xem đề xuất để lên lịch 4 tuần.'
            : 'Lịch cá nhân hóa chưa khả dụng: hồ sơ luyện tập còn thiếu thông tin hoặc đang có lưu ý an toàn.',
    };
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Stack(
          children: [
            Positioned.fill(child: CoreBackdrop(color: color)),
            Padding(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DayStatusGlyph(glyph, color: color, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${vnDayLabel(today)} · $label',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      if (premium.loadingCalendar)
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  if (strip.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (final d in strip)
                          Expanded(
                            child: _WeekCell(
                              day: d,
                              today: sameDay(d.localDate, today),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (status == 'Workout' &&
                      day?.workoutPlanId != null &&
                      day?.scheduleDayId != null)
                    PrimaryButton(
                      label: 'BẮT ĐẦU BUỔI HÔM NAY',
                      icon: Icons.play_arrow_rounded,
                      loading: _starting,
                      onTap: () => _start(day!),
                    )
                  else if (status == 'Unplanned' &&
                      readiness?.trainingPlanReady == true)
                    SecondaryButton(
                      label: 'XEM ĐỀ XUẤT LỊCH TẬP',
                      icon: Icons.tune_rounded,
                      onTap: () => Navigator.of(
                        context,
                      ).push(fadeRoute(const TrainingProposalScreen())),
                    )
                  else if (status == 'Unplanned' &&
                      readiness != null &&
                      readiness.actionableSections.isNotEmpty)
                    SecondaryButton(
                      label: 'HOÀN THIỆN KHẢO SÁT',
                      icon: Icons.checklist_rounded,
                      onTap: () => openSurvey(context),
                    ),
                  if (calendar.planned > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Chuỗi buổi theo lịch: ${calendar.scheduledSessionStreak} · ${calendar.review}',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekCell extends StatelessWidget {
  const _WeekCell({required this.day, required this.today});
  final CalendarDay day;
  final bool today;
  @override
  Widget build(BuildContext context) {
    final (label, color, glyph) = scheduleStatusStyle(context, day.status);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '${vnDayLabel(day.localDate)}: $label',
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: today ? scheme.primary.withValues(alpha: .12) : null,
          borderRadius: BorderRadius.circular(12),
          border: today
              ? Border.all(color: scheme.primary.withValues(alpha: .6))
              : null,
        ),
        child: ExcludeSemantics(
          child: Column(
            children: [
              Text(
                vnWeekday(day.localDate),
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${day.localDate.day}',
                style: TextStyle(
                  fontWeight: today ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              DayStatusGlyph(glyph, color: color, size: 14),
            ],
          ),
        ),
      ),
    );
  }
}
