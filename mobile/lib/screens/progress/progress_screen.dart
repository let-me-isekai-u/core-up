part of '../core_up_screens.dart';

/// Fitness analytics dashboard. Every figure comes from the signed-in user's
/// own records: /api/progress/summary, /api/workout-sessions/history and, for
/// Premium, /api/premium/calendar (+ check-ins for recovery/pain flags).
/// No mock values, no kcal, no client-side training advice.
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, this.initialDataLoaded = false});

  final bool initialDataLoaded;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

T? _maybeProvider<T>(BuildContext context, {bool listen = false}) {
  try {
    return Provider.of<T>(context, listen: listen);
  } on ProviderNotFoundException {
    return null;
  }
}

class _ProgressScreenState extends State<ProgressScreen> {
  var _tab = 0;
  var _loading = true;
  var _loadFailed = false;

  // Analytics state.
  var _period = ProgressPeriod.week;
  late ProgressRange _range = ProgressRange.containing(
    ProgressPeriod.week,
    DateTime.now(),
  );
  var _metric = ProgressMetric.sessions;
  int? _selectedBar;
  List<ProgressSession>? _sessions;
  DateTime? _historySince;
  String? _historyError;
  var _historyLoading = false;
  int _historyRequest = 0;

  bool? _scheduleFor; // hasPremium value the schedule was loaded for
  final Map<String, List<String>> _statusCache = {};
  ScheduleBreakdown? _schedule, _lastWeekSchedule, _nextWeekSchedule;
  String? _scheduleError;
  var _scheduleLoading = false;
  int _scheduleRequest = 0;
  PremiumCheckIn? _latestCheckIn;
  Object? _seenProgress; // identity of the summary the dashboard was built for

  DateTime get _today => dateOnly(DateTime.now());
  ProgressRange get _thisWeek =>
      ProgressRange.containing(ProgressPeriod.week, _today);

