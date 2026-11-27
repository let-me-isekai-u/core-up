part of '../core_up_screens.dart';

const _homeLoadingMessage = 'Đang tải kế hoạch hôm nay…';

Future<void> _loadHomeData(BuildContext context) async {
  final entitlement = context.read<EntitlementProvider>()..syncAccount();
  final profile = context.read<ProfileProvider>();
  final workout = context.read<WorkoutProvider>()..syncAccount();
  final readiness = context.read<ReadinessProvider>()..syncAccount();
  await Future.wait([
    entitlement.refresh(),
    profile.load(),
    workout.home(),
    workout.loadProgress(),
    readiness.load(),
  ]);
  if (context.mounted && entitlement.hasPremium) {
    await context.read<PremiumProvider>().loadCoachSchedule();
  }
}

/// Home-first assistant: today's Core session, rest/recovery and eating notes,
/// plus survey readiness. Exercise lists live only in the workout preview.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialDataLoaded = false});

  final bool initialDataLoaded;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _loadingMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialDataLoaded ||
        !context.read<AuthProvider>().isAuthenticated) {
      return;
    }
    _loadingMessage = _homeLoadingMessage;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAuthenticatedHome();
    });
  }

  Future<void> _loadAuthenticatedHome() async {
    setState(() => _loadingMessage = _homeLoadingMessage);
    try {
      await _loadHomeData(context);
    } finally {
      if (mounted) setState(() => _loadingMessage = null);
    }
  }

  Future<void> _refresh() async {
    final entitlement = context.read<EntitlementProvider>();
    await Future.wait([
      entitlement.refresh(),
      context.read<ProfileProvider>().load(),
      context.read<ReadinessProvider>().load(),
      context.read<WorkoutProvider>().home(),
      context.read<WorkoutProvider>().loadProgress(),
    ]);
    if (mounted && entitlement.hasPremium) {
      await context.read<PremiumProvider>().loadCoachSchedule();
    }
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Chào buổi sáng';
    if (hour >= 12 && hour < 18) return 'Chào buổi chiều';
    return 'Chào buổi tối';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_loadingMessage != null)
      return CoreUpChibiLoading(message: _loadingMessage);
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: auth.isAuthenticated ? _refresh : () async {},
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          children: auth.isAuthenticated
              ? _authenticatedContent()
              : _guestContent(),
        ),
      ),
    );
  }

  Widget _header({required String title, String? subtitle, Widget? pill}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (pill != null) pill,
          ],
        ),
      );

  List<Widget> _guestContent() {
    final scheme = Theme.of(context).colorScheme;
    return [
      const Padding(
        padding: EdgeInsets.only(bottom: 18),
        child: Row(
          children: [CoreUpWordmark(markSize: 34, fontSize: 22, appLogo: true)],
        ),
      ),
      _header(
        title: 'Sẵn sàng tập luyện?',
        subtitle: _greeting,
        pill: StatusPill('Khách', color: scheme.onSurfaceVariant),
      ),
      const StartWorkoutHero(),
      _HeroCard(
        child: _TodayBody(
          eyebrow: 'LUYỆN TẬP CORE HÔM NAY',
          title: 'Giáo trình mẫu · Mới bắt đầu',
          lines: const [
            '6 bài Core cơ bản',
            'Chuẩn bị thảm tập',
            'Tiến độ chế độ khách không được lưu',
          ],
          level: 'Beginner',
          action: SecondaryButton(
            label: 'XEM TRƯỚC BUỔI TẬP',
            icon: Icons.list_alt_rounded,
            onTap: () => Navigator.of(
              context,
            ).push(fadeRoute(const WorkoutPreviewScreen.guest())),
          ),
        ),
      ),
      const SizedBox(height: 14),
      const _BasicNutritionCard(),
      const _RestTipCard(),
      SurfaceCard(
        child: Row(
          children: [
            const CoreUpIllustration(CoreIllustration.levels, size: 72),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Muốn giáo trình theo mức?',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Đăng nhập để chọn mức Dễ/Vừa/Khó và lưu tiến độ.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => openLogin(context),
                    child: const Text('ĐĂNG NHẬP'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _authenticatedContent() {
    final profileProvider = context.watch<ProfileProvider>();
    final profile = profileProvider.data;
    final entitlement = context.watch<EntitlementProvider>();
    final workout = context.watch<WorkoutProvider>();
    final scheme = Theme.of(context).colorScheme;
    if (profileProvider.error != null &&
        profile == null &&
        !profileProvider.missing) {
      return [
        ErrorState(
          message: profileProvider.error!,
          onRetry: _loadAuthenticatedHome,
        ),
      ];
    }
    final premium = entitlement.hasPremium;
    final progress = workout.progress;
    return [
      _header(
        title: formatDisplayName(
          profile?['fullName']?.toString() ?? 'Vận động viên',
        ),
        subtitle: _greeting,
        pill: premium || entitlement.isKnown
            ? StatusPill(
                premium ? 'Premium' : 'Free',
                color: premium
                    ? CoreStatusColors.of(context).premium
                    : scheme.primary,
                icon: premium
                    ? Icons.workspace_premium_rounded
                    : Icons.bolt_rounded,
              )
            : null,
      ),
      const ReadinessBanner(),
      const StartWorkoutHero(),
      const BodyMeasurementsCard(allowDefer: true),
      if (premium) ...[
        const SectionLabel('HÔM NAY'),
        const PremiumTodayCard(compact: true),
        const _StandardFallbackCard(),
        const SizedBox(height: 6),
        const SectionLabel('PHỤC HỒI'),
        const _RecoveryCard(),
        const SizedBox(height: 6),
        const SectionLabel('ĂN UỐNG HÔM NAY'),
        const _PremiumNutritionCard(),
      ] else ...[
        const SectionLabel('HÔM NAY'),
        _freeTodayCard(profile, workout),
        const SizedBox(height: 14),
        const _BasicNutritionCard(),
        const _RestTipCard(),
      ],
      const SizedBox(height: 8),
      Row(
        children: [
          StatCard('TUẦN NÀY', '${progress?['workoutsThisWeek'] ?? 0} buổi'),
          const SizedBox(width: 10),
          StatCard('CHUỖI', '${progress?['currentStreakDays'] ?? 0} ngày'),
        ],
      ),
      if (_canShowPremiumOffer(entitlement))
        SurfaceCard(
          onTap: () => ShellTabs.maybeOf(context)?.select(shellPremiumTab),
          child: Row(
            children: [
              const CoreUpIllustration(CoreIllustration.calendar, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Khám phá lịch tập, phục hồi và ăn uống với Premium.',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
    ];
  }

  Widget _freeTodayCard(
    Map<String, dynamic>? profile,
    WorkoutProvider workout,
  ) {
    if (profile?['assessment'] == null) {
      return _HeroCard(
        child: _TodayBody(
          eyebrow: 'LUYỆN TẬP CORE HÔM NAY',
          title: 'Chọn mức tập để bắt đầu',
          lines: const [
            'Bảng hỏi ngắn 7 câu, khoảng 2 phút',
            'Không cần chiều cao, cân nặng hay BMI',
          ],
          action: PrimaryButton(
            label: 'BỔ SUNG HỒ SƠ',
            icon: Icons.checklist_rounded,
            onTap: () => openSurvey(context),
          ),
        ),
      );
    }
    final plan = workout.plan;
    final level =
        plan?['difficulty']?.toString() ??
        profile?['fitnessLevel']?.toString() ??
        'Beginner';
    final count = (plan?['exercises'] as List?)?.length;
    return _HeroCard(
      child: _TodayBody(
        eyebrow: 'LUYỆN TẬP CORE HÔM NAY',
        title: 'Core chuẩn · ${_levelLabel(level)}',
        level: level,
        lines: [
          if (plan == null) 'Nhận giáo trình chuẩn theo mức đã xác nhận.',
          if (count != null)
            '$count bài · khoảng ${plan!['estimatedDurationMinutes']} phút',
          'Giáo trình chung cho tài khoản Free cùng mức',
        ],
        warning: workout.error,
        action: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SecondaryButton(
              label: plan == null ? 'TẠO KẾ HOẠCH' : 'XEM TRƯỚC BUỔI TẬP',
              icon: plan == null
                  ? Icons.auto_awesome_outlined
                  : Icons.list_alt_rounded,
              onTap: plan == null
                  ? _generatePlan
                  : () => Navigator.of(
                      context,
                    ).push(fadeRoute(const WorkoutPreviewScreen.free())),
            ),
            TextButton(
              onPressed: () =>
                  openSurvey(context, focus: SurveyFocus.assessment),
              child: const Text('Đổi mức tập'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _generatePlan() async {
    setState(() => _loadingMessage = 'Đang tạo kế hoạch...');
    await withMinimumLoading(context.read<WorkoutProvider>().generate);
    if (mounted) setState(() => _loadingMessage = null);
  }
}

/// Gradient hero surface with the Core-Up backdrop arcs.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xff123a72), const Color(0xff0c1c33)]
                : [const Color(0xffe7f0ff), const Color(0xffd3e4ff)],
          ),
          border: Border.all(
            color: scheme.primary.withValues(alpha: dark ? .35 : .18),
          ),
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CoreBackdrop(color: dark ? Colors.white : scheme.primary),
            ),
            Padding(padding: const EdgeInsets.all(AppSpace.xl), child: child),
          ],
        ),
      ),
    );
  }
}

class _TodayBody extends StatelessWidget {
  const _TodayBody({
    required this.eyebrow,
    required this.title,
    required this.lines,
    required this.action,
    this.level,
    this.warning,
  });
  final String eyebrow, title;
  final List<String> lines;
  final Widget action;
  final String? level, warning;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
            color: scheme.secondary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (level != null) ...[
              LevelBadge(level!, size: 38),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    line,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (warning != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: NoticeBanner(warning!, tone: NoticeTone.warning),
          ),
        const SizedBox(height: 14),
        action,
      ],
    );
  }
}

/// General, non-personalised eating notes for Guest and Free.
class _BasicNutritionCard extends StatelessWidget {
  const _BasicNutritionCard();
  @override
  Widget build(BuildContext context) => SurfaceCard(
    onTap: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .8,
        builder: (sheet, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: const [
            Text(
              'Dinh dưỡng cơ bản',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 6),
            NoticeBanner(
              'Gợi ý chung cho mọi người, không phải khẩu phần hay thực đơn riêng của bạn.',
            ),
            FoodGroupGuide(),
          ],
        ),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Expanded(
              child: Text(
                'Dinh dưỡng cơ bản',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            Icon(Icons.chevron_right_rounded),
          ],
        ),
        const SizedBox(height: 10),
        const Row(
          children: [
            FoodGlyph('rice', size: 40),
            SizedBox(width: 6),
            FoodGlyph('egg', size: 40),
            SizedBox(width: 6),
            FoodGlyph('bok-choy', size: 40),
            SizedBox(width: 6),
            FoodGlyph('banana', size: 40),
            SizedBox(width: 6),
            FoodGlyph('water', size: 40),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Mỗi bữa nên có tinh bột, nguồn đạm và rau; ăn trái cây nguyên quả và ưu tiên nước lọc. Gợi ý chung, không cá nhân hóa.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.4,
            fontSize: 13.5,
          ),
        ),
      ],
    ),
  );
}

class _RestTipCard extends StatelessWidget {
  const _RestTipCard();
  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Row(
      children: [
        const CoreUpIllustration(CoreIllustration.recovery, size: 64),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Nghỉ ngơi',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text(
                'Xen kẽ ngày nghỉ giữa các buổi Core, ngủ đủ giấc và dừng tập khi đau hoặc mất kiểm soát tư thế.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// On a Premium day with no scheduled session, the standard Free plan stays
/// available as an optional workout. Never shown on rest or recovery days.
class _StandardFallbackCard extends StatelessWidget {
  const _StandardFallbackCard();
  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<PremiumProvider>().calendar;
    final plan = context.watch<WorkoutProvider>().plan;
    if (calendar == null || plan == null) return const SizedBox.shrink();
    final today = calendar.dayOf(calendar.today);
    if (today != null && today.status != 'Unplanned')
      return const SizedBox.shrink();
    return SurfaceCard(
      onTap: () => Navigator.of(
        context,
      ).push(fadeRoute(const WorkoutPreviewScreen.free())),
      child: Row(
        children: [
          LevelBadge(plan['difficulty']?.toString() ?? 'Beginner', size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Buổi Core chuẩn (tùy chọn)',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  'Không có buổi theo lịch hôm nay. Có thể tập giáo trình chuẩn, không tính vào lịch Premium.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard();
  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final status = CoreStatusColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (!premium.checkInsLoaded && premium.loadingCheckIns)
      return const SkeletonBox(height: 96, radius: AppRadius.lg);
    final calendar = premium.calendar;
    final todayStatus = calendar?.dayOf(calendar.today)?.status;
    final latest = premium.latestCheckIn;
    final week = premium.thisWeekCheckIn;
    final title = switch (todayStatus) {
      'Rest' => 'Hôm nay nghỉ Core',
      'Recovery' => 'Hôm nay là ngày phục hồi',
      _ => 'Phục hồi tuần này',
    };
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CoreUpIllustration(CoreIllustration.recovery, size: 60),
              const SizedBox(width: 12),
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
                    const SizedBox(height: 4),
                    Text(
                      latest == null
                          ? 'Chưa có check-in phục hồi.'
                          : 'Check-in ${latest.localDate == null ? '' : vnShortDate(latest.localDate!)}: ${recoveryLabel(latest.recovery)}'
                                '${latest.painOrLimitation == true ? ' · có đau/hạn chế' : ''}',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (latest?.painOrLimitation == true)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: NoticeBanner(
                'Dừng các động tác gây đau và trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập.',
                tone: NoticeTone.danger,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Ngủ đủ giấc và nghỉ khi đau. Buổi bỏ lỡ không được tự dồn lịch.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
          ),
          if (week == null && premium.checkInsLoaded)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: status.recovery),
                onPressed: () async {
                  await Navigator.of(
                    context,
                  ).push(fadeRoute(const WeeklyCheckInScreen()));
                  if (context.mounted)
                    await context.read<ReadinessProvider>().load();
                },
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('Check-in tuần này'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Premium "Ăn uống hôm nay": REE and the Day-1 basket only from the API.
class _PremiumNutritionCard extends StatefulWidget {
  const _PremiumNutritionCard();
  @override
  State<_PremiumNutritionCard> createState() => _PremiumNutritionCardState();
}

class _PremiumNutritionCardState extends State<_PremiumNutritionCard> {
  String? _requestedFor;
  NutritionGuidance? _guidance;

  void _ensureGuidance(
    SurveyReadiness data,
    PremiumProvider premium,
    String key,
  ) {
    if (!data.nutritionReady || premium.submitting || _requestedFor == key)
      return;
    final body = nutritionRequestFromDraft(data);
    if (body == null) return;
    _requestedFor = key;
    _guidance = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _requestedFor != key) return;
      final guidance = await premium.requestNutrition(body);
      if (mounted && _requestedFor == key) setState(() => _guidance = guidance);
    });
  }

  @override
  Widget build(BuildContext context) {
    final readiness = context.watch<ReadinessProvider>();
    final premium = context.watch<PremiumProvider>();
    final data = readiness.data;
    final scheme = Theme.of(context).colorScheme;
    final status = CoreStatusColors.of(context);
    if (data == null)
      return const SkeletonBox(height: 110, radius: AppRadius.lg);
    final key =
        '${data.nutritionDraft?.revision}:${data.reeMissingFields.join(',')}';
    _ensureGuidance(data, premium, key);
    Widget placeholder(
      String title,
      String body,
      String action, {
      Color? color,
    }) => SurfaceCard(
      onTap: () => openSurvey(context, focus: SurveyFocus.nutrition),
      child: Row(
        children: [
          const CoreUpIllustration(CoreIllustration.nutrition, size: 60),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  action,
                  style: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (data.nutrition.skipped) {
      return placeholder(
        'Bạn chưa dùng phần dinh dưỡng',
        'Bạn đã chọn bỏ qua mục này. Có thể bật lại bất cứ lúc nào.',
        'Bật lại',
      );
    }
    if (data.nutrition.needsReview) {
      return placeholder(
        'Nên trao đổi với chuyên viên',
        'Theo câu trả lời sàng lọc, Core-Up không cá nhân hóa dinh dưỡng cho bạn.',
        'Xem lại câu trả lời',
        color: status.warning,
      );
    }
    if (!data.nutritionReady) {
      return placeholder(
        'Chưa có hướng dẫn ăn uống',
        'Mục này tùy chọn: đồng ý dùng dữ liệu và trả lời câu hỏi sàng lọc.',
        'Bổ sung thông tin',
      );
    }
    final result = _requestedFor == key ? _guidance : null;
    final basket = result?.foodBasket;
    return SurfaceCard(
      onTap: () => Navigator.of(
        context,
      ).push(fadeRoute(const NutritionGuidanceScreen())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Ăn uống hôm nay',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              if (premium.submitting && result == null)
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.chevron_right_rounded),
            ],
          ),
          const SizedBox(height: 8),
          if (data.reeReady && result?.reeKcal != null)
            Text(
              'REE ước tính ${result!.reeKcal!.round()} kcal/ngày · năng lượng lúc nghỉ, không phải mức nên ăn',
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            )
          else
            Text(
              data.reeMissingFields.isEmpty
                  ? 'REE chưa có.'
                  : 'REE chưa tính: thiếu ${data.reeMissingFields.map(readinessFieldLabel).join(', ').toLowerCase()}.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
          if (basket != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final food in basket.ingredients)
                  FoodGlyph(food.code, size: 38),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Giỏ nguyên liệu minh họa — Ngày ${basket.dayNumber}',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
            ),
          ] else if ((result?.foodBasketStatus ?? data.foodBasketStatus) ==
              'NeedsAvoidanceReview') ...[
            const SizedBox(height: 8),
            NoticeBanner(
              'Chưa tạo giỏ minh họa vì có thực phẩm cần tránh chưa nhận diện được.',
              tone: NoticeTone.warning,
            ),
          ],
          if (result != null && result.guidance.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              result.guidance.first,
              style: const TextStyle(height: 1.4, fontSize: 13.5),
            ),
          ],
          if (result == null && premium.error != null && !premium.submitting)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                premium.error!,
                style: TextStyle(color: status.warning),
              ),
            ),
        ],
      ),
    );
  }
}
