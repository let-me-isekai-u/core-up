library core_up_screens;

import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart' show DioException, Options, ResponseType;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/storage/local_storage_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/app_tokens.dart';
import '../models/premium/premium_models.dart';
import '../providers/premium_provider.dart';
import '../providers/readiness_provider.dart';
import '../models/profile/readiness_models.dart';
import '../models/workout/workout_report.dart';
import '../models/workout/progress_analytics.dart';
import '../core/utils/device_time_zone.dart';
import '../widgets/art/coreup_art.dart';
import '../core/utils/minimum_loading_duration.dart';
import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/workout_provider.dart';
import '../providers/entitlement_provider.dart';
import '../services/ad_policy.dart';
import '../services/workout_sounds.dart';
import '../widgets/workout/exercise_visual.dart';
import 'onboarding/onboarding_screen.dart';

part 'splash/splash_screen.dart';
part 'auth/auth_screen.dart';
part 'auth/security_screens.dart';
part 'profile/profile_setup_screen.dart';
part 'profile/measurements_screen.dart';
part 'home/app_shell.dart';
part 'premium/premium_paywall_screen.dart';
part 'home/home_screen.dart';
part 'exercises/exercise_list_screen.dart';
part 'exercises/exercise_detail_screen.dart';
part 'workout/workout_session_screen.dart';
part 'workout/rest_screen.dart';
part 'workout/simulated_ad.dart';
part 'workout/workout_completed_screen.dart';
part 'progress/progress_screen.dart';
part 'profile/profile_screen.dart';
part 'profile/google_link_dialog.dart';
part 'profile/theme_settings_screen.dart';
part 'premium/premium_hub_screen.dart';
part 'premium/check_in_screen.dart';
part 'premium/proposal_screen.dart';
part 'premium/calendar_screen.dart';
part 'premium/nutrition_screen.dart';
part 'premium/premium_ui.dart';
part 'survey/survey_screen.dart';
part 'survey/readiness_widgets.dart';
part 'workout/workout_preview_screen.dart';
part 'home/start_workout_hero.dart';
part 'home/core_nav_bar.dart';
part '../widgets/common/core_widgets.dart';
part '../widgets/common/coreup_auth_feedback.dart';
part '../widgets/common/coreup_chibi_loading.dart';

class CoreUp extends StatefulWidget {
  const CoreUp({super.key, this.themeProvider});
  final ThemeProvider? themeProvider;

  @override
  State<CoreUp> createState() => _CoreUpState();
}

class _CoreUpState extends State<CoreUp> {
  final _navigator = GlobalKey<NavigatorState>();
  final localStorage = LocalStorageService();

  void _returnToLogin() {
    _navigator.currentState?.pushAndRemoveUntil(
      fadeRoute(const AuthScreen(initialShowForm: true)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider.value(value: localStorage),
        ChangeNotifierProvider(
          create: (_) => widget.themeProvider ?? ThemeProvider(localStorage),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              AuthProvider(localStorage, onSessionExpired: _returnToLogin),
        ),
        ChangeNotifierProxyProvider<AuthProvider, ProfileProvider>(
          create: (context) => ProfileProvider(context.read<AuthProvider>()),
          update: (_, auth, previous) {
            final provider = previous ?? ProfileProvider(auth);
            provider.syncAccount();
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, EntitlementProvider>(
          create: (context) =>
              EntitlementProvider(context.read<AuthProvider>()),
          update: (_, auth, previous) {
            final provider = previous ?? EntitlementProvider(auth);
            provider.syncAccount();
            return provider;
          },
          lazy: false,
        ),
        ChangeNotifierProvider(
          create: (_) => WorkoutSoundSettings()..load(),
          lazy: false,
        ),
        ChangeNotifierProxyProvider<AuthProvider, ReadinessProvider>(
          create: (context) => ReadinessProvider(context.read<AuthProvider>()),
          update: (_, auth, previous) {
            final provider = previous ?? ReadinessProvider(auth);
            provider.syncAccount();
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, PremiumProvider>(
          create: (context) => PremiumProvider(context.read<AuthProvider>()),
          update: (_, auth, previous) {
            final provider = previous ?? PremiumProvider(auth);
            provider.syncAccount();
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, WorkoutProvider>(
          create: (context) => WorkoutProvider(
            context.read<AuthProvider>(),
            adPolicy: AdPolicy(
              entitlement: context.read<EntitlementProvider>(),
            ),
          ),
          update: (context, auth, previous) {
            final provider =
                previous ??
                WorkoutProvider(
                  auth,
                  adPolicy: AdPolicy(
                    entitlement: context.read<EntitlementProvider>(),
                  ),
                );
            provider.syncAccount();
            return provider;
          },
        ),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, appearance, _) => MaterialApp(
          navigatorKey: _navigator,
          debugShowCheckedModeBanner: false,
          title: 'CoreUp',
          navigatorObservers: [exerciseVisualRouteObserver],
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: appearance.mode,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (Theme.of(context).brightness == Brightness.dark) ...[
                  Image.asset(
                    'assets/splash_background.png',
                    fit: BoxFit.cover,
                  ),
                  const ColoredBox(color: Color(0xe6070b12)),
                ] else
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xfff8faff), Color(0xffedf3fc)],
                      ),
                    ),
                  ),
                if (child != null) child,
              ],
            ),
          ),
          home: const SplashScreen(),
        ),
      ),
    );
  }
}