  @override
  void initState() {
    super.initState();
    _seenProgress = context.read<WorkoutProvider>().progress;
    if (widget.initialDataLoaded &&
        context.read<WorkoutProvider>().progress != null) {
      _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !context.read<AuthProvider>().isAuthenticated) return;
      if (_loading) _loadProgress();
      _loadHistory();
    });
  }

  Future<void> _loadProgress() async {
    setState(() => _loading = true);
    final loaded = await withMinimumLoading(
      context.read<WorkoutProvider>().loadProgress,
    );
    if (!mounted) return;
    _seenProgress = context.read<WorkoutProvider>().progress;
    setState(() {
      _loading = false;
      _loadFailed = !loaded;
    });
    if (loaded && (_historyError != null || _sessions == null)) _loadHistory();
  }

  Future<void> _retryAll() async {
    _statusCache.clear();
    _scheduleFor = null;
    await _loadProgress();
  }

  DateTime _neededSince() {
    final reviewStart = _thisWeek.shift(-2).start;
    return _range.start.isBefore(reviewStart) ? _range.start : reviewStart;
  }

  Future<void> _loadHistory({bool force = false}) async {
    final since = _neededSince();
    if (!force && _historyLoading) return;
    if (!force &&
        _sessions != null &&
        _historySince != null &&
        !since.isBefore(_historySince!)) {
      return;
    }
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) return;
    final owner = auth.sessionOwner;
    final request = ++_historyRequest;
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final rows = await context.read<WorkoutProvider>().loadHistorySince(
        since,
      );
      if (!mounted || request != _historyRequest) return;
      if (auth.sessionOwner != owner) return;
      setState(() {
        _sessions = ProgressSession.parseAll(rows);
        _historySince = since;
      });
    } catch (e) {
      if (!mounted || request != _historyRequest) return;
      setState(() => _historyError = auth.message(e));
    } finally {
      if (mounted && request == _historyRequest) {
        setState(() => _historyLoading = false);
      }
    }
  }

  Future<List<String>> _statuses(ProgressRange range, String zone) async {
    final key = '${range.period.name}:${isoDate(range.start)}';
    final cached = _statusCache[key];
    if (cached != null) return cached;
    final auth = context.read<AuthProvider>();
    final calls = range.period == ProgressPeriod.week
        ? [('Week', range.start)]
        : [for (final m in range.months) ('Month', m)];
    final out = <String>[];
    for (final (period, date) in calls) {
      final r = await auth.dio.get(
        '/api/premium/calendar',
        queryParameters: {
          'timeZoneId': zone,
          'period': period,
          'date': isoDate(date),
        },
      );
      final calendar = PremiumCalendar.fromJson(
        Map<String, dynamic>.from(r.data),
      );
      for (final day in calendar.days) {
        if (range.contains(day.localDate)) out.add(day.status);
      }
    }
    _statusCache[key] = out;
    return out;
  }

  Future<void> _loadSchedule(bool premium) async {
    _scheduleFor = premium;
    final request = ++_scheduleRequest;
    if (!premium) {
      setState(() {
        _schedule = _lastWeekSchedule = _nextWeekSchedule = null;
        _latestCheckIn = null;
        _scheduleError = null;
        _scheduleLoading = false;
      });
      return;
    }
    final auth = context.read<AuthProvider>();
    final owner = auth.sessionOwner;
    final range = _range;
    setState(() {
      _scheduleLoading = true;
      _scheduleError = null;
    });
    try {
      final zone = await deviceTimeZoneId();
      final current = await _statuses(range, zone);
      final last = await _statuses(_thisWeek.shift(-1), zone);
      final next = await _statuses(_thisWeek.shift(1), zone);
      PremiumCheckIn? latest;
      try {
        final r = await auth.dio.get('/api/premium/check-ins');
        final list = (r.data as List)
            .map((e) => PremiumCheckIn.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        list.sort(
          (a, b) => (b.recordedAtUtc ?? DateTime(0)).compareTo(
            a.recordedAtUtc ?? DateTime(0),
          ),
        );
        latest = list.isEmpty ? null : list.first;
      } catch (_) {
        latest = null; // Recovery flag unknown: suggestion stays conservative.
      }
      if (!mounted || request != _scheduleRequest) return;
      if (auth.sessionOwner != owner || range != _range) return;
      setState(() {
        _schedule = ScheduleBreakdown.fromStatuses(current);
        _lastWeekSchedule = ScheduleBreakdown.fromStatuses(last);
        _nextWeekSchedule = ScheduleBreakdown.fromStatuses(next);
        _latestCheckIn = latest;
      });
    } catch (e) {
      if (!mounted || request != _scheduleRequest) return;
      setState(() => _scheduleError = auth.message(e));
    } finally {
      if (mounted && request == _scheduleRequest) {
        setState(() => _scheduleLoading = false);
      }
    }
  }

  void _setRange(ProgressRange range) {
    setState(() {
      _range = range;
      _period = range.period;
      _selectedBar = null;
      if (_scheduleFor == true) _schedule = null;
    });
    _loadHistory();
    if (_scheduleFor == true) _loadSchedule(true);
  }

  bool get _canGoNext => !_range.end.isAfter(_today);

  @override
  Widget build(BuildContext context) {
    if (context.watch<AuthProvider>().isGuest) return const _ProgressGuestView();
    if (_loading) {
      return const CoreUpChibiLoading(message: 'Đang tải tiến trình...');
    }
    if (_loadFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CoreUpIllustration(CoreIllustration.offline, size: 140),
            const SizedBox(height: 12),
            const Text(
              'Không tải được tiến độ.',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            TextButton(onPressed: _retryAll, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    final entitlement = _maybeProvider<EntitlementProvider>(
      context,
      listen: true,
    );
    final premium = entitlement?.hasPremium == true;
    if (_scheduleFor != premium && (entitlement?.isKnown ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scheduleFor != premium) _loadSchedule(premium);
      });
    }
    final data = context.watch<WorkoutProvider>();
    if (data.progress != null && !identical(data.progress, _seenProgress)) {
      // Summary was reloaded elsewhere (e.g. after a finished workout).
      _seenProgress = data.progress;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _statusCache.clear();
        _loadHistory(force: true);
        if (_scheduleFor == true) _loadSchedule(true);
      });
    }
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          const ScreenHeader(
            'Tiến độ',
            subtitle: 'Lịch sử luyện tập và cân nặng của bạn',
          ),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Tập luyện')),
              ButtonSegment(value: 1, label: Text('Cân nặng')),
            ],
            selected: {_tab},
            onSelectionChanged: (value) => setState(() => _tab = value.first),
          ),
          const SizedBox(height: 20),
          if (_tab == 0)
            ..._training(context, data, premium)
          else
            ..._weight(context, data),
        ],
      ),
    );
  }

  List<Widget> _training(
    BuildContext context,
    WorkoutProvider data,
    bool premium,
  ) {
    final sessions = _sessions;
    return [
      SegmentedButton<ProgressPeriod>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ProgressPeriod.week, label: Text('TUẦN')),
          ButtonSegment(value: ProgressPeriod.month, label: Text('THÁNG')),
          ButtonSegment(value: ProgressPeriod.quarter, label: Text('QUÝ')),
        ],
        selected: {_period},
        onSelectionChanged: (v) =>
            _setRange(ProgressRange.containing(v.first, _today)),
      ),
      const SizedBox(height: AppSpace.sm),
      Row(
        children: [
          IconButton(
            tooltip: 'Kỳ trước',
            onPressed: () => _setRange(_range.shift(-1)),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: 'Kỳ đang xem: ${_range.label}',
              excludeSemantics: true,
              child: Text(
                _range.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Kỳ sau',
            onPressed: _canGoNext ? () => _setRange(_range.shift(1)) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.sm),
      if (sessions == null && _historyError == null)
        const SkeletonList(count: 4)
      else if (sessions == null)
        ErrorState(
          title: 'Chưa tải được lịch sử tập',
          message: _historyError!,
          onRetry: () => _loadHistory(force: true),
        )
      else ...[
        if (_historyLoading) const LinearProgressIndicator(minHeight: 2),
        if (_historyError != null)
          NoticeBanner(
            '$_historyError Đang hiển thị dữ liệu đã tải trước đó.',
            tone: NoticeTone.warning,
          ),
        _ProgressStats(
          range: _range,
          sessions: sessions,
          streakDays: _progressInt(data.progress?['currentStreakDays']),
          schedule: premium ? _schedule : null,
          premium: premium,
          scheduleLoading: _scheduleLoading,
        ),
        const SizedBox(height: AppSpace.sm),
        _ProgressDonutCard(
          range: _range,
          today: _today,
          sessions: sessions,
          premium: premium,
          schedule: _schedule,
          loading: _scheduleLoading,
          error: _scheduleError,
          onRetry: () {
            _statusCache.clear();
            _loadSchedule(true);
          },
        ),
        _ProgressBarCard(
          range: _range,
          sessions: sessions,
          metric: _metric,
          selected: _selectedBar,
          onMetric: (m) => setState(() => _metric = m),
          onSelect: (i) =>
              setState(() => _selectedBar = _selectedBar == i ? null : i),
        ),
        const SizedBox(height: AppSpace.md),
        _WeeklyReviewCard(
          thisWeek: _thisWeek,
          sessions: sessions,
          premium: premium,
          lastWeekSchedule: _lastWeekSchedule,
          nextWeekSchedule: _nextWeekSchedule,
          scheduleLoading: _scheduleLoading,
          scheduleError: _scheduleError,
          latestCheckIn: _latestCheckIn,
        ),
        const SizedBox(height: AppSpace.md),
        _RecentSessions(range: _range, sessions: sessions),
      ],
    ];
  }

  List<Widget> _weight(BuildContext context, WorkoutProvider data) => [
    SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'CÂN NẶNG HIỆN TẠI',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            data.progress?['currentWeightKg'] == null
                ? 'Chưa cung cấp'
                : '${data.progress!['currentWeightKg']} kg',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Flexible(
          child: Text(
            'LỊCH SỬ CÂN NẶNG',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        TextButton(
          onPressed: () => showModalBottomSheet(
            context: context,
            backgroundColor: Theme.of(context).colorScheme.surface,
            builder: (_) => WeightSheet(provider: data),
          ),
          child: const Text('THÊM CÂN NẶNG'),
        ),
      ],
    ),
    if (data.weights.isEmpty)
      Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'Chưa có dữ liệu cân nặng',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      )
    else
      ...data.weights.map(
        (w) => ListTile(
          title: Text('${w['weightKg']} kg'),
          trailing: Text(
            formatVietnameseDate(DateTime.parse(w['recordedAt'])),
          ),
        ),
      ),
  ];
}

