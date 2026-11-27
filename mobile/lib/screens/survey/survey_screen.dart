part of '../core_up_screens.dart';

enum SurveyFocus { auto, assessment, training, nutrition }

enum _Step {
  ability,
  safetyGoal,
  level,
  trainingPrefs,
  recovery,
  nutritionConsent,
  nutritionScreening,
  nutritionBody,
  nutritionFood,
  done,
}

/// Short, stepwise survey driven by GET /api/profile/readiness. Only sections
/// the server reports as missing are asked (unless the user opens one to edit).
/// Each step saves a server draft (PUT /api/profile/readiness/{section}) with
/// its revision, so leaving and reopening the app resumes where it stopped.
class SurveyScreen extends StatefulWidget {
  const SurveyScreen({super.key, this.focus = SurveyFocus.auto});
  final SurveyFocus focus;
  @override
  State<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends State<SurveyScreen> {
  List<_Step> _steps = [];
  int _index = 0;
  bool _ready = false, _busy = false;
  String? _error, _notice;

  // Assessment (questionnaire v1)
  final List<int?> _answers = List.filled(7, null);
  String? _assessmentRevision;
  Map<String, dynamic>? _recommendation;
  String _level = 'Beginner';

  // Training draft
  String? _trainingRevision;
  bool _trainingConsent = false;
  int? _minutes;
  Set<String> _days = {};
  String? _trainingGoal;

  // Recovery check-in
  String? _recovery;
  bool? _pain;
  bool _checkInConsent = false;

  // Nutrition draft
  String? _nutritionRevision;
  bool? _nutritionConsent;
  String? _screening, _branch, _activity, _nutritionGoal;
  String _preference = 'NoPreference';
  bool _basket = true, _confirmMeasurements = false;
  final List<String> _avoid = [];
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _avoidInput = TextEditingController();

  ReadinessProvider get _readiness => context.read<ReadinessProvider>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    for (final c in [_age, _height, _weight, _avoidInput]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _ready = false;
      _error = null;
    });
    final ok = await _readiness.load();
    if (!mounted) return;
    final data = _readiness.data;
    if (!ok || data == null) {
      setState(
        () => _error = _readiness.error ?? 'Chưa tải được trạng thái hồ sơ.',
      );
      return;
    }
    await context.read<ProfileProvider>().load();
    if (!mounted) return;
    _prefill(data);
    setState(() {
      _steps = _plan(data);
      _index = 0;
      _ready = true;
    });
  }

  void _prefill(SurveyReadiness data, {bool keepTyped = false}) {
    _assessmentRevision = data.assessmentDraft?.revision;
    _trainingRevision = data.trainingDraft?.revision;
    _nutritionRevision = data.nutritionDraft?.revision;
    if (keepTyped) return;
    final profile = context.read<ProfileProvider>().data;
    final saved = (profile?['assessment'] as Map?)?['answers'] as List?;
    final draftAnswers = data.assessmentDraft?.answers;
    for (var i = 0; i < 7; i++) {
      _answers[i] =
          draftAnswers?[i] ??
          (saved != null && saved.length == 7
              ? (saved[i] as num).toInt()
              : null);
    }
    _level =
        data.assessmentDraft?.text('userSelectedLevel') ??
        profile?['fitnessLevel']?.toString() ??
        'Beginner';

    final t = data.trainingDraft;
    _trainingConsent = t?.granted ?? false;
    _minutes = t?.integer('preferredMinutes');
    _days = (t?.weekdays ?? const <String>[]).toSet();
    _trainingGoal = t?.text('goal');

    final n = data.nutritionDraft;
    _nutritionConsent = n == null
        ? null
        : n.granted
        ? true
        : n.declined
        ? false
        : null;
    _screening = n?.text('screening');
    _branch = n?.text('equationBranch');
    _activity = n?.text('activityBeyondCore');
    _preference = n?.text('preference') ?? 'NoPreference';
    _nutritionGoal = n?.text('goal');
    _basket = n == null || !n.granted
        ? true
        : n.inputs['includeFoodBasket'] == true;
    _avoid
      ..clear()
      ..addAll(n?.avoidedFoods ?? const []);
    _age.text = n?.integer('ageYears')?.toString() ?? '';
    final needsCurrentMeasurements = data.reeMissingFields.contains(
      'confirmCurrentMeasurements',
    );
    final h = needsCurrentMeasurements
        ? data.heightCm
        : n?.decimal('heightCm') ?? data.heightCm;
    final w = needsCurrentMeasurements
        ? data.weightKg
        : n?.decimal('weightKg') ?? data.weightKg;
    _height.text = h == null ? '' : _trim(h);
    _weight.text = w == null ? '' : _trim(w);
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  List<_Step> _plan(SurveyReadiness data) {
    final steps = <_Step>[];
    final focus = widget.focus;
    final training = data.training.missingFields.toSet();
    final nutrition = data.nutrition.missingFields.toSet();
    if (focus == SurveyFocus.assessment ||
        (focus == SurveyFocus.auto && data.assessment.incomplete)) {
      steps.addAll([_Step.ability, _Step.safetyGoal, _Step.level]);
    }
    if (data.premium) {
      final editTraining = focus == SurveyFocus.training;
      if (editTraining ||
          (focus == SurveyFocus.auto &&
              data.training.incomplete &&
              (training.contains('trainingConsent') ||
                  training.contains('preferredMinutes') ||
                  data.training.needsConsent))) {
        steps.add(_Step.trainingPrefs);
      }
      if ((editTraining || focus == SurveyFocus.auto) &&
          (training.contains('recentRecoveryCheckIn') ||
              training.contains('recovery') ||
              training.contains('painOrLimitation'))) {
        steps.add(_Step.recovery);
      }
      final editNutrition = focus == SurveyFocus.nutrition;
      if (editNutrition ||
          (focus == SurveyFocus.auto && data.nutrition.incomplete)) {
        final firstTime =
            data.nutritionDraft == null || !data.nutritionDraft!.granted;
        if (editNutrition ||
            firstTime ||
            nutrition.contains('nutritionConsent'))
          steps.add(_Step.nutritionConsent);
        if (editNutrition || firstTime || nutrition.contains('screening'))
          steps.add(_Step.nutritionScreening);
        if (editNutrition ||
            firstTime ||
            nutrition.contains('ageYears') ||
            data.reeMissingFields.contains('confirmCurrentMeasurements')) {
          steps.add(_Step.nutritionBody);
        }
        if (editNutrition || firstTime) steps.add(_Step.nutritionFood);
      } else if (focus == SurveyFocus.auto &&
          data.reeMissingFields.contains('confirmCurrentMeasurements')) {
        steps.add(_Step.nutritionBody);
      }
    }
    // Nothing missing: opening the survey means "review my answers".
    if (steps.isEmpty && focus == SurveyFocus.auto) {
      steps.addAll([_Step.ability, _Step.safetyGoal, _Step.level]);
      if (data.premium) {
        steps.addAll([
          _Step.trainingPrefs,
          _Step.nutritionConsent,
          _Step.nutritionScreening,
          _Step.nutritionBody,
          _Step.nutritionFood,
        ]);
      }
    }
    steps.add(_Step.done);
    return steps;
  }

  String _group(_Step s) => switch (s) {
    _Step.ability => 'Khả năng tập',
    _Step.safetyGoal => 'Mục tiêu & lưu ý an toàn',
    _Step.level => 'Xác nhận mức tập',
    _Step.trainingPrefs => 'Thời gian rảnh & mục tiêu',
    _Step.recovery => 'Vận động & phục hồi',
    _Step.nutritionConsent ||
    _Step.nutritionScreening ||
    _Step.nutritionBody ||
    _Step.nutritionFood => 'Dinh dưỡng',
    _Step.done => 'Hoàn tất',
  };

  // ───────────── draft saves ─────────────

  Map<String, dynamic> _assessmentInputs() => {
    'questionnaireVersion': 1,
    'answers': _answers,
    'userSelectedLevel': _level,
    'confirmHigherLevel': false,
  };

  Map<String, dynamic> _trainingInputs() => {
    'preferredMinutes': _minutes,
    'goal': _trainingGoal,
    if (_days.isNotEmpty)
      'availableWeekdays': weekdayNames.where(_days.contains).toList(),
  };

  double? _decimal(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Map<String, dynamic> _nutritionInputs() => {
    'screening': _screening,
    'equationBranch': _branch,
    'activityBeyondCore': _activity,
    'preference': _preference,
    'goal': _nutritionGoal,
    'ageYears': int.tryParse(_age.text.trim()),
    'heightCm': _decimal(_height),
    'weightKg': _decimal(_weight),
    if (_avoid.isNotEmpty) 'avoidedFoods': List<String>.from(_avoid),
    'includeFoodBasket': _basket,
  };

  /// Returns true when saved. On 409 the newest server state is loaded, the
  /// revision refreshed and the user's typed answers kept for a retry.
  Future<bool> _save(
    String section, {
    String? consent,
    String? version,
    required Map<String, dynamic> inputs,
    bool confirm = false,
  }) async {
    final revision = switch (section) {
      'assessment' => _assessmentRevision,
      'training' => _trainingRevision,
      _ => _nutritionRevision,
    };
    try {
      final draft = await _readiness.saveDraft(
        section,
        revision: revision,
        consent: consent,
        consentVersion: version,
        inputs: inputs,
        confirmCurrentMeasurements: confirm,
      );
      if (draft == null) {
        if (mounted)
          setState(
            () => _error =
                _readiness.error ??
                'Chưa lưu được. Kiểm tra kết nối và thử lại.',
          );
        return false;
      }
      switch (section) {
        case 'assessment':
          _assessmentRevision = draft.revision;
        case 'training':
          _trainingRevision = draft.revision;
        default:
          _nutritionRevision = draft.revision;
      }
      return true;
    } on SurveyConflict catch (e) {
      if (!mounted) return false;
      final data = _readiness.data;
      if (data != null) _prefill(data, keepTyped: true);
      setState(
        () => _notice =
            '${e.message} Đã tải phiên bản mới nhất; câu trả lời bạn đang nhập vẫn được giữ, hãy bấm Tiếp tục để lưu lại.',
      );
      return false;
    }
  }

  // ───────────── step actions ─────────────

  Future<void> _next() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    var advance = false;
    try {
      advance = await _submit(_steps[_index]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!advance || !mounted) return;
    var next = _index + 1;
    // Declining nutrition skips the rest of that section.
    if (_steps[_index] == _Step.nutritionConsent &&
        _nutritionConsent == false) {
      while (next < _steps.length && _group(_steps[next]) == 'Dinh dưỡng') {
        next++;
      }
    }
    setState(() => _index = next.clamp(0, _steps.length - 1));
    if (_steps[_index] == _Step.done) await _readiness.load();
  }

  bool _fail(String message) {
    if (mounted) setState(() => _error = message);
    return false;
  }

  Future<bool> _saveNutrition({bool confirm = false}) => _save(
    'nutrition',
    consent: 'Granted',
    version: nutritionConsentVersion,
    inputs: _nutritionInputs(),
    confirm: confirm,
  );

  Future<bool> _submit(_Step step) async {
    switch (step) {
      case _Step.ability:
        if (!_answers.take(5).every((a) => a != null))
          return _fail('Vui lòng trả lời đủ 5 câu hỏi.');
        return _save('assessment', inputs: _assessmentInputs());
      case _Step.safetyGoal:
        if (_answers[5] == null || _answers[6] == null)
          return _fail('Vui lòng trả lời 2 câu hỏi.');
        if (!await _save('assessment', inputs: _assessmentInputs()))
          return false;
        if (!mounted) return false;
        final profile = context.read<ProfileProvider>();
        final result = await profile.recommend(_answers.cast<int>());
        if (result == null)
          return _fail(profile.error ?? 'Chưa lấy được gợi ý mức tập.');
        _recommendation = result;
        final allowed = _allowedLevels;
        final recommended =
            result['recommendedLevel']?.toString() ?? 'Beginner';
        if (!allowed.contains(_level))
          _level = allowed.contains(recommended) ? recommended : allowed.first;
        return true;
      case _Step.level:
        return _confirmAssessment();
      case _Step.trainingPrefs:
        if (!_trainingConsent)
          return _fail('Cần đồng ý để Core-Up dùng thông tin cho lịch tập.');
        if (_minutes == null) return _fail('Chọn thời lượng mỗi buổi.');
        return _save(
          'training',
          consent: 'Granted',
          version: trainingConsentVersion,
          inputs: _trainingInputs(),
        );
      case _Step.recovery:
        return _saveRecovery();
      case _Step.nutritionConsent:
        if (_nutritionConsent == null)
          return _fail('Chọn một lựa chọn để tiếp tục.');
        if (_nutritionConsent == false)
          return _save('nutrition', consent: 'Declined', inputs: const {});
        return _saveNutrition();
      case _Step.nutritionScreening:
        if (_screening == null)
          return _fail('Chọn câu trả lời cho câu hỏi sàng lọc.');
        return _saveNutrition();
      case _Step.nutritionBody:
        final age = int.tryParse(_age.text.trim());
        final h = _decimal(_height), w = _decimal(_weight);
        if (_age.text.trim().isNotEmpty &&
            (age == null || age < 18 || age > 120))
          return _fail('Tuổi cần từ 18 đến 120.');
        if (_height.text.trim().isNotEmpty && (h == null || h < 100 || h > 250))
          return _fail('Chiều cao cần trong khoảng 100–250 cm.');
        if (_weight.text.trim().isNotEmpty && (w == null || w < 30 || w > 300))
          return _fail('Cân nặng cần trong khoảng 30–300 kg.');
        if (_confirmMeasurements && (h == null || w == null))
          return _fail('Nhập cả chiều cao và cân nặng để xác nhận.');
        return _saveNutrition(confirm: _confirmMeasurements);
      case _Step.nutritionFood:
        if (_avoidInput.text.trim().isNotEmpty) _addAvoid();
        return _saveNutrition();
      case _Step.done:
        return false;
    }
  }

  List<String> get _allowedLevels {
    final values = _recommendation?['allowedLevels'] as List?;
    final levels = values
        ?.whereType<String>()
        .where(_fitnessLevels.contains)
        .toList();
    return levels == null || levels.isEmpty ? ['Beginner'] : levels;
  }

  Future<bool> _confirmAssessment() async {
    final rec = _recommendation;
    if (rec == null) return _fail('Hãy quay lại để xem gợi ý mức tập.');
    var higher = false;
    if (_fitnessLevels.indexOf(_level) >
        _fitnessLevels.indexOf(rec['recommendedLevel'].toString())) {
      higher =
          await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: const Text('Chọn mức cao hơn gợi ý?'),
              content: const Text(
                'Mức này có thể vượt khả năng hiện tại. Điểm questionnaire không chứng minh bạn tập an toàn. Chỉ tiếp tục nếu bạn kiểm soát được tư thế và sẵn sàng dừng khi cần.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(d, false),
                  child: const Text('Chọn lại'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(d, true),
                  child: const Text('Tôi hiểu và xác nhận'),
                ),
              ],
            ),
          ) ??
          false;
      if (!higher || !mounted) return false;
    }
    final profile = context.read<ProfileProvider>();
    final name = profile.data?['fullName']?.toString().trim();
    final ok = await profile.saveAssessment({
      'answers': _answers.cast<int>(),
      'userSelectedLevel': _level,
      'confirmHigherLevel': higher,
      if (name != null && name.isNotEmpty) 'fullName': name,
      'shareMeasurements': false,
    });
    if (!mounted) return false;
    if (!ok) return _fail(profile.error ?? 'Chưa lưu được mức tập.');
    _assessmentRevision =
        null; // The server removes the assessment draft on completion.
    await context.read<WorkoutProvider>().home();
    return true;
  }

  Future<bool> _saveRecovery() async {
    if (_recovery == null || _pain == null)
      return _fail('Trả lời mức hồi phục và tình trạng đau/hạn chế.');
    final premium = context.read<PremiumProvider>();
    await premium.loadCheckIns();
    if (!mounted) return false;
    final week = premium.thisWeekCheckIn;
    if (week != null) {
      final ok = await _readiness.completeRecovery(
        week.id,
        recovery: _recovery!,
        pain: _pain!,
      );
      return ok ||
          _fail(_readiness.error ?? 'Chưa lưu được phản hồi phục hồi.');
    }
    if (!_checkInConsent) return _fail('Cần đồng ý để lưu check-in phục hồi.');
    final created = await premium.submitCheckIn({
      'recovery': _recovery,
      'painOrLimitation': _pain,
    });
    return created != null || _fail(premium.error ?? 'Chưa lưu được check-in.');
  }

  void _addAvoid() {
    final text = _avoidInput.text.trim();
    if (text.isEmpty) return;
    if (text.length > 80) {
      setState(() => _error = 'Mỗi thực phẩm cần tránh tối đa 80 ký tự.');
      return;
    }
    if (_avoid.length >= 12) {
      setState(() => _error = 'Tối đa 12 thực phẩm cần tránh.');
      return;
    }
    setState(() {
      if (!_avoid.contains(text)) _avoid.add(text);
      _avoidInput.clear();
    });
  }

  // ───────────── UI ─────────────

  @override
  Widget build(BuildContext context) {
    final step = _ready ? _steps[_index] : null;
    final counted = _steps.where((s) => s != _Step.done).length;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _index == 0 || step == _Step.done,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0 && !_busy) setState(() => _index--);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Hồ sơ luyện tập'),
          actions: [
            if (step != null && step != _Step.done)
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Để sau'),
              ),
          ],
        ),
        body: SafeArea(
          child: step == null
              ? (_error != null
                    ? ErrorState(message: _error!, onRetry: _start)
                    : const Padding(
                        padding: EdgeInsets.all(20),
                        child: SkeletonList(),
                      ))
              : GestureDetector(
                  onTap: () => FocusScope.of(context).unfocus(),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                    children: [
                      if (step != _Step.done && counted > 0) ...[
                        Semantics(
                          label: 'Bước ${_index + 1} trên $counted',
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              minHeight: 6,
                              value: (_index + 1) / counted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'BƯỚC ${_index + 1}/$counted · ${_group(step).toUpperCase()}',
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 1,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_notice != null)
                        NoticeBanner(
                          _notice!,
                          tone: NoticeTone.warning,
                          title: 'Bản khảo sát đã thay đổi',
                        ),
                      ..._content(step),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: NoticeBanner(
                            _error!,
                            tone: NoticeTone.warning,
                          ),
                        ),
                      ],
                      if (step != _Step.done) ...[
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: step == _Step.level
                              ? 'XÁC NHẬN MỨC TẬP'
                              : 'TIẾP TỤC',
                          icon: Icons.arrow_forward_rounded,
                          loading: _busy,
                          onTap: _next,
                        ),
                        if (_index > 0)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() => _index--),
                            child: const Text('Quay lại'),
                          ),
                        Text(
                          'Câu trả lời được lưu sau mỗi bước. Bạn có thể dừng và tiếp tục sau.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _title(String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          body,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ],
    ),
  );

  Widget _question(int i) => FormSection(
    title: '${i + 1}. ${_fitnessQuestions[i]}',
    hint: i == 3
        ? 'Chỉ tự khai báo khả năng đã biết; không cần thử giữ Plank để trả lời.'
        : i >= 5
        ? 'Câu này không cộng điểm.'
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var j = 0; j < _fitnessOptions[i].length; j++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ChoiceChip(
              label: Text(_fitnessOptions[i][j], softWrap: true),
              selected: _answers[i] == j,
              onSelected: (_) => setState(() => _answers[i] = j),
            ),
          ),
      ],
    ),
  );

  Widget _numberField(
    TextEditingController c,
    String label,
    String suffix, {
    bool integer = false,
  }) => TextField(
    controller: c,
    keyboardType: TextInputType.numberWithOptions(decimal: !integer),
    inputFormatters: [
      FilteringTextInputFormatter.allow(
        RegExp(integer ? r'[0-9]' : r'[0-9.,]'),
      ),
    ],
    decoration: InputDecoration(labelText: label, suffixText: suffix),
  );

  static const _goalOptions = [
    ('LoseWeight', 'Giảm cân'),
    ('Maintain', 'Duy trì'),
    ('BuildMuscle', 'Tăng cơ'),
  ];

  List<Widget> _content(_Step step) {
    final readiness = context.watch<ReadinessProvider>();
    final data = readiness.data;
    switch (step) {
      case _Step.ability:
        return [
          _title(
            'Khả năng tập Core hiện tại',
            'Giúp Core-Up gợi ý mức Dễ/Vừa/Khó. Đây là phân loại của ứng dụng, không phải đánh giá y khoa.',
          ),
          for (var i = 0; i < 5; i++) _question(i),
        ];
      case _Step.safetyGoal:
        return [
          _title(
            'Mục tiêu và lưu ý an toàn',
            'Câu trả lời về đau hoặc chấn thương giúp hệ thống không đề xuất mức tập vượt khả năng.',
          ),
          _question(5),
          _question(6),
          if (_answers[6] != null && _answers[6] != 0)
            const NoticeBanner(
              'Có đau, chấn thương hoặc chưa chắc khả năng? Hãy hỏi chuyên viên y tế trước khi tập. Core-Up chỉ cho chọn mức Dễ và không tạo lịch cá nhân hóa khi còn lưu ý này.',
              tone: NoticeTone.danger,
              title: 'Lưu ý an toàn',
            ),
        ];
      case _Step.level:
        final rec = _recommendation;
        return [
          _title(
            'Gợi ý: ${_levelLabel(rec?['recommendedLevel']?.toString() ?? 'Beginner')}',
            rec?['explanation']?.toString() ?? '',
          ),
          for (final note in (rec?['safetyNotes'] as List? ?? const []))
            NoticeBanner(note.toString(), tone: NoticeTone.warning),
          FormSection(
            title: 'Mức bạn xác nhận',
            hint:
                'Đổi mức chỉ áp dụng cho buổi bắt đầu sau này; lịch sử được giữ nguyên.',
            child: ChoiceRow<String>(
              options: [for (final l in _allowedLevels) (l, _levelLabel(l))],
              value: _level,
              allowClear: false,
              onChanged: (v) => setState(() => _level = v ?? _level),
            ),
          ),
        ];
      case _Step.trainingPrefs:
        return [
          _title(
            'Thời gian rảnh & mục tiêu',
            'Dùng để dựng lịch Core 4 tuần. Không cần chiều cao, cân nặng hay BMI.',
          ),
          FormSection(
            title: 'Thời lượng mỗi buổi',
            child: ChoiceRow<int>(
              options: const [
                (10, '10 phút'),
                (15, '15 phút'),
                (20, '20 phút'),
                (30, '30 phút'),
                (45, '45 phút'),
              ],
              value: _minutes,
              onChanged: (v) => setState(() => _minutes = v),
            ),
          ),
          FormSection(
            title: 'Ngày bạn có thể tập (tùy chọn)',
            hint:
                'Bỏ trống để dùng ngày rảnh trong check-in. Lịch luôn giữ ít nhất một ngày nghỉ mỗi 7 ngày.',
            child: WeekdayPicker(
              selected: _days,
              onChanged: (v) => setState(() => _days = v),
            ),
          ),
          FormSection(
            title: 'Mục tiêu (tùy chọn)',
            hint: 'Bỏ trống để dùng mục tiêu trong hồ sơ.',
            child: ChoiceRow<String>(
              options: _goalOptions,
              value: _trainingGoal,
              onChanged: (v) => setState(() => _trainingGoal = v),
            ),
          ),
          ConsentTile(
            value: _trainingConsent,
            onChanged: (v) => setState(() => _trainingConsent = v),
            text:
                'Tôi đồng ý để Core-Up dùng hồ sơ, check-in và lịch sử tập để đề xuất lịch Premium. Tôi tự chấp nhận hoặc từ chối đề xuất.',
          ),
        ];
      case _Step.recovery:
        final hasWeek =
            context.watch<PremiumProvider>().thisWeekCheckIn != null;
        return [
          _title(
            'Vận động & phục hồi',
            'Lịch Premium cần biết bạn đã hồi phục chưa và có đau hay hạn chế vận động không.',
          ),
          FormSection(
            title: 'Mức hồi phục so với buổi gần nhất',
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
            child: ChoiceRow<bool>(
              options: const [(false, 'Không'), (true, 'Có')],
              value: _pain,
              onChanged: (v) => setState(() => _pain = v),
            ),
          ),
          if (_pain == true)
            const NoticeBanner(
              'Dừng các động tác gây đau và trao đổi với chuyên viên y tế trước khi bắt đầu hoặc tăng mức tập.',
              tone: NoticeTone.danger,
              title: 'Lưu ý an toàn',
            ),
          if (!hasWeek)
            ConsentTile(
              value: _checkInConsent,
              onChanged: (v) => setState(() => _checkInConsent = v),
              text:
                  'Tôi đồng ý để Core-Up lưu check-in phục hồi tuần này cho lịch Premium.',
            ),
        ];
      case _Step.nutritionConsent:
        return [
          _title(
            'Hướng dẫn dinh dưỡng tổng quát',
            'Phần này tùy chọn và độc lập với lịch tập. Core-Up chỉ ước tính năng lượng lúc nghỉ (REE) khi đủ số đo và không thay thế tư vấn chuyên môn.',
          ),
          const Center(
            child: CoreUpIllustration(CoreIllustration.nutrition, size: 120),
          ),
          const SizedBox(height: 12),
          ChoiceRow<bool>(
            options: const [
              (true, 'Đồng ý dùng thông tin dinh dưỡng'),
              (false, 'Không dùng phần này'),
            ],
            value: _nutritionConsent,
            onChanged: (v) => setState(() => _nutritionConsent = v),
          ),
        ];
      case _Step.nutritionScreening:
        return [
          _title(
            'Câu hỏi sàng lọc',
            'Nếu bạn cần chế độ ăn riêng theo chỉ định, Core-Up sẽ không đưa ra ước tính mà khuyên trao đổi với chuyên viên.',
          ),
          FormSection(
            title:
                'Bạn có tình trạng sức khỏe hoặc chế độ ăn cần chuyên viên hướng dẫn riêng không?',
            hint:
                'Ví dụ: đang mang thai hoặc cho con bú, bệnh lý cần chế độ ăn riêng, chế độ ăn do bác sĩ chỉ định.',
            child: ChoiceRow<String>(
              options: const [
                ('NoListedFlags', 'Không'),
                ('HasListedFlags', 'Có'),
                ('Unsure', 'Chưa chắc'),
              ],
              value: _screening,
              onChanged: (v) => setState(() => _screening = v),
            ),
          ),
          if (_screening == 'HasListedFlags' || _screening == 'Unsure')
            const NoticeBanner(
              'Core-Up sẽ không cá nhân hóa dinh dưỡng trong trường hợp này. Hãy trao đổi với chuyên viên dinh dưỡng phù hợp.',
              tone: NoticeTone.warning,
            ),
        ];
      case _Step.nutritionBody:
        final hasDob = data?.dateOfBirth != null;
        final needsConfirm =
            data?.reeMissingFields.contains('confirmCurrentMeasurements') ==
            true;
        return [
          _title(
            'Số đo cho ước tính REE',
            'Tất cả tùy chọn. Bỏ trống vẫn xem được hướng dẫn chung, chỉ không có REE.',
          ),
          if (!hasDob || _age.text.isNotEmpty) ...[
            _numberField(_age, 'Tuổi', 'tuổi', integer: true),
            const SizedBox(height: 10),
          ] else
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: InfoLine('Tuổi', 'Theo ngày sinh trong hồ sơ'),
            ),
          Row(
            children: [
              Expanded(child: _numberField(_height, 'Chiều cao', 'cm')),
              const SizedBox(width: 10),
              Expanded(child: _numberField(_weight, 'Cân nặng', 'kg')),
            ],
          ),
          if (data?.heightCm != null || data?.weightKg != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Đã điền sẵn từ hồ sơ. Sửa nếu số đo hiện tại đã khác.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (needsConfirm)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _confirmMeasurements,
              onChanged: (v) =>
                  setState(() => _confirmMeasurements = v ?? false),
              title: const Text('Xác nhận đây là số đo hiện tại của tôi'),
              subtitle: const Text(
                'Hồ sơ đã thay đổi sau lần khảo sát trước nên cần xác nhận lại.',
              ),
            ),
          const SizedBox(height: 14),
          FormSection(
            title: 'Hệ số phương trình REE (tùy chọn)',
            hint:
                'Phương trình Mifflin-St Jeor dùng hệ số nam hoặc nữ. Không chọn thì REE không được tính.',
            child: ChoiceRow<String>(
              options: const [
                ('MaleCoefficient', 'Hệ số nam'),
                ('FemaleCoefficient', 'Hệ số nữ'),
              ],
              value: _branch,
              onChanged: (v) => setState(() => _branch = v),
            ),
          ),
          FormSection(
            title: 'Vận động ngoài giờ tập Core (tùy chọn)',
            child: ChoiceRow<String>(
              options: const [
                ('MostlySeated', 'Chủ yếu ngồi'),
                ('RegularMovement', 'Đi lại thường xuyên'),
                ('PhysicallyDemanding', 'Lao động nặng'),
              ],
              value: _activity,
              onChanged: (v) => setState(() => _activity = v),
            ),
          ),
        ];
      case _Step.nutritionFood:
        return [
          _title(
            'Kiểu ăn & thực phẩm cần tránh',
            'Dùng để chọn nguyên liệu trong giỏ minh họa. Có dị ứng thì luôn kiểm tra nhãn thực phẩm.',
          ),
          FormSection(
            title: 'Kiểu ăn',
            child: ChoiceRow<String>(
              options: const [
                ('NoPreference', 'Không ưu tiên'),
                ('PlantBased', 'Thuần thực vật'),
              ],
              value: _preference,
              allowClear: false,
              onChanged: (v) => setState(() => _preference = v ?? _preference),
            ),
          ),
          FormSection(
            title: 'Thực phẩm cần tránh (tối đa 12)',
            hint:
                'Nếu có món giỏ minh họa chưa nhận diện được, Core-Up sẽ không tạo giỏ.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _avoidInput,
                        onSubmitted: (_) => _addAvoid(),
                        decoration: const InputDecoration(
                          hintText: 'Nhập tên thực phẩm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Thêm',
                      onPressed: _addAvoid,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in _avoid)
                      InputChip(
                        label: Text(item),
                        onDeleted: () => setState(() => _avoid.remove(item)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          FormSection(
            title: 'Mục tiêu (tùy chọn)',
            child: ChoiceRow<String>(
              options: _goalOptions,
              value: _nutritionGoal,
              onChanged: (v) => setState(() => _nutritionGoal = v),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kèm giỏ nguyên liệu minh họa ngày 1'),
            value: _basket,
            onChanged: (v) => setState(() => _basket = v),
          ),
        ];
      case _Step.done:
        final remaining = data?.actionableSections ?? const <String>[];
        return [
          const Center(
            child: CoreUpIllustration(CoreIllustration.success, size: 140),
          ),
          const SizedBox(height: 12),
          Text(
            remaining.isEmpty
                ? 'Đã lưu hồ sơ luyện tập'
                : 'Đã lưu các bước vừa trả lời',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          if (readiness.loading) const LinearProgressIndicator(),
          if (data != null && data.training.needsReview)
            NoticeBanner(
              data.training.warnings.isEmpty
                  ? 'Lịch cá nhân hóa tạm dừng vì lưu ý an toàn.'
                  : data.training.warnings.join('\n'),
              tone: NoticeTone.danger,
              title: 'Chưa thể tạo lịch cá nhân hóa',
            ),
          if (data != null && remaining.isNotEmpty)
            NoticeBanner(
              [
                ...data.assessment.missingFields,
                if (data.premium) ...data.training.missingFields,
                if (data.premium) ...data.nutrition.missingFields,
              ].toSet().map(readinessFieldLabel).join(' · '),
              tone: NoticeTone.warning,
              title: 'Còn thiếu',
            ),
          if (data != null && data.premium && data.trainingPlanReady) ...[
            PrimaryButton(
              label: 'XEM ĐỀ XUẤT LỊCH TẬP',
              icon: Icons.tune_rounded,
              onTap: () => Navigator.of(
                context,
              ).pushReplacement(fadeRoute(const TrainingProposalScreen())),
            ),
            const SizedBox(height: 8),
          ],
          if (data != null && data.premium && data.nutritionReady) ...[
            SecondaryButton(
              label: 'XEM DINH DƯỠNG HÔM NAY',
              icon: Icons.restaurant_menu_rounded,
              onTap: () => Navigator.of(
                context,
              ).pushReplacement(fadeRoute(const NutritionGuidanceScreen())),
            ),
            const SizedBox(height: 8),
          ],
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Về trang chủ'),
          ),
        ];
    }
  }
}
