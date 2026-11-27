part of '../core_up_screens.dart';

/// Label, colour and glyph for backend ScheduleStatus / CoreDayKind values.
(String, Color, DayGlyph) scheduleStatusStyle(
  BuildContext context,
  String status,
) {
  final c = CoreStatusColors.of(context);
  return switch (status) {
    'Workout' => ('Ngày tập', c.workout, DayGlyph.workout),
    'Completed' => ('Đã hoàn thành', c.completed, DayGlyph.completed),
    'Rest' => ('Nghỉ', c.rest, DayGlyph.rest),
    'Recovery' => ('Phục hồi', c.recovery, DayGlyph.recovery),
    'Missed' => ('Đã lỡ', c.missed, DayGlyph.missed),
    'Rescheduled' => ('Đã dời', c.rescheduled, DayGlyph.rescheduled),
    _ => (
      'Chưa lên lịch',
      Theme.of(context).colorScheme.onSurfaceVariant,
      DayGlyph.unplanned,
    ),
  };
}

String recoveryLabel(String? value) => switch (value) {
  'Recovered' => 'Đã hồi phục',
  'Partial' => 'Hồi phục một phần',
  'NotRecovered' => 'Chưa hồi phục',
  _ => 'Chưa trả lời',
};

String proposalStateLabel(String? state) => switch (state) {
  'Pending' => 'Chờ quyết định',
  'Accepted' => 'Đã chấp nhận',
  'Rejected' => 'Đã từ chối',
  'Deferred' => 'Để sau',
  _ => 'Chưa có',
};

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
String vnWeekday(DateTime d) => weekdayShort[weekdayName(d)]!;
String vnShortDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
String vnDayLabel(DateTime d) => '${vnWeekday(d)}, ${vnShortDate(d)}';

class ScheduleLegend extends StatelessWidget {
  const ScheduleLegend({
    super.key,
    this.statuses = const [
      'Workout',
      'Completed',
      'Recovery',
      'Rest',
      'Missed',
      'Rescheduled',
    ],
  });
  final List<String> statuses;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 8,
    children: [
      for (final status in statuses)
        Builder(
          builder: (context) {
            final (label, color, glyph) = scheduleStatusStyle(context, status);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DayStatusGlyph(glyph, color: color, size: 14),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
    ],
  );
}

/// Small reusable choice-chip group used across Premium forms.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.allowClear = true,
  });
  final List<(T, String)> options;
  final T? value;
  final ValueChanged<T?> onChanged;
  final bool allowClear;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (option, label) in options)
        ChoiceChip(
          label: Text(label),
          selected: value == option,
          onSelected: (selected) =>
              onChanged(selected ? option : (allowClear ? null : value)),
        ),
    ],
  );
}

class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.title,
    this.hint,
    required this.child,
  });
  final String title;
  final String? hint;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
        ),
        if (hint != null) ...[
          const SizedBox(height: 3),
          Text(
            hint!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: AppSpace.sm + 2),
        child,
      ],
    ),
  );
}

class WeekdayPicker extends StatelessWidget {
  const WeekdayPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final day in weekdayNames)
        FilterChip(
          label: Text(weekdayShort[day]!),
          selected: selected.contains(day),
          onSelected: (on) =>
              onChanged(on ? {...selected, day} : ({...selected}..remove(day))),
        ),
    ],
  );
}

class ConsentTile extends StatelessWidget {
  const ConsentTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.text,
  });
  final bool value;
  final ValueChanged<bool> onChanged;
  final String text;
  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    borderColor: value
        ? Theme.of(context).colorScheme.primary.withValues(alpha: .6)
        : null,
    child: CheckboxListTile(
      value: value,
      onChanged: (v) => onChanged(v ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.4)),
    ),
  );
}

class BulletList extends StatelessWidget {
  const BulletList(
    this.items, {
    super.key,
    this.icon = Icons.check_rounded,
    this.color,
  });
  final List<String> items;
  final IconData icon;
  final Color? color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final item in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  icon,
                  size: 16,
                  color: color ?? Theme.of(context).colorScheme.secondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(item, style: const TextStyle(height: 1.4))),
            ],
          ),
        ),
    ],
  );
}

class SourceList extends StatelessWidget {
  const SourceList(this.sources, {super.key});
  final List<String> sources;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final source in sources)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: SelectableText(
            source,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
    ],
  );
}

/// Real Premium benefits as implemented by the backend (2026-11-26).
const premiumBenefits = [
  (
    Icons.tune_rounded,
    'Đề xuất giáo trình Core theo check-in',
    'Dựa trên mức đã xác nhận, phục hồi và ngày rảnh. Bạn tự chấp nhận, từ chối hoặc để sau.',
  ),
  (
    Icons.event_available_outlined,
    'Lịch tập & phục hồi',
    'Ngày tập, nghỉ, phục hồi theo múi giờ của bạn; dời buổi có kiểm tra ngày nghỉ.',
  ),
  (
    Icons.restaurant_menu_rounded,
    'Hướng dẫn dinh dưỡng tổng quát',
    'Ước tính REE khi đủ dữ liệu và giỏ thực phẩm minh họa; không phải thực đơn cá nhân.',
  ),
  (
    Icons.do_not_disturb_on_outlined,
    'Không quảng cáo mô phỏng',
    'Ẩn quảng cáo mô phỏng giữa các bài khi quyền Premium được xác minh.',
  ),
];

class PremiumBenefitList extends StatelessWidget {
  const PremiumBenefitList({super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (icon, title, body) in premiumBenefits)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(
                icon,
                color: CoreStatusColors.of(context).premium,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.35,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

bool _canShowPremiumOffer(EntitlementProvider entitlement) =>
    entitlement.auth.isAuthenticated &&
    entitlement.isKnown &&
    !entitlement.hasPremium;

Future<void> openPaywall(BuildContext context) async {
  if (!_canShowPremiumOffer(context.read<EntitlementProvider>())) return;
  final paid = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => const PremiumPaywallScreen(),
      fullscreenDialog: true,
    ),
  );
  if (context.mounted && paid == true) {
    ShellTabs.maybeOf(context)?.select(shellPremiumTab);
  }
}

class PremiumLockedView extends StatelessWidget {
  const PremiumLockedView({super.key, this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    final caption = switch (status) {
      'Revoked' =>
        'Quyền Premium đã bị thu hồi. Bạn vẫn có thể tiếp tục tập với Free.',
      'Expired' =>
        'Quyền Premium đã hết hạn. Bạn vẫn có thể tiếp tục tập với Free.',
      _ =>
        'Lên lịch tập theo tuần và nhận gợi ý phục hồi, ăn uống theo thông tin bạn chia sẻ.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: CoreUpIllustration(CoreIllustration.locked, size: 150),
        ),
        const SizedBox(height: AppSpace.md),
        const Text(
          'Tập theo lịch của bạn',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        PrimaryButton(
          label: 'NÂNG CẤP PREMIUM',
          icon: Icons.workspace_premium_outlined,
          onTap: () => openPaywall(context),
        ),
        const SizedBox(height: AppSpace.lg),
        const SurfaceCard(child: PremiumBenefitList()),
      ],
    );
  }
}
