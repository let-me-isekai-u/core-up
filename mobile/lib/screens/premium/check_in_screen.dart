part of '../core_up_screens.dart';

/// POST /api/premium/check-ins. Every field is optional except consent; the
/// backend requires at least one answer and accepts one check-in per week.
class WeeklyCheckInScreen extends StatefulWidget {
  const WeeklyCheckInScreen({super.key});
  @override
  State<WeeklyCheckInScreen> createState() => _WeeklyCheckInScreenState();
}

class _WeeklyCheckInScreenState extends State<WeeklyCheckInScreen> {
  bool _consent = false;
  String? _recovery;
  bool? _pain;
  int? _fatigue, _sleep, _rpe;
  Set<String> _days = {};
  final _weight = TextEditingController();
  final _waist = TextEditingController();
  final _height = TextEditingController();
  final _target = TextEditingController();
  final _notes = TextEditingController();
  String? _localError;

  @override
  void initState() {
    super.initState();
    context.read<PremiumProvider>().clearError();
  }

  @override
  void dispose() {
    for (final c in [_weight, _waist, _height, _target, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _decimal(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  String? _range(
    TextEditingController c,
    String label,
    double min,
    double max,
    String unit,
  ) {
    if (c.text.trim().isEmpty) return null;
    final v = _decimal(c);
    if (v == null || v < min || v > max)
      return '$label cần trong khoảng ${min.toInt()}–${max.toInt()} $unit.';
    return null;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final problems = [
      _range(_weight, 'Cân nặng', 30, 300, 'kg'),
      _range(_target, 'Cân nặng mục tiêu', 30, 300, 'kg'),
      _range(_waist, 'Vòng eo', 40, 250, 'cm'),
      _range(_height, 'Chiều cao', 100, 250, 'cm'),
    ].whereType<String>().toList();
    final answered =
        _recovery != null ||
        _pain != null ||
        _fatigue != null ||
        _sleep != null ||
        _rpe != null ||
        _days.isNotEmpty ||
        [
          _weight,
          _waist,
          _height,
          _target,
          _notes,
        ].any((c) => c.text.trim().isNotEmpty);
    setState(() {
      _localError = !_consent
          ? 'Cần đồng ý để lưu check-in. Bạn có thể bỏ qua check-in tuần này.'
          : problems.isNotEmpty
          ? problems.first
          : !answered
          ? 'Nhập ít nhất một thông tin, hoặc quay lại để bỏ qua.'
          : null;
    });
    if (_localError != null) return;
    final created = await context.read<PremiumProvider>().submitCheckIn({
      if (_recovery != null) 'recovery': _recovery,
      if (_pain != null) 'painOrLimitation': _pain,
      if (_fatigue != null) 'fatigue': _fatigue,
      if (_sleep != null) 'sleepQuality': _sleep,
      if (_rpe != null) 'rpe': _rpe,
      if (_days.isNotEmpty)
        'availableWeekdays': weekdayNames.where(_days.contains).toList(),
      if (_decimal(_weight) != null) 'weightKg': _decimal(_weight),
      if (_decimal(_target) != null) 'targetWeightKg': _decimal(_target),
      if (_decimal(_waist) != null) 'waistCm': _decimal(_waist),
      if (_decimal(_height) != null) 'heightCm': _decimal(_height),
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
    });
    if (!mounted) return;
    if (created != null) Navigator.of(context).pop(true);
  }

  Widget _number(TextEditingController c, String label, String suffix) =>
      Expanded(
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: label, suffixText: suffix),
        ),
      );

  List<(int, String)> _scale(int from, int to) => [
    for (var i = from; i <= to; i++) (i, '$i'),
  ];

  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    final error = _localError ?? premium.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Check-in tuần này')),
      body: SafeArea(
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const Center(
                child: CoreUpIllustration(CoreIllustration.checkIn, size: 120),
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                'Trả lời nhanh về phục hồi trong tuần. Bỏ trống câu bạn không muốn trả lời; số đo không dùng để tăng liều bài.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: AppSpace.xl),
              FormSection(
                title: 'Mức hồi phục so với buổi gần nhất',
                hint: 'Cần cho đề xuất giáo trình và để bắt đầu buổi Premium.',
                child: ChoiceRow<String>(
                  options: const [
                    ('Recovered', 'Đã hồi phục'),
                    ('Partial', 'Một phần'),
                    ('NotRecovered', 'Chưa hồi phục'),
                  ],
                  value: _recovery,
                  onChanged: (v) => setState(() => _recovery = v),
                ),
              ),
              FormSection(
                title: 'Bạn có đau hoặc hạn chế vận động không?',
                hint: 'Cần cho đề xuất giáo trình.',
                child: ChoiceRow<bool>(
                  options: const [(false, 'Không'), (true, 'Có')],
                  value: _pain,
                  onChanged: (v) => setState(() => _pain = v),
                ),
              ),
              if (_pain == true)
                const NoticeBanner(
                  'Dừng các động tác gây đau và trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập. Core-Up sẽ không đề xuất tăng tải khi bạn báo đau.',
                  tone: NoticeTone.danger,
                ),
              FormSection(
                title: 'Mức mệt mỏi',
                hint: '1 = rất khỏe · 5 = rất mệt',
                child: ChoiceRow<int>(
                  options: _scale(1, 5),
                  value: _fatigue,
                  onChanged: (v) => setState(() => _fatigue = v),
                ),
              ),
              FormSection(
                title: 'Chất lượng giấc ngủ',
                hint: '1 = rất kém · 5 = rất tốt',
                child: ChoiceRow<int>(
                  options: _scale(1, 5),
                  value: _sleep,
                  onChanged: (v) => setState(() => _sleep = v),
                ),
              ),
              FormSection(
                title: 'Mức gắng sức buổi gần nhất (RPE)',
                hint: '0 = nghỉ ngơi · 10 = gắng sức tối đa',
                child: ChoiceRow<int>(
                  options: _scale(0, 10),
                  value: _rpe,
                  onChanged: (v) => setState(() => _rpe = v),
                ),
              ),
              FormSection(
                title: 'Ngày bạn có thể tập',
                hint:
                    'Lịch vẫn luôn giữ ít nhất một ngày nghỉ trong mỗi 7 ngày.',
                child: WeekdayPicker(
                  selected: _days,
                  onChanged: (v) => setState(() => _days = v),
                ),
              ),
              FormSection(
                title: 'Số đo hiện tại (tùy chọn)',
                child: Column(
                  children: [
                    Row(
                      children: [
                        _number(_weight, 'Cân nặng', 'kg'),
                        const SizedBox(width: 10),
                        _number(_waist, 'Vòng eo', 'cm'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _number(_height, 'Chiều cao', 'cm'),
                        const SizedBox(width: 10),
                        _number(_target, 'Mục tiêu', 'kg'),
                      ],
                    ),
                  ],
                ),
              ),
              FormSection(
                title: 'Ghi chú',
                child: TextField(
                  controller: _notes,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Ví dụ: tuần này bận, chỉ rảnh buổi tối',
                  ),
                ),
              ),
              ConsentTile(
                value: _consent,
                onChanged: (v) => setState(() => _consent = v),
                text:
                    'Tôi đồng ý để Core-Up lưu câu trả lời check-in này nhằm lập lịch và đề xuất giáo trình Premium cho tài khoản của tôi.',
              ),
              const SizedBox(height: AppSpace.md),
              if (error != null) NoticeBanner(error, tone: NoticeTone.warning),
              PrimaryButton(
                label: 'LƯU CHECK-IN',
                icon: Icons.check_rounded,
                loading: premium.submitting,
                onTap: _submit,
              ),
              const SizedBox(height: AppSpace.sm),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Bỏ qua tuần này'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
