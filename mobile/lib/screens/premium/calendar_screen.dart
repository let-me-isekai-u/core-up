part of '../core_up_screens.dart';

/// GET /api/premium/calendar (Day/Week/Month in the device IANA zone) and
/// POST /calendar/days/{id}/reschedule. Counts and streak come from backend.
class PremiumCalendarScreen extends StatefulWidget {
  const PremiumCalendarScreen({super.key, this.initialDate});
  final DateTime? initialDate;
  @override
  State<PremiumCalendarScreen> createState() => _PremiumCalendarScreenState();
}

class _PremiumCalendarScreenState extends State<PremiumCalendarScreen>
    with WidgetsBindingObserver {
  bool _handlingDay = false;
  DateTime _lastToday = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final premium = context.read<PremiumProvider>();
      premium.clearError();
      premium.loadCalendar(
        period: CalendarPeriod.month,
        date: widget.initialDate ?? _lastToday,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final premium = context.read<PremiumProvider>();
    final wasShowingToday = sameDay(premium.anchor, _lastToday);
    _lastToday = DateTime.now();
    premium.loadCalendar(date: wasShowingToday ? _lastToday : null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  DateTime _shift(PremiumProvider p, int direction) {
    final a = p.anchor;
    return switch (p.period) {
      CalendarPeriod.day => DateTime(a.year, a.month, a.day + direction),
      CalendarPeriod.week => DateTime(a.year, a.month, a.day + 7 * direction),
      CalendarPeriod.month => DateTime(a.year, a.month + direction, 1),
    };
  }

  String _title(PremiumProvider p) {
    final c = p.calendar;
    if (c == null) return '';
    return switch (p.period) {
      CalendarPeriod.day => vnDayLabel(c.from),
      CalendarPeriod.week =>
        '${vnShortDate(c.from)} – ${vnShortDate(c.through)}',
      CalendarPeriod.month => 'Tháng ${c.from.month}/${c.from.year}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final calendar = premium.calendar;
    return Scaffold(
      appBar: AppBar(title: const Text('Lịch tập & phục hồi')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: premium.loadCalendar,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              SegmentedButton<CalendarPeriod>(
                segments: const [
                  ButtonSegment(value: CalendarPeriod.day, label: Text('Ngày')),
                  ButtonSegment(
                    value: CalendarPeriod.week,
                    label: Text('Tuần'),
                  ),
                  ButtonSegment(
                    value: CalendarPeriod.month,
                    label: Text('Tháng'),
                  ),
                ],
                selected: {premium.period},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    premium.loadCalendar(period: s.first),
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Trước',
                    onPressed: premium.loadingCalendar
                        ? null
                        : () => premium.loadCalendar(date: _shift(premium, -1)),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      _title(premium),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sau',
                    onPressed: premium.loadingCalendar
                        ? null
                        : () => premium.loadCalendar(date: _shift(premium, 1)),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => premium.loadCalendar(date: DateTime.now()),
                child: const Text('Về hôm nay'),
              ),
              if (calendar == null && premium.calendarError != null)
                ErrorState(
                  message: premium.calendarError!,
                  onRetry: premium.loadCalendar,
                )
              else if (calendar == null)
                const SkeletonList()
              else ...[
                if (premium.calendarError != null)
                  NoticeBanner(
                    premium.calendarError!,
                    tone: NoticeTone.warning,
                  ),
                AnimatedOpacity(
                  opacity: premium.loadingCalendar ? .55 : 1,
                  duration: motion(context, 160),
                  child: _CalendarBody(
                    calendar: calendar,
                    period: premium.period,
                    onTapDay: premium.loadingCalendar ? null : _showDay,
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                const ScheduleLegend(),
                const SizedBox(height: AppSpace.lg),
                Row(
                  children: [
                    StatCard('THEO LỊCH', '${calendar.planned}'),
                    const SizedBox(width: 8),
                    StatCard('ĐÃ XONG', '${calendar.scheduledCompleted}'),
                    const SizedBox(width: 8),
                    StatCard('CÒN LẠI', '${calendar.remaining}'),
                  ],
                ),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InfoLine(
                        'Chuỗi buổi theo lịch',
                        '${calendar.scheduledSessionStreak}',
                      ),
                      InfoLine(
                        'Buổi hoàn thành thực tế',
                        '${calendar.actualCompleted}',
                      ),
                      InfoLine('Múi giờ', calendar.timeZoneId),
                      const SizedBox(height: 6),
                      Text(
                        calendar.review,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                if (calendar.checkIns.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.sm),
                  const SectionLabel('CHECK-IN TRONG KHOẢNG NÀY'),
                  for (final point in calendar.checkIns)
                    SurfaceCard(
                      child: InfoLine(
                        vnDayLabel(point.localDate),
                        [
                          if (point.weightKg != null) '${point.weightKg} kg',
                          if (point.waistCm != null) 'eo ${point.waistCm} cm',
                        ].join(' · ').ifEmpty('Không nhập số đo'),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showDay(CalendarDay day) async {
    if (_handlingDay) return;
    final premium = context.read<PremiumProvider>();
    final calendar = premium.calendar;
    if (calendar == null || premium.loadingCalendar || premium.submitting)
      return;
    _handlingDay = true;
    try {
      await _handleDay(premium, calendar, day);
    } finally {
      _handlingDay = false;
    }
  }

  Future<void> _handleDay(
    PremiumProvider premium,
    PremiumCalendar calendar,
    CalendarDay day,
  ) async {
    final today = calendar.today;
    final (label, color, glyph) = scheduleStatusStyle(context, day.status);
    final canStart =
        day.status == 'Workout' &&
        sameDay(day.localDate, today) &&
        day.workoutPlanId != null &&
        day.scheduleDayId != null;
    final canMove =
        day.status == 'Workout' &&
        day.localDate.isAfter(today) &&
        day.scheduleDayId != null;
    final targets = calendar.days
        .where(
          (d) =>
              (d.status == 'Rest' || d.status == 'Recovery') &&
              d.localDate.isAfter(today) &&
              d.scheduleDayId != null,
        )
        .toList();
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DayStatusGlyph(glyph, color: color, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      vnDayLabel(day.localDate),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(label, color: color),
                ],
              ),
              const SizedBox(height: 12),
              if (day.rescheduledTo != null)
                InfoLine('Đã dời sang', vnDayLabel(day.rescheduledTo!)),
              InfoLine(
                'Buổi hoàn thành trong ngày',
                '${day.actualCompletedSessions}',
              ),
              if (day.status == 'Missed')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: NoticeBanner(
                    'Buổi bỏ lỡ không được tự dồn sang ngày khác. Hãy tiếp tục theo lịch tiếp theo.',
                  ),
                ),
              const SizedBox(height: 16),
              if (canStart)
                PrimaryButton(
                  label: 'BẮT ĐẦU BUỔI HÔM NAY',
                  icon: Icons.play_arrow_rounded,
                  onTap: () => Navigator.pop(sheet, 'start'),
                ),
              if (canMove) ...[
                Text(
                  'Dời buổi sang ngày nghỉ/phục hồi',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(sheet).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                if (targets.isEmpty)
                  Text(
                    'Không có ngày nghỉ tương lai trong khoảng đang xem. Chuyển sang chế độ Tháng để chọn thêm.',
                    style: TextStyle(
                      color: Theme.of(sheet).colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in targets)
                        ActionChip(
                          label: Text(vnDayLabel(t.localDate)),
                          onPressed: () => Navigator.pop(
                            sheet,
                            'move:${isoDate(t.localDate)}',
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 6),
                Text(
                  'Máy chủ kiểm tra để luôn còn ít nhất một ngày nghỉ trong mỗi 7 ngày.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(sheet).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'start') {
      // Exercises and safety notes are shown in the dedicated preview first.
      await Navigator.of(
        context,
      ).push(fadeRoute(WorkoutPreviewScreen.premium(day)));
      if (mounted) await premium.loadCalendar();
    } else if (action.startsWith('move:')) {
      final target = DateTime.parse(action.substring(5));
      final ok = await premium.reschedule(
        day.scheduleDayId!,
        DateTime(target.year, target.month, target.day),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Đã dời buổi sang ${vnDayLabel(target)}.'
                : premium.error ?? 'Chưa dời được buổi tập.',
          ),
        ),
      );
    }
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _CalendarBody extends StatelessWidget {
  const _CalendarBody({
    required this.calendar,
    required this.period,
    required this.onTapDay,
  });
  final PremiumCalendar calendar;
  final CalendarPeriod period;
  final ValueChanged<CalendarDay>? onTapDay;

  @override
  Widget build(BuildContext context) {
    if (calendar.days.isEmpty)
      return const Text('Không có ngày trong khoảng này.');
    if (period == CalendarPeriod.month) return _month(context);
    return Column(
      children: [for (final day in calendar.days) _row(context, day)],
    );
  }

  Widget _row(BuildContext context, CalendarDay day) {
    final (label, color, glyph) = scheduleStatusStyle(context, day.status);
    final today = sameDay(day.localDate, calendar.today);
    return SurfaceCard(
      onTap: onTapDay == null ? null : () => onTapDay!(day),
      borderColor: today
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .7)
          : null,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: 14,
      ),
      child: Row(
        children: [
          DayStatusGlyph(glyph, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  today
                      ? '${vnDayLabel(day.localDate)} · Hôm nay'
                      : vnDayLabel(day.localDate),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  day.rescheduledTo != null
                      ? '$label → ${vnDayLabel(day.rescheduledTo!)}'
                      : label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (day.actualCompletedSessions > 0)
            StatusPill(
              '${day.actualCompletedSessions} buổi',
              color: CoreStatusColors.of(context).completed,
            ),
          Icon(
            Icons.chevron_right_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }

  Widget _month(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lead = calendar.days.first.localDate.weekday - 1;
    final cells = <CalendarDay?>[
      ...List<CalendarDay?>.filled(lead, null),
      ...calendar.days,
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return SurfaceCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        children: [
          Row(
            children: [
              for (final d in weekdayNames)
                Expanded(
                  child: Center(
                    child: Text(
                      weekdayShort[d]!,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length ~/ 7; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(child: _cell(context, cells[row * 7 + col])),
              ],
            ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, CalendarDay? day) {
    if (day == null) return const SizedBox(height: 52);
    final (label, color, glyph) = scheduleStatusStyle(context, day.status);
    final today = sameDay(day.localDate, calendar.today);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: onTapDay != null,
      label: '${vnDayLabel(day.localDate)}: $label${today ? ', hôm nay' : ''}',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTapDay == null ? null : () => onTapDay!(day),
        child: Container(
          height: 52,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: today ? scheme.primary.withValues(alpha: .13) : null,
            borderRadius: BorderRadius.circular(12),
            border: today
                ? Border.all(color: scheme.primary.withValues(alpha: .7))
                : null,
          ),
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${day.localDate.day}',
                  style: TextStyle(
                    fontWeight: today ? FontWeight.w900 : FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                DayStatusGlyph(glyph, color: color, size: 13),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
