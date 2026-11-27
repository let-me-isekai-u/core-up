part of '../core_up_screens.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, this.initialDataLoaded = false});

  final bool initialDataLoaded;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  var _tab = 0;
  var _loading = true;
  var _loadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialDataLoaded &&
        context.read<WorkoutProvider>().progress != null) {
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.read<AuthProvider>().isAuthenticated)
        _loadProgress();
    });
  }

  Future<void> _loadProgress() async {
    setState(() => _loading = true);
    final loaded = await withMinimumLoading(
      context.read<WorkoutProvider>().loadProgress,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadFailed = !loaded;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (context.watch<AuthProvider>().isGuest) {
      return SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const ScreenHeader('Tiến độ'),
            SurfaceCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    const CoreUpIllustration(
                      CoreIllustration.progress,
                      size: 150,
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Theo dõi sự thay đổi của bạn',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BenefitLine('Lưu lịch sử tập luyện'),
                        BenefitLine('Theo dõi cân nặng'),
                        BenefitLine('Xem tiến trình theo tuần'),
                        BenefitLine('Nhận giáo trình chuẩn theo mức'),
                      ],
                    ),
                    const SizedBox(height: 20),
                    PrimaryButton(
                      label: 'ĐĂNG NHẬP',
                      onTap: () => openLogin(context),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Bạn vẫn có thể tiếp tục tập nhanh mà không cần tài khoản.',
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
            TextButton(onPressed: _loadProgress, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    final data = context.watch<WorkoutProvider>();
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const ScreenHeader(
            'Tiến độ',
            subtitle: 'Lịch sử buổi tập và cân nặng của bạn',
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
          if (_tab == 0) ...[
            Row(
              children: [
                StatCard(
                  'TỔNG BUỔI TẬP',
                  (data.progress?['totalWorkouts'] ?? 0).toString(),
                ),
                const SizedBox(width: 10),
                StatCard(
                  'TUẦN NÀY',
                  (data.progress?['workoutsThisWeek'] ?? 0).toString(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                StatCard(
                  'TỔNG PHÚT BUỔI TẬP',
                  (data.progress?['totalElapsedSessionMinutes'] ??
                          data.progress?['totalTrainingMinutes'] ??
                          0)
                      .toString(),
                ),
                const SizedBox(width: 10),
                StatCard(
                  'CHUỖI NGÀY',
                  (data.progress?['currentStreakDays'] ?? 0).toString(),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SectionLabel('HOẠT ĐỘNG GẦN ĐÂY'),
            if (data.history.isEmpty)
              const EmptyState(
                art: CoreIllustration.empty,
                icon: Icons.event_available_rounded,
                title: 'Chưa có đủ dữ liệu',
                message:
                    'Hoàn thành thêm vài buổi tập để xem xu hướng của bạn.',
              )
            else
              ...data.history.map(
                (s) => SurfaceCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s['workoutName'] ?? 'Buổi tập'),
                    subtitle: Text(
                      formatVietnameseDate(
                        DateTime.parse(s['startedAt']).toLocal(),
                      ),
                    ),
                    trailing: Text(formatDuration(s['durationSeconds'] ?? 0)),
                  ),
                ),
              ),
          ] else ...[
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
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'LỊCH SỬ CÂN NẶNG',
                  style: TextStyle(fontWeight: FontWeight.bold),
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
                padding: EdgeInsets.all(20),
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
                  title: Text(w['weightKg'].toString() + ' kg'),
                  trailing: Text(
                    formatVietnameseDate(DateTime.parse(w['recordedAt'])),
                  ),
                ),
              ),
          ],
        ],
      ),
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
