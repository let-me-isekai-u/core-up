part of '../../screens/core_up_screens.dart';

class CoreUpChibiLoading extends StatefulWidget {
  const CoreUpChibiLoading({
    super.key,
    this.message,
    this.width = 120,
    this.height,
    this.artworkScale = 1,
    this.animate = true,
  });

  final String? message;
  final double width, artworkScale;
  final double? height;
  final bool animate;

  @override
  State<CoreUpChibiLoading> createState() => _CoreUpChibiLoadingState();
}

class _CoreUpChibiLoadingState extends State<CoreUpChibiLoading> {
  static const _frames = [
    'assets/crunch_chibi_01.png',
    'assets/crunch_chibi_02.png',
    'assets/crunch_chibi_03.png',
    'assets/crunch_chibi_02.png',
  ];
  static const _durations = [260, 160, 310, 160];

  Timer? _timer;
  int _index = 0;
  bool _ready = false;
  bool _motionAllowed = true;
  bool _precacheStarted = false;
  bool get _animated => widget.animate && _motionAllowed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionAllowed =
        !MediaQuery.disableAnimationsOf(context) && TickerMode.of(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant CoreUpChibiLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _syncAnimation();
  }

  void _syncAnimation() {
    if (!_animated) {
      _timer?.cancel();
      _timer = null;
      _index = 0;
    } else if (_ready) {
      _timer ??= _nextFrame();
    } else if (!_precacheStarted) {
      _precacheStarted = true;
      _prepareFrames();
    }
  }

  Future<void> _prepareFrames() async {
    await Future.wait(
      _frames.toSet().map(
        (frame) =>
            precacheImage(AssetImage(frame), context, onError: (_, _) {}),
      ),
    );
    if (!mounted) return;
    _ready = true;
    _syncAnimation();
  }

  Timer _nextFrame() => Timer(Duration(milliseconds: _durations[_index]), () {
    setState(() => _index = (_index + 1) % _frames.length);
    _timer = _nextFrame();
  });

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frames[_index];
    final pose = Image.asset(
      frame,
      key: ValueKey(frame),
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) =>
          const Center(child: CoreUpMark(size: 46)),
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: widget.width,
            height: widget.height ?? widget.width,
            child: Transform.scale(
              scale: widget.artworkScale,
              child: _animated
                  ? AnimatedSwitcher(
                      duration: const Duration(milliseconds: 90),
                      child: pose,
                    )
                  : pose,
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                widget.message!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