int? _progressInt(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}');

class _ProgressGuestView extends StatelessWidget {
  const _ProgressGuestView();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const ScreenHeader('Tiến độ'),
        SurfaceCard(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                const CoreUpIllustration(CoreIllustration.progress, size: 150),
                const SizedBox(height: 18),
                const Text(
                  'Theo dõi sự thay đổi của bạn',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BenefitLine('Lưu lịch sử tập luyện'),
                    BenefitLine('Xem biểu đồ theo tuần, tháng, quý'),
                    BenefitLine('Nhìn lại tuần trước'),
                    BenefitLine('Theo dõi cân nặng'),
                  ],
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: 'ĐĂNG NHẬP',
                  onTap: () => openLogin(context),
                ),
                const SizedBox(height: 12),
                Text(
                  'Chưa có lịch sử vì bạn đang dùng chế độ khách. '
                  'Bạn vẫn có thể tập nhanh mà không cần tài khoản.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

String _minutesLabel(int minutes) =>
    minutes >= 60 ? '${minutes ~/ 60} giờ ${minutes % 60} phút' : '$minutes phút';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

Duration _motion(BuildContext context, int ms) =>
    _reduceMotion(context) ? Duration.zero : Duration(milliseconds: ms);

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
    this.color,
  });

  final IconData icon;
  final String label, value;
  final String? caption;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: '$label: $value${caption == null ? '' : '. $caption'}',
      excludeSemantics: true,
      child: SurfaceCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color ?? scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            if (caption != null) ...[
              const SizedBox(height: 2),
              Text(
                caption!,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 11.5,
                  height: 1.3,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProgressStats extends StatelessWidget {
  const _ProgressStats({
    required this.range,
    required this.sessions,
    required this.streakDays,
    required this.schedule,
    required this.premium,
    required this.scheduleLoading,
  });

  final ProgressRange range;
  final List<ProgressSession> sessions;
  final int? streakDays;
  final ScheduleBreakdown? schedule;
  final bool premium, scheduleLoading;

  @override
  Widget build(BuildContext context) {
    final totals = totalsFor(range.start, range.end, sessions);
    final status = CoreStatusColors.of(context);
    final last = sessions.isEmpty ? null : sessions.first;
    final s = schedule;
    final (adherence, adherenceCaption) = !premium
        ? ('—', 'Cần lịch tập Core-Up đã chấp nhận')
        : scheduleLoading && s == null
        ? ('…', 'Đang tải lịch')
        : s == null
        ? ('—', 'Chưa tải được lịch')
        : s.due == 0
        ? ('—', 'Chưa có buổi đến hạn trong kỳ')
        : (
            '${(s.completed * 100 / s.due).round()}%',
            '${s.completed}/${s.due} buổi đã đến hạn',
          );
    final tiles = [
      _MetricTile(
        icon: Icons.check_circle_outline_rounded,
        color: status.completed,
        label: 'BUỔI HOÀN THÀNH',
        value: '${totals.sessions}',
        caption: 'Trong ${totals.activeDays} ngày có tập',
      ),
      _MetricTile(
        icon: Icons.timer_outlined,
        color: status.workout,
        label: 'THỜI LƯỢNG TẬP',
        value: _minutesLabel(totals.minutes),
        caption: 'Tổng thời lượng các buổi đã lưu',
      ),
      _MetricTile(
        icon: Icons.event_available_outlined,
        color: status.premium,
        label: 'TUÂN THỦ LỊCH',
        value: adherence,
        caption: adherenceCaption,
      ),
      _MetricTile(
        icon: Icons.history_rounded,
        color: status.recovery,
        label: 'BUỔI GẦN NHẤT',
        value: last == null ? 'Chưa có' : vnDayLabel(last.at),
        caption: last == null
            ? null
            : '${last.name ?? 'Buổi tập'} · ${formatDuration(last.seconds)}',
      ),
      if (streakDays != null)
        _MetricTile(
          icon: Icons.local_fire_department_outlined,
          color: status.missed,
          label: 'CHUỖI NGÀY TẬP',
          value: '$streakDays ngày',
          caption: 'Liên tục tính đến hôm nay',
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = constraints.maxWidth < 300 || scale > 1.6 ? 1 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final t in tiles) SizedBox(width: width, child: t),
          ],
        );
      },
    );
  }
}

