part of '../core_up_screens.dart';

/// POST /api/premium/training/proposals and /{id}/decision. The UI only shows
/// what the backend snapshot contains; it never edits doses or days.
class TrainingProposalScreen extends StatefulWidget {
  const TrainingProposalScreen({super.key});
  @override
  State<TrainingProposalScreen> createState() => _TrainingProposalScreenState();
}

class _TrainingProposalScreenState extends State<TrainingProposalScreen> {
  bool _consent = false;
  int _minutes = 20;
  String? _goal;
  Set<String> _days = {};
  bool _editing = true;

  @override
  void initState() {
    super.initState();
    final premium = context.read<PremiumProvider>();
    premium.clearError();
    final existing = premium.proposal;
    if (existing != null && existing.ready && existing.pending)
      _editing = false;
    final latest = premium.latestCheckIn;
    if (latest != null && latest.availableWeekdays.isNotEmpty)
      _days = latest.availableWeekdays.toSet();
    _prefillFromDraft(context.read<ReadinessProvider>().data?.trainingDraft);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!premium.checkInsLoaded) premium.loadCheckIns();
      // Resume a still-current Pending/Deferred proposal saved on the server.
      final status = await premium.loadResumable();
      if (!mounted) return;
      final p = premium.proposal;
      if (status == 'Available' && p != null && p.ready && p.pending)
        setState(() => _editing = false);
    });
  }

  /// Survey answers (PUT /readiness/training) are reused instead of asked twice.
  void _prefillFromDraft(SurveyDraft? draft) {
    if (draft == null || !draft.granted) return;
    _consent = true;
    _minutes = draft.integer('preferredMinutes') ?? _minutes;
    _goal = draft.text('goal') ?? _goal;
    if (draft.weekdays.isNotEmpty) _days = draft.weekdays.toSet();
  }

  Future<void> _create() async {
    final result = await context.read<PremiumProvider>().createProposal(
      preferredMinutes: _minutes,
      availableWeekdays: weekdayNames.where(_days.contains).toList(),
      goal: _goal,
      consent: _consent,
    );
    if (mounted && result != null) setState(() => _editing = false);
  }

  Future<void> _decide(TrainingProposal proposal, String decision) async {
    if (decision != 'Defer') {
      final accept = decision == 'Accept';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(accept ? 'Chấp nhận đề xuất?' : 'Từ chối đề xuất?'),
          content: Text(
            accept
                ? 'Lịch 4 tuần mới sẽ thay thế các ngày tương lai của lịch Premium hiện tại. Ngày đã qua giữ nguyên.'
                : 'Đề xuất này sẽ đóng lại và không thể chấp nhận sau. Bạn có thể tạo đề xuất mới bất cứ lúc nào.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(accept ? 'Chấp nhận' : 'Từ chối'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final premium = context.read<PremiumProvider>();
    final result = await premium.decide(proposal.id!, decision);
    if (!mounted) return;
    final text = result == null
        ? premium.error ?? 'Chưa lưu được quyết định.'
        : switch (decision) {
            'Accept' => 'Đã chấp nhận. Lịch Premium đã được cập nhật.',
            'Reject' => 'Đã từ chối đề xuất.',
            _ =>
              'Đã để sau. Bạn có thể quay lại quyết định khi đề xuất còn hiệu lực.',
          };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final proposal = premium.proposal;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Đề xuất giáo trình'),
        actions: [
          if (!_editing)
            TextButton(
              onPressed: () => setState(() => _editing = true),
              child: const Text('Tạo mới'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: _editing || proposal == null
              ? _form(premium)
              : _result(proposal, premium),
        ),
      ),
    );
  }

  List<Widget> _form(PremiumProvider premium) {
    final latest = premium.latestCheckIn;
    return [
      const Center(child: CoreUpIllustration(CoreIllustration.plan, size: 120)),
      const SizedBox(height: AppSpace.sm),
      Text(
        'Core-Up dùng mức tập đã xác nhận, check-in gần nhất và lịch sử buổi hợp lệ để đề xuất lịch 4 tuần thận trọng. Bạn xem trước rồi mới quyết định.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: AppSpace.xl),
      if (premium.checkInsLoaded && latest == null)
        _MissingAction(
          text:
              'Chưa có check-in. Đề xuất cần check-in phục hồi trong 14 ngày.',
          action: 'Check-in',
          onTap: () => Navigator.of(
            context,
          ).push(fadeRoute(const WeeklyCheckInScreen())),
        ),
      FormSection(
        title: 'Thời lượng mong muốn mỗi buổi',
        hint:
            'Danh sách bài được cắt theo thời lượng; liều mỗi bài giữ mặc định đã duyệt.',
        child: ChoiceRow<int>(
          options: const [
            (10, '10 phút'),
            (15, '15 phút'),
            (20, '20 phút'),
            (30, '30 phút'),
            (45, '45 phút'),
          ],
          value: _minutes,
          allowClear: false,
          onChanged: (v) => setState(() => _minutes = v ?? _minutes),
        ),
      ),
      FormSection(
        title: 'Ngày rảnh (tùy chọn)',
        hint: 'Bỏ trống để dùng ngày rảnh trong check-in gần nhất.',
        child: WeekdayPicker(
          selected: _days,
          onChanged: (v) => setState(() => _days = v),
        ),
      ),
      FormSection(
        title: 'Mục tiêu (tùy chọn)',
        hint: 'Bỏ trống để dùng mục tiêu trong hồ sơ.',
        child: ChoiceRow<String>(
          options: const [
            ('LoseWeight', 'Giảm cân'),
            ('Maintain', 'Duy trì'),
            ('BuildMuscle', 'Tăng cơ'),
          ],
          value: _goal,
          onChanged: (v) => setState(() => _goal = v),
        ),
      ),
      ConsentTile(
        value: _consent,
        onChanged: (v) => setState(() => _consent = v),
        text:
            'Tôi đồng ý để Core-Up dùng hồ sơ, check-in và lịch sử tập của tôi để tạo đề xuất giáo trình Premium.',
      ),
      const SizedBox(height: AppSpace.md),
      if (premium.error != null)
        NoticeBanner(premium.error!, tone: NoticeTone.warning),
      PrimaryButton(
        label: 'XEM ĐỀ XUẤT',
        icon: Icons.auto_awesome_outlined,
        loading: premium.submitting,
        onTap: _create,
      ),
    ];
  }

  List<Widget> _result(TrainingProposal proposal, PremiumProvider premium) {
    final status = CoreStatusColors.of(context);
    if (!proposal.ready) {
      final insufficient = proposal.status == 'InsufficientData';
      return [
        Center(
          child: CoreUpIllustration(
            insufficient ? CoreIllustration.checkIn : CoreIllustration.recovery,
            size: 130,
          ),
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          insufficient ? 'Cần thêm thông tin' : 'Cần xem xét trước khi tập',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppSpace.lg),
        for (final code in proposal.missingInputs)
          _MissingAction(
            text: missingInputLabel(code),
            action: switch (code) {
              'recentRecoveryCheckIn' => 'Check-in',
              'confirmedAssessment' => 'Xác nhận mức',
              _ => 'Sửa',
            },
            onTap: () {
              switch (code) {
                case 'recentRecoveryCheckIn':
                  Navigator.of(
                    context,
                  ).push(fadeRoute(const WeeklyCheckInScreen()));
                case 'confirmedAssessment':
                  openSurvey(context, focus: SurveyFocus.assessment);
                default:
                  setState(() => _editing = true);
              }
            },
          ),
        for (final w in proposal.warnings)
          NoticeBanner(w, tone: NoticeTone.danger),
        const SizedBox(height: AppSpace.md),
        SecondaryButton(
          label: 'THỬ LẠI',
          icon: Icons.refresh_rounded,
          onTap: () => setState(() => _editing = true),
        ),
      ];
    }
    final preview = proposal.preview!;
    final workoutDays = preview.days.where((d) => d.kind == 'Workout').length;
    final decided = !proposal.pending;
    return [
      SurfaceCard(
        child: Row(
          children: [
            LevelBadge(preview.level, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Core ${localizeValue(preview.level)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${localizeValue(preview.goal)} · ~${preview.estimatedMinutes} phút · ${preview.exercises.length} bài',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  StatusPill(
                    proposalStateLabel(proposal.state),
                    color: switch (proposal.state) {
                      'Accepted' => status.success,
                      'Rejected' => status.danger,
                      _ => status.premium,
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpace.sm),
      const SectionLabel('LÝ DO'),
      SurfaceCard(child: BulletList(preview.reasons)),
      if (preview.warnings.isNotEmpty) ...[
        const SizedBox(height: AppSpace.sm),
        const SectionLabel('LƯU Ý AN TOÀN'),
        for (final w in preview.warnings)
          NoticeBanner(w, tone: NoticeTone.warning),
      ],
      const SizedBox(height: AppSpace.sm),
      SectionLabel('LỊCH 4 TUẦN · $workoutDays BUỔI'),
      SurfaceCard(child: _ProposalGrid(days: preview.days)),
      const SizedBox(height: AppSpace.sm),
      const SectionLabel('BÀI TRONG MỖI BUỔI'),
      for (final ex in preview.exercises)
        SurfaceCard(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Row(
            children: [
              ExerciseThumbnail(slug: ex.slug),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${ex.order}. ${ex.name}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${ex.dose} · nghỉ ${ex.restSeconds} giây',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (preview.evidenceReferences.isNotEmpty) ...[
        const SizedBox(height: AppSpace.sm),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Nguồn tham khảo của quy tắc'),
          subtitle: Text(
            'Phiên bản ${preview.ruleVersion}',
            style: const TextStyle(fontSize: 12),
          ),
          children: [SourceList(preview.evidenceReferences)],
        ),
      ],
      const SizedBox(height: AppSpace.lg),
      if (premium.error != null)
        NoticeBanner(premium.error!, tone: NoticeTone.warning),
      if (!decided) ...[
        PrimaryButton(
          label: 'CHẤP NHẬN',
          icon: Icons.check_rounded,
          loading: premium.submitting,
          onTap: () => _decide(proposal, 'Accept'),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: premium.submitting || proposal.state == 'Deferred'
                    ? null
                    : () => _decide(proposal, 'Defer'),
                child: const Text('Để sau'),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: TextButton(
                onPressed: premium.submitting
                    ? null
                    : () => _decide(proposal, 'Reject'),
                style: TextButton.styleFrom(foregroundColor: status.danger),
                child: const Text('Từ chối'),
              ),
            ),
          ],
        ),
      ] else if (proposal.state == 'Accepted')
        PrimaryButton(
          label: 'XEM LỊCH',
          icon: Icons.calendar_month_rounded,
          onTap: () => Navigator.of(
            context,
          ).pushReplacement(fadeRoute(const PremiumCalendarScreen())),
        )
      else
        SecondaryButton(
          label: 'TẠO ĐỀ XUẤT MỚI',
          icon: Icons.refresh_rounded,
          onTap: () => setState(() => _editing = true),
        ),
    ];
  }
}

class _MissingAction extends StatelessWidget {
  const _MissingAction({
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String text, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.fromLTRB(AppSpace.lg, 10, 8, 10),
    borderColor: CoreStatusColors.of(context).warning.withValues(alpha: .45),
    child: Row(
      children: [
        Icon(
          Icons.pending_actions_rounded,
          color: CoreStatusColors.of(context).warning,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        TextButton(onPressed: onTap, child: Text(action)),
      ],
    ),
  );
}

/// 28 proposed days laid out Monday-first, read-only.
class _ProposalGrid extends StatelessWidget {
  const _ProposalGrid({required this.days});
  final List<ProposalDay> days;
  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const Text('Không có ngày trong đề xuất.');
    final lead = days.first.localDate.weekday - 1;
    final cells = <ProposalDay?>[
      ...List<ProposalDay?>.filled(lead, null),
      ...days,
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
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
        for (var row = 0; row * 7 < cells.length; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final i = row * 7 + col;
                      final day = i < cells.length ? cells[i] : null;
                      if (day == null) return const SizedBox(height: 44);
                      final (label, color, glyph) = scheduleStatusStyle(
                        context,
                        day.kind,
                      );
                      return Semantics(
                        label: '${vnDayLabel(day.localDate)}: $label',
                        child: SizedBox(
                          height: 44,
                          child: ExcludeSemantics(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${day.localDate.day}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                DayStatusGlyph(glyph, color: color, size: 13),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        const ScheduleLegend(statuses: ['Workout', 'Recovery', 'Rest']),
      ],
    );
  }
}
