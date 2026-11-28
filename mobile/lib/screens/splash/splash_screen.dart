part of '../core_up_screens.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const _launchMessage = 'Đang khởi động Core-Up…';
  late final Future<void> _minimumDisplay;
  Timer? _slowTimer;
  bool? _seenOnboarding;
  String _message = _launchMessage;
  bool _slow = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _minimumDisplay = Future<void>.delayed(
        const Duration(milliseconds: 1500),
      );
      _start();
    });
  }

  Future<void> _start() async {
    if (_slowTimer != null) return;
    setState(() {
      _message = _launchMessage;
      _slow = false;
      _failed = false;
    });
    _slowTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _slow = true);
    });

    final theme = context.read<ThemeProvider?>();
    final localStorage = context.read<LocalStorageService>();
    final auth = context.read<AuthProvider>();
    try {
      await theme?.load();
      final seen = _seenOnboarding ??= kDebugMode
          ? !await localStorage.isNewDebugProcess()
          : await localStorage.hasSeenOnboarding();
      if (!mounted) return;
      final status = await auth.restoreSession();
      if (!mounted) return;

      Widget destination = const AuthScreen();
      if (status == AuthStatus.guest) {
        destination = const ShellScreen();
      } else if (status == AuthStatus.authenticated) {
        if (auth.needsEmailVerification) {
          destination = const EmailVerificationScreen();
        } else {
          setState(() => _message = _homeLoadingMessage);
          await _loadHomeData(context);
          if (!mounted) return;
          if (auth.isAuthenticated && auth.token != null) {
            destination = const ShellScreen(homeLoaded: true);
          }
        }
      }

      await _minimumDisplay;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.of(context).pushReplacement(
        fadeRoute(
          seen
              ? destination
              : OnboardingScreen(destinationBuilder: (_) => destination),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _slowTimer?.cancel();
      _slowTimer = null;
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.dark,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -.1),
                radius: .8,
                colors: [Color(0xff142e51), AppColors.background],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: CoreUpWordmark(
                                markSize: 49,
                                fontSize: 36,
                                appLogo: true,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Container(
                              width: 260,
                              height: 170,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0x553d93ff),
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.xl,
                                ),
                                gradient: const RadialGradient(
                                  radius: .8,
                                  colors: [
                                    Color(0xff203f68),
                                    Color(0xff102036),
                                  ],
                                ),
                              ),
                              child: CoreUpChibiLoading(
                                width: 250,
                                height: 155,
                                artworkScale: 1.8,
                                animate: !_failed,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _failed
                                    ? 'Chưa thể khởi động Core-Up.'
                                    : _message,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            if (_failed)
                              TextButton(
                                onPressed: _start,
                                child: const Text('Thử lại'),
                              )
                            else if (_slow) ...[
                              const SizedBox(height: 6),
                              const Text(
                                'Đang mất thêm chút thời gian.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
