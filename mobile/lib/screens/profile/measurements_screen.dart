part of '../core_up_screens.dart';

num? _profileMeasurement(Object? value, num min, num max) =>
    value is num && value.isFinite && value >= min && value <= max
    ? value
    : null;

class BodyMeasurementsCard extends StatefulWidget {
  const BodyMeasurementsCard({super.key, this.allowDefer = false});

  final bool allowDefer;

  @override
  State<BodyMeasurementsCard> createState() => _BodyMeasurementsCardState();
}

class _BodyMeasurementsCardState extends State<BodyMeasurementsCard> {
  String? _deferralKey;
  bool? _deferred;

  void _loadDeferral(AuthProvider auth, String? profileId) {
    final key = auth.userId ?? profileId;
    if (!widget.allowDefer || key == _deferralKey) return;
    _deferralKey = key;
    _deferred = null;
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _deferralKey != key) return;
      var deferred = false;
      try {
        final storage = auth.localStorage;
        deferred =
            await storage.isMeasurementReviewDeferred(key) ||
            (profileId != null &&
                profileId != key &&
                await storage.isMeasurementReviewDeferred(profileId));
      } catch (_) {
        // The optional reminder never blocks access to the profile.
      }
      if (mounted && _deferralKey == key && _deferred == null) {
        setState(() => _deferred = deferred);
      }
    });
  }

  void _defer(AuthProvider auth) {
    setState(() => _deferred = true);
    final key = _deferralKey;
    if (key != null) {
      unawaited(
        auth.localStorage.deferMeasurementReview(key).catchError((Object _) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAuthenticated) return const SizedBox.shrink();
    final provider = context.watch<ProfileProvider>();
    final profile = provider.data;
    final height = _profileMeasurement(profile?['heightCm'], 100, 250);
    final weight = _profileMeasurement(profile?['weightKg'], 30, 300);
    final bmi = height != null && weight != null
        ? _profileMeasurement(profile?['bmi'], 1, 300)
        : null;
    final missing = height == null || weight == null;
    final canEdit = profile != null || provider.missing;
    if (canEdit) _loadDeferral(auth, profile?['id']?.toString());
    final prompt =
        widget.allowDefer &&
        canEdit &&
        missing &&
        (_deferred == false || _deferralKey == null && _deferred != true);
    final surveyNeedsAttention =
        widget.allowDefer &&
        context.watch<ReadinessProvider>().data?.surveyIncomplete == true;

    Future<void> edit() async {
      final result = await Navigator.of(
        context,
      ).push<bool>(fadeRoute(const MeasurementsScreen()));
      if (mounted && result == false && widget.allowDefer && missing)
        _defer(auth);
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.monitor_weight_outlined),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chỉ số cơ thể',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          if (!canEdit) ...[
            Text(provider.error ?? 'Đang tải số đo…'),
            if (!provider.loading && provider.error != null)
              TextButton(
                onPressed: provider.load,
                child: const Text('Thử lại'),
              ),
          ] else ...[
            InfoLine(
              'Chiều cao',
              height == null
                  ? 'Chưa cung cấp'
                  : '${_displayMeasurement(height)} cm',
            ),
            InfoLine(
              'Cân nặng',
              weight == null
                  ? 'Chưa cung cấp'
                  : '${_displayMeasurement(weight)} kg',
            ),
            InfoLine(
              'BMI',
              bmi == null ? 'Chưa đủ số đo' : '${bmi.toStringAsFixed(1)} kg/m²',
            ),
            if (prompt && !surveyNeedsAttention) ...[
              const SizedBox(height: AppSpace.sm),
              const Text('Bạn có thể bổ sung số đo để theo dõi chỉ số cơ thể.'),
            ],
            Wrap(
              spacing: 8,
              children: [
                if (prompt && !surveyNeedsAttention)
                  OutlinedButton(
                    onPressed: edit,
                    child: const Text('Bổ sung ngay'),
                  )
                else
                  TextButton(
                    onPressed: edit,
                    child: Text(missing ? 'Bổ sung số đo' : 'Cập nhật số đo'),
                  ),
                if (prompt)
                  TextButton(
                    onPressed: () => _defer(auth),
                    child: const Text('Để sau'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _displayMeasurement(num value) =>
    value == value.round() ? value.round().toString() : value.toString();

class MeasurementsScreen extends StatefulWidget {
  const MeasurementsScreen({super.key});

  @override
  State<MeasurementsScreen> createState() => _MeasurementsScreenState();
}

class _MeasurementsScreenState extends State<MeasurementsScreen> {
  final _form = GlobalKey<FormState>();
  final _height = TextEditingController(),
      _weight = TextEditingController(),
      _target = TextEditingController();
  bool _consent = false, _saving = false, _useForRee = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final profile = context.read<ProfileProvider>().data;
    _height.text = _initialValue(profile?['heightCm'], 100, 250);
    _weight.text = _initialValue(profile?['weightKg'], 30, 300);
    _target.text = _initialValue(profile?['targetWeightKg'], 30, 300);
  }

  String _initialValue(Object? value, num min, num max) {
    final number = _profileMeasurement(value, min, max);
    return number == null ? '' : _displayMeasurement(number);
  }

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    _target.dispose();
    super.dispose();
  }

  SurveyDraft? _draftForRee(SurveyReadiness? data) {
    final draft = data?.nutritionDraft;
    return data?.tier == 'Premium' &&
            data?.nutritionReady == true &&
            draft != null &&
            draft.granted &&
            draft.consentVersion == nutritionConsentVersion &&
            draft.text('equationBranch') != null
        ? draft
        : null;
  }

  Future<void> _save() async {
    if (_saving || !_consent || !_form.currentState!.validate()) return;
    final profile = context.read<ProfileProvider>();
    final readiness = context.read<ReadinessProvider>();
    final workout = context.read<WorkoutProvider>();
    final draft = _useForRee ? _draftForRee(readiness.data) : null;
    final height = _optionalNumber(_height.text);
    final weight = _optionalNumber(_weight.text);
    final target = _optionalNumber(_target.text);
    if (height == null &&
        weight == null &&
        target == null &&
        profile.data == null) {
      setState(() => _error = 'Nhập ít nhất một số đo hoặc chọn Để sau.');
      return;
    }
    if (draft != null && (height == null || weight == null)) {
      setState(() => _error = 'Cần cả chiều cao và cân nặng để dùng cho REE.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await profile.saveMeasurements({
      'heightCm': height,
      'weightKg': weight,
      'targetWeightKg': target,
    });
    if (!mounted) return;
    if (!saved) {
      setState(() {
        _saving = false;
        _error = profile.error ?? 'Chưa lưu được số đo. Hãy thử lại.';
      });
      return;
    }

    var reeSynced = false;
    if (draft != null) {
      try {
        reeSynced =
            await readiness.saveDraft(
              'nutrition',
              revision: draft.revision,
              consent: draft.consent,
              consentVersion: draft.consentVersion,
              inputs: {
                ...draft.inputs,
                'heightCm': profile.data?['heightCm'],
                'weightKg': profile.data?['weightKg'],
              },
              confirmCurrentMeasurements: true,
            ) !=
            null;
      } on SurveyConflict {
        // Keep the saved profile and the newer nutrition draft on the server.
      }
    }
    if (!mounted) return;
    unawaited(readiness.load());
    unawaited(workout.loadProgress());
    final message = !_useForRee
        ? 'Đã lưu số đo.'
        : reeSynced
        ? 'Đã lưu số đo và cập nhật dữ liệu dùng cho REE.'
        : 'Đã lưu số đo. Hãy xác nhận lại số đo dùng cho REE trong mục Dinh dưỡng.';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final canUseForRee =
        _draftForRee(context.watch<ReadinessProvider>().data) != null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Số đo cơ thể')),
        body: SafeArea(
          child: _saving
              ? const CoreUpChibiLoading(message: 'Đang lưu số đo...')
              : Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      const Text(
                        'Số đo là tùy chọn. Bạn có thể lưu từng chỉ số. Xóa một giá trị sẽ bỏ số đo hiện tại và giữ lịch sử cân nặng.',
                      ),
                      const SizedBox(height: AppSpace.lg),
                      _input(_height, 'Chiều cao (cm)', 100, 250),
                      const SizedBox(height: AppSpace.md),
                      _input(_weight, 'Cân nặng (kg)', 30, 300),
                      const SizedBox(height: AppSpace.md),
                      _input(
                        _target,
                        'Cân nặng mục tiêu (kg, tùy chọn)',
                        30,
                        300,
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Tôi đồng ý lưu các số đo trên'),
                        value: _consent,
                        onChanged: (value) =>
                            setState(() => _consent = value ?? false),
                      ),
                      if (canUseForRee)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Dùng số đo hiện tại để cập nhật REE',
                          ),
                          value: _useForRee,
                          onChanged: (value) =>
                              setState(() => _useForRee = value ?? false),
                        ),
                      if (_error != null)
                        NoticeBanner(_error!, tone: NoticeTone.warning),
                      PrimaryButton(
                        label: 'Lưu số đo',
                        onTap: _consent ? _save : null,
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Để sau'),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label,
    double min,
    double max,
  ) => TextFormField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label),
    validator: (value) => _measurementError(value, min, max),
  );
}
