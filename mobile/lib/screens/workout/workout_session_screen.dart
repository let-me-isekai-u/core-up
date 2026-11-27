part of '../core_up_screens.dart';

enum _WorkoutPhase {
  preview,
  active,
  savingExercise,
  exerciseSaveError,
  afterExercise,
  ad,
  rest,
  finishing,
  finishError,
  workoutSaved,
}

class WorkoutSessionScreen extends StatefulWidget {
  const WorkoutSessionScreen({super.key, this.onSetCompleted});

  /// Called once when a hold expires or a reps set is confirmed, before server
  /// acknowledgment. Save retries do not emit this event again.
  final VoidCallback? onSetCompleted;

  @override
  State<WorkoutSessionScreen> createState() => _WorkoutSessionScreenState();
}

class _WorkoutSessionScreenState extends State<WorkoutSessionScreen>
    with WidgetsBindingObserver {
  int _index = 0,
      _currentSet = 1,
      _remaining = 0,
      _restRemaining = 0,
      _elapsed = 0;
  bool _paused = false, _foreground = true, _exiting = false, _left = false;
  bool _betweenSets = false;
  bool _resumedWorkout = false;
  String? _error;
  Timer? _timer;
  _WorkoutPhase _phase = _WorkoutPhase.preview;

  bool get _blocked => _paused || !_foreground || _exiting || _left;
  bool get _saving =>
      _phase == _WorkoutPhase.savingExercise ||
      _phase == _WorkoutPhase.finishing;
  WorkoutProvider get _workout => context.read<WorkoutProvider>();
  List get _exercises => _workout.session?['exercises'] as List? ?? [];
  Map<String, dynamic> get _current =>
      Map<String, dynamic>.from(_exercises[_index]);

  int _nextIncomplete(int start) =>
      _exercises.indexWhere((row) => row['isCompleted'] != true, start);

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _paused = !_foreground;
    final exercises = _exercises;
    _resumedWorkout = exercises.any((row) => row['isCompleted'] == true);
    if (_resumedWorkout) {
      final next = _nextIncomplete(0);
      _index = next < 0 ? exercises.length - 1 : next;
      if (next < 0) {
        _phase = _WorkoutPhase.afterExercise;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _finishWorkout();
        });
      }
    }
    WidgetsBinding.instance.addObserver(this);
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (_blocked ||
        (_phase != _WorkoutPhase.active && _phase != _WorkoutPhase.rest)) {
      return;
    }
    // Count one foreground second per callback. A delayed callback cannot
    // catch up multiple seconds or carry an old deadline into the next phase.
    _timer = Timer(const Duration(seconds: 1), _tick);
  }

  void _tick() {
    _timer = null;
    if (!mounted || _blocked || _exercises.isEmpty) return;
    if (_phase == _WorkoutPhase.active) {
      final timed = _current['targetDurationSeconds'] != null;
      final holdCompleted = timed && _remaining == 1;
      setState(() {
        if (!timed || _remaining > 0) _elapsed++;
        if (timed && _remaining > 0) _remaining--;
      });
      if (holdCompleted) {
        _finishSet();
        return;
      }
    } else if (_phase == _WorkoutPhase.rest) {
      if (_restRemaining > 0) setState(() => _restRemaining--);
      if (_restRemaining == 0) {
        _startAfterRest();
        return;
      }
    }
    _restartTimer();
  }

  void _continueWorkout() {
    _restartTimer();
    if (_phase == _WorkoutPhase.afterExercise) _advanceCompletedExercise();
    if (_phase == _WorkoutPhase.workoutSaved) _showCompletedWorkout();
  }

  void _togglePause() {
    if (_exiting || _left) return;
    setState(() => _paused = !_paused);
    _continueWorkout();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      // Never resume a hold or rest countdown automatically after backgrounding.
      if (!_foreground && _phase != _WorkoutPhase.ad) _paused = true;
    });
    _continueWorkout();
  }

  @override
  void reassemble() {
    super.reassemble();
    _restartTimer();
  }

  @override
  void dispose() {
    _left = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _startSet() {
    if (_blocked ||
        (_phase != _WorkoutPhase.preview && _phase != _WorkoutPhase.rest)) {
      return;
    }
    setState(() {
      _remaining = (_current['targetDurationSeconds'] as num? ?? 0).toInt();
      _error = null;
      _phase = _WorkoutPhase.active;
    });
    _restartTimer();
  }

  void _startAfterRest() {
    if (_blocked || _phase != _WorkoutPhase.rest) return;
    if (_betweenSets) {
      _currentSet++;
    } else {
      final next = _nextIncomplete(_index + 1);
      if (next < 0) {
        _finishWorkout();
        return;
      }
      _index = next;
      _currentSet = 1;
    }
    _startSet();
  }

  void _rest({required bool betweenSets}) {
    setState(() {
      _betweenSets = betweenSets;
      _restRemaining = (_current['restSeconds'] as num? ?? 0).toInt();
      _phase = _WorkoutPhase.rest;
    });
    _restartTimer();
  }

  void _finishSet() {
    if (!mounted || _blocked || _phase != _WorkoutPhase.active) return;
    final current = _current;
    if (current['targetDurationSeconds'] != null && _remaining > 0) return;
    if (_currentSet < (current['targetSets'] as num).toInt()) {
      _rest(betweenSets: true);
    } else {
      unawaited(_saveExercise());
    }
    widget.onSetCompleted?.call();
  }

  Future<void> _saveExercise() async {
    if (!mounted ||
        _blocked ||
        (_phase != _WorkoutPhase.active &&
            _phase != _WorkoutPhase.exerciseSaveError)) {
      return;
    }
    final current = _current;
    setState(() {
      _phase = _WorkoutPhase.savingExercise;
      _error = null;
    });
    _restartTimer();
    try {
      await _workout.complete(current);
      if (!mounted || _left) return;
      if (_workout.session?['isGuest'] != true) {
        await context.read<EntitlementProvider>().refresh();
      }
      if (!mounted || _left) return;
      setState(() => _phase = _WorkoutPhase.afterExercise);
      _advanceCompletedExercise();
    } catch (_) {
      if (!mounted || _left) return;
      setState(() {
        _phase = _WorkoutPhase.exerciseSaveError;
        _error = _workout.error ?? 'Chưa lưu được bài tập. Vui lòng thử lại.';
      });
    }
  }

  void _advanceCompletedExercise() {
    if (_blocked || _phase != _WorkoutPhase.afterExercise) return;
    if (_workout.shouldShowAds) {
      setState(() => _phase = _WorkoutPhase.ad);
    } else {
      _afterAd();
    }
  }

  void _afterAd() {
    if (_blocked ||
        (_phase != _WorkoutPhase.ad && _phase != _WorkoutPhase.afterExercise))
      return;
    if (_nextIncomplete(_index + 1) < 0) {
      _finishWorkout();
    } else {
      _rest(betweenSets: false);
    }
  }

  Future<void> _finishWorkout() async {
    if (_blocked ||
        (_phase != _WorkoutPhase.afterExercise &&
            _phase != _WorkoutPhase.ad &&
            _phase != _WorkoutPhase.rest &&
            _phase != _WorkoutPhase.finishError)) {
      return;
    }
    setState(() {
      _phase = _WorkoutPhase.finishing;
      _error = null;
    });
    _restartTimer();
    try {
      // A resumed snapshot includes completed exercises, but not the earlier
      // client timer. Leave the optional active duration unknown in that case.
      await _workout.end(durationSeconds: _resumedWorkout ? null : _elapsed);
      if (!mounted || _left) return;
      setState(() => _phase = _WorkoutPhase.workoutSaved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _WorkoutPhase.finishError;
        _error = _workout.error ?? 'Chưa lưu được buổi tập. Vui lòng thử lại.';
      });
    }
    _showCompletedWorkout();
  }

  void _showCompletedWorkout() {
    if (_blocked || _phase != _WorkoutPhase.workoutSaved) return;
    _left = true;
    Navigator.of(
      context,
    ).pushReplacement(fadeRoute(const WorkoutCompleteScreen()));
  }

  Future<void> _confirmExit() async {
    if (_exiting ||
        _left ||
        _saving ||
        _phase == _WorkoutPhase.ad ||
        _phase == _WorkoutPhase.workoutSaved) {
      return;
    }
    setState(() => _exiting = true);
    _restartTimer();
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Thoát buổi tập?'),
        content: const Text('Buổi tập sẽ không được ghi nhận hoàn thành.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Ở LẠI'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('THOÁT'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (leave == true) {
      try {
        await _workout.cancel();
        if (!mounted) return;
        _left = true;
        _timer?.cancel();
        Navigator.of(context).pop();
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _exiting = false;
          _paused = true;
          _error =
              _workout.error ?? 'Chưa hủy được buổi tập. Vui lòng thử lại.';
        });
      }
    } else {
      setState(() {
        _exiting = false;
        _paused = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final workout = context.watch<WorkoutProvider>();
    final exercises = workout.session?['exercises'] as List? ?? [];
    Widget body;
    if (_phase == _WorkoutPhase.ad) {
      body = SimulatedAd(paused: _blocked, onClosed: _afterAd);
    } else if (_saving) {
      body = const Scaffold(
        body: CoreUpChibiLoading(message: 'Đang lưu kết quả...'),
      );
    } else if (exercises.isEmpty) {
      body = const Scaffold(
        body: Center(child: Text('Không có buổi tập đang hoạt động.')),
      );
    } else {
      final current = Map<String, dynamic>.from(exercises[_index]);
      final exercise = Map<String, dynamic>.from(current['exercise']);
      final duration = current['targetDurationSeconds'] != null;
      final preview = _phase == _WorkoutPhase.preview;
      final (String? actionLabel, VoidCallback? action) = switch (_phase) {
        _WorkoutPhase.preview => ('BẮT ĐẦU', _startSet),
        _WorkoutPhase.exerciseSaveError => (
          'THỬ LƯU BÀI TẬP LẠI',
          _saveExercise,
        ),
        _WorkoutPhase.finishError => ('THỬ LƯU BUỔI TẬP LẠI', _finishWorkout),
        _WorkoutPhase.active when !duration => ('HOÀN THÀNH HIỆP', _finishSet),
        _ => (null, null),
      };
      body = Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Thoát buổi tập',
                    onPressed: _exiting || _phase == _WorkoutPhase.workoutSaved
                        ? null
                        : _confirmExit,
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    child: Text('Bài ${_index + 1} / ${exercises.length}'),
                  ),
                  TextButton.icon(
                    onPressed: _exiting ? null : _togglePause,
                    icon: Icon(
                      _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    ),
                    label: Text(_paused ? 'Tiếp tục' : 'Tạm dừng'),
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: _index / exercises.length,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Thời gian vận động • ${formatDuration(_elapsed)}',
                textAlign: TextAlign.center,
              ),
              if (_paused)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Đang tạm dừng', textAlign: TextAlign.center),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (_phase == _WorkoutPhase.rest)
                RestScreen(
                  remaining: _restRemaining,
                  total: (current['restSeconds'] as num? ?? 0).toInt(),
                  betweenSets: _betweenSets,
                  nextSet: _betweenSets ? _currentSet + 1 : 1,
                  next: Map<String, dynamic>.from(
                    exercises[_betweenSets
                        ? _index
                        : _nextIncomplete(_index + 1)],
                  ),
                  paused: _blocked,
                  onStart: _startAfterRest,
                  onAddTime: () => setState(() => _restRemaining += 5),
                )
              else ...[
                ExerciseVisual(
                  slug: exercise['slug'].toString(),
                  playing:
                      !_blocked && (preview || _phase == _WorkoutPhase.active),
                ),
                const SizedBox(height: 20),
                Text(
                  exercise['name'].toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  localizeValue(
                    exercise['difficulty']?.toString() ?? 'Beginner',
                  ),
                  textAlign: TextAlign.center,
                ),
                Text(
                  '${current['targetSets']} hiệp × ${current['targetReps'] ?? current['targetDurationSeconds']} ${duration ? 'giây' : 'lần'}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (_phase == _WorkoutPhase.active ||
                    _phase == _WorkoutPhase.exerciseSaveError) ...[
                  Text(
                    'HIỆP $_currentSet / ${current['targetSets']}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (duration)
                    Center(
                      child: ProgressRing(
                        size: 188,
                        value:
                            (current['targetDurationSeconds'] as num? ?? 0) == 0
                            ? 0
                            : _remaining /
                                  (current['targetDurationSeconds'] as num),
                        color: _remaining == 0
                            ? CoreStatusColors.of(context).completed
                            : null,
                        child: Text(
                          formatDuration(_remaining),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    )
                  else
                    Text(
                      '${current['targetReps']} LẦN',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  if (_phase == _WorkoutPhase.active) ...[
                    const SizedBox(height: 8),
                    Text(
                      duration
                          ? 'Hạ tư thế khi cần. Hiệp tự kết thúc khi đồng hồ về 0.'
                          : 'Tự đếm số lần và xác nhận khi hoàn thành hiệp.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
                // Read the guide before the set; during the set only the timer/cue remains.
                if (preview) ...[
                  const SizedBox(height: 20),
                  const SectionLabel('CÁCH THỰC HIỆN'),
                  ExerciseInstructions(exercise: exercise),
                ],
                if (actionLabel != null) ...[
                  const SizedBox(height: 24),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: .3,
                      ),
                    ),
                    onPressed: _blocked ? null : action,
                    child: Text(actionLabel),
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: body,
    );
  }
}