class _DonutSegment {
  const _DonutSegment(this.label, this.value, this.color, this.glyph);
  final String label;
  final int value;
  final Color color;
  final DayGlyph glyph;
}

class _ProgressDonutCard extends StatelessWidget {
  const _ProgressDonutCard({
    required this.range,
    required this.today,
    required this.sessions,
    required this.premium,
    required this.schedule,
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final ProgressRange range;
  final DateTime today;
  final List<ProgressSession> sessions;
  final bool premium, loading;
  final ScheduleBreakdown? schedule;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = CoreStatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    late final String title, centerValue, centerCaption, note;
    late final List<_DonutSegment> segments;

    if (premium) {
      final s = schedule;
      if (s == null) {
        return SurfaceCard(
          child: loading
              ? const SkeletonList(count: 2)
              : ErrorState(
                  title: 'Chưa tải được lịch tập',
                  message: error ?? 'Lịch tập chưa sẵn sàng.',
                  onRetry: onRetry,
                ),
        );
      }
      title = 'Hoàn thành theo lịch';
      centerValue = s.planned == 0 ? '—' : '${s.completed}/${s.planned}';
      centerCaption = s.planned == 0 ? 'chưa có buổi' : 'buổi theo lịch';
      note = 'Mỗi ngày trong kỳ được đếm đúng một trạng thái từ lịch Core-Up.';
      segments = [
        _DonutSegment('Đã hoàn thành', s.completed, c.completed, DayGlyph.completed),
        _DonutSegment('Đã lỡ', s.missed, c.missed, DayGlyph.missed),
        _DonutSegment('Sắp tới', s.upcoming, c.workout, DayGlyph.workout),
        _DonutSegment('Nghỉ', s.rest, c.rest, DayGlyph.rest),
        _DonutSegment('Phục hồi', s.recovery, c.recovery, DayGlyph.recovery),
        _DonutSegment('Đã dời', s.rescheduled, c.rescheduled, DayGlyph.rescheduled),
      ];
    } else {
      // Free has no schedule: compare elapsed days with/without a session.
      final end = range.end.isAfter(today)
          ? today.add(const Duration(days: 1))
          : range.end;
      final elapsed = end.isAfter(range.start)
          ? end.difference(range.start).inDays
          : 0;
      final active = totalsFor(range.start, end, sessions).activeDays;
      title = 'Ngày có tập trong kỳ';
      centerValue = '$active/$elapsed';
      centerCaption = 'ngày có tập';
      note = range.end.isAfter(today)
          ? 'Tính các ngày đã qua đến hôm nay. Tỷ lệ theo lịch có khi bạn có lịch tập Core-Up.'
          : 'Tỷ lệ theo lịch có khi bạn có lịch tập Core-Up.';
      segments = [
        _DonutSegment('Có buổi tập', active, c.completed, DayGlyph.completed),
        _DonutSegment(
          'Chưa tập',
          elapsed - active,
          c.rest,
          DayGlyph.unplanned,
        ),
      ];
    }
    final visible = segments.where((s) => s.value > 0).toList();
    final total = visible.fold<int>(0, (a, s) => a + s.value);
    final summary = [
      '$title: $centerValue $centerCaption',
      for (final s in visible) '${s.label} ${s.value} ngày',
    ].join('. ');

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(title.toUpperCase()),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 330 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.4;
              final donut = Semantics(
                image: true,
                label: summary,
                excludeSemantics: true,
                child: SizedBox.square(
                  dimension: 148,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: _motion(context, 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      painter: _DonutPainter(
                        visible,
                        t,
                        scheme.outlineVariant.withValues(alpha: .5),
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(26),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  centerValue,
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  centerCaption,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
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
              final legend = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (visible.isEmpty)
                    Text(
                      'Chưa có dữ liệu trong kỳ này.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  for (final s in visible)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          DayStatusGlyph(s.glyph, color: s.color, size: 16),
                          const SizedBox(width: 8),
                          Expanded(child: Text(s.label)),
                          Text(
                            '${s.value} · ${(s.value * 100 / total).round()}%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
              return narrow
                  ? Column(
                      children: [
                        donut,
                        const SizedBox(height: AppSpace.md),
                        ExcludeSemantics(child: legend),
                      ],
                    )
                  : Row(
                      children: [
                        donut,
                        const SizedBox(width: AppSpace.lg),
                        Expanded(child: ExcludeSemantics(child: legend)),
                      ],
                    );
            },
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            note,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.segments, this.progress, this.track);
  final List<_DonutSegment> segments;
  final double progress;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 18.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final total = segments.fold<int>(0, (a, s) => a + s.value);
    if (total == 0) return;
    // Small gaps separate segments so they never rely on colour alone.
    final gap = segments.length > 1 ? 0.05 : 0.0;
    var start = -math.pi / 2;
    final sweepTotal = math.pi * 2 * progress;
    for (final s in segments) {
      final sweep = sweepTotal * s.value / total;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = s.color;
      if (sweep - gap > 0) {
        canvas.drawArc(rect, start + gap / 2, sweep - gap, false, paint);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.progress != progress ||
      old.track != track ||
      old.segments != segments;
}

class _ProgressBarCard extends StatelessWidget {
  const _ProgressBarCard({
    required this.range,
    required this.sessions,
    required this.metric,
    required this.selected,
    required this.onMetric,
    required this.onSelect,
  });

  final ProgressRange range;
  final List<ProgressSession> sessions;
  final ProgressMetric metric;
  final int? selected;
  final ValueChanged<ProgressMetric> onMetric;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = CoreStatusColors.of(context);
    final buckets = bucketsFor(range, sessions);
    final maxValue = buckets.fold<num>(0, (m, b) => math.max(m, b.value(metric)));
    final unit = metric == ProgressMetric.sessions ? 'buổi' : 'phút';
    final title = switch (range.period) {
      ProgressPeriod.week => 'THEO NGÀY',
      ProgressPeriod.month => 'THEO TUẦN',
      ProgressPeriod.quarter => 'THEO THÁNG',
    };
    final picked = selected != null && selected! < buckets.length
        ? buckets[selected!]
        : null;
    final barColor = metric == ProgressMetric.sessions
        ? status.completed
        : status.workout;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SectionLabel(title),
              ),
              SegmentedButton<ProgressMetric>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(
                    value: ProgressMetric.sessions,
                    label: Text('Số buổi'),
                  ),
                  ButtonSegment(
                    value: ProgressMetric.minutes,
                    label: Text('Phút'),
                  ),
                ],
                selected: {metric},
                onSelectionChanged: (v) => onMetric(v.first),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (maxValue == 0)
            const EmptyState(
              icon: Icons.bar_chart_rounded,
              title: 'Chưa có buổi tập trong kỳ này',
              message:
                  'Hoàn thành một buổi tập để biểu đồ bắt đầu ghi nhận. Dùng nút ‹ để xem kỳ trước.',
            )
          else
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: SizedBox(
                height: 200,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < buckets.length; i++)
                      Expanded(
                        child: _Bar(
                          bucket: buckets[i],
                          value: buckets[i].value(metric),
                          fraction: buckets[i].value(metric) / maxValue,
                          unit: unit,
                          color: barColor,
                          selected: selected == i,
                          dimmed: selected != null && selected != i,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: AppSpace.sm),
          AnimatedSwitcher(
            duration: _motion(context, 200),
            child: Text(
              picked == null
                  ? (maxValue == 0
                        ? ''
                        : 'Chạm vào cột để xem chi tiết.')
                  : '${picked.longLabel}: ${picked.sessions} buổi · '
                        '${_minutesLabel(picked.minutes)}',
              key: ValueKey(picked?.longLabel ?? metric.name),
              style: TextStyle(
                color: picked == null ? scheme.onSurfaceVariant : null,
                fontWeight: picked == null ? null : FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.bucket,
    required this.value,
    required this.fraction,
    required this.unit,
    required this.color,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  final ProgressBucket bucket;
  final num value;
  final double fraction;
  final String unit;
  final Color color;
  final bool selected, dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${bucket.longLabel}: ${bucket.sessions} buổi, ${bucket.minutes} phút',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: value == 0 ? scheme.onSurfaceVariant : null,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: fraction),
                    duration: _motion(context, 500),
                    curve: Curves.easeOutCubic,
                    builder: (context, f, _) => FractionallySizedBox(
                      heightFactor: math.max(f, value == 0 ? 0.02 : 0.04),
                      widthFactor: .72,
                      child: Container(
                        decoration: BoxDecoration(
                          color: value == 0
                              ? scheme.outlineVariant
                              : color.withValues(alpha: dimmed ? .35 : 1),
                          borderRadius: BorderRadius.circular(8),
                          border: selected
                              ? Border.all(color: scheme.onSurface, width: 2)
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  bucket.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeeklyReviewCard extends StatelessWidget {
  const _WeeklyReviewCard({
    required this.thisWeek,
    required this.sessions,
    required this.premium,
    required this.lastWeekSchedule,
    required this.nextWeekSchedule,
    required this.scheduleLoading,
    required this.scheduleError,
    required this.latestCheckIn,
  });

  final ProgressRange thisWeek;
  final List<ProgressSession> sessions;
  final bool premium, scheduleLoading;
  final ScheduleBreakdown? lastWeekSchedule, nextWeekSchedule;
  final String? scheduleError;
  final PremiumCheckIn? latestCheckIn;

  String? _nextWeekText() {
    if (!premium) return null;
    final next = nextWeekSchedule;
    if (next == null) return null;
    final check = latestCheckIn;
    final flagged =
        check != null &&
        (check.painOrLimitation == true || check.recovery == 'NotRecovered');
    if (flagged) {
      return 'Check-in gần nhất ghi nhận đau/hạn chế hoặc chưa hồi phục. '
          'Core-Up không gợi ý tăng cường độ; hãy làm theo hướng dẫn phục hồi '
          'trong lịch Premium và cập nhật check-in khi cơ thể thay đổi.';
    }
    if (next.planned == 0) {
      return 'Lịch tuần tới chưa có buổi Core nào. Hãy kiểm tra lịch hoặc '
          'đề xuất giáo trình trong mục Premium.';
    }
    final restDays = next.rest + next.recovery;
    return 'Lịch đã đề xuất cho tuần tới có ${next.planned} buổi Core'
        '${restDays > 0 ? ' và $restDays ngày nghỉ/phục hồi' : ''}. '
        'Hãy tập theo lịch này và giữ nguyên các ngày nghỉ đã xếp.';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = thisWeek.shift(-1);
    final before = thisWeek.shift(-2);
    final facts = lastWeekFacts(
      totalsFor(last.start, last.end, sessions),
      totalsFor(before.start, before.end, sessions),
      schedule: premium ? lastWeekSchedule : null,
    );
    final next = _nextWeekText();
    Widget block(IconData icon, String title, String? body, String empty) =>
        Semantics(
          container: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(icon, size: 40),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body ?? empty,
                        style: TextStyle(
                          height: 1.4,
                          color: body == null ? scheme.onSurfaceVariant : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    final pendingSchedule = premium && scheduleLoading && nextWeekSchedule == null;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          block(
            Icons.insights_rounded,
            'Nhìn lại tuần trước',
            facts,
            'Chưa đủ dữ liệu: tuần trước và tuần trước đó chưa có buổi tập hoàn thành.',
          ),
          const Divider(height: AppSpace.lg),
          block(
            Icons.event_note_rounded,
            'Gợi ý cho tuần tới',
            next,
            pendingSchedule
                ? 'Đang tải lịch tuần tới…'
                : premium && scheduleError != null
                ? 'Chưa tải được lịch tuần tới: $scheduleError'
                : 'Chưa có gợi ý: gợi ý chỉ được tạo từ lịch tập Core-Up đã chấp nhận. '
                      'Bạn có thể tiếp tục tập theo nhịp hiện tại.',
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'Nhận xét được tạo từ lịch sử tập và lịch đã lưu của bạn, không phải lời khuyên y tế.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

class _RecentSessions extends StatelessWidget {
  const _RecentSessions({required this.range, required this.sessions});
  final ProgressRange range;
  final List<ProgressSession> sessions;

  @override
  Widget build(BuildContext context) {
    final inRange = sessions.where((s) => range.contains(s.day)).take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('BUỔI TẬP TRONG KỲ'),
        if (inRange.isEmpty)
          Text(
            'Không có buổi tập hoàn thành trong kỳ này.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (final s in inRange)
            SurfaceCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.sm,
              ),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.name ?? 'Buổi tập'),
                subtitle: Text(formatVietnameseDate(s.at)),
                trailing: Text(formatDuration(s.seconds)),
              ),
            ),
      ],
    );
  }
}

class WeightSheet extends StatefulWidget {
  const WeightSheet({super.key, required this.provider});
  final WorkoutProvider provider;
  @override
  State<WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<WeightSheet> {
  final controller = TextEditingController();
  var _saving = false;
  String? _error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _saving
      ? const SizedBox(
          height: 280,
          child: CoreUpChibiLoading(message: 'Đang cập nhật cân nặng...'),
        )
      : Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'THÊM CÂN NẶNG',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Cân nặng (kg)'),
              ),
              const SizedBox(height: 16),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              PrimaryButton(
                label: 'LƯU',
                onTap: () async {
                  if (_saving) return;
                  final validation = _measurementError(
                    controller.text,
                    30,
                    300,
                  );
                  if (controller.text.trim().isEmpty || validation != null) {
                    setState(
                      () => _error =
                          validation ?? 'Nhập cân nặng hoặc chọn Để sau.',
                    );
                    return;
                  }
                  setState(() {
                    _saving = true;
                    _error = null;
                  });
                  final saved = await withMinimumLoading(
                    () => widget.provider.weight(
                      _optionalNumber(controller.text)!,
                    ),
                  );
                  if (!mounted) return;
                  setState(() => _saving = false);
                  if (saved) {
                    await Future.wait([
                      context.read<ProfileProvider>().load(),
                      context.read<ReadinessProvider>().load(),
                    ]);
                    if (mounted) Navigator.of(context).pop();
                  } else {
                    setState(() => _error = widget.provider.error);
                  }
                },
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('ĐỂ SAU'),
              ),
            ],
          ),
        );
}
