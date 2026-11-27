import 'dart:io' show pid;

import 'package:shared_preferences/shared_preferences.dart';

class LocalStorageService {
  static const _onboardingKey = 'has_seen_onboarding';
  static const _sessionModeKey = 'app_session_mode';
  static const _debugProcessKey = 'debug_process_id';

  Future<String?> themeMode() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString('app_theme_mode');
  }

  Future<void> saveThemeMode(String mode) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString('app_theme_mode', mode);
    if (!saved) throw StateError('Could not save theme preference.');
  }

  Future<bool> hasSeenOnboarding() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_onboardingKey) ?? false;
  }

  Future<void> markOnboardingSeen() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_onboardingKey, true);
  }

  Future<String?> sessionMode() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_sessionModeKey);
  }

  Future<void> saveSessionMode(String mode) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_sessionModeKey, mode);
  }

  Future<void> clearSessionMode() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_sessionModeKey);
  }

  Future<bool> isMeasurementReviewDeferred(String profileId) async {
    final preferences = await SharedPreferences.getInstance();
    final until = DateTime.tryParse(
      preferences.getString('measurement_review_after_$profileId') ?? '',
    );
    return until != null && DateTime.now().isBefore(until);
  }

  Future<void> deferMeasurementReview(String profileId) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'measurement_review_after_$profileId',
      DateTime.now().add(const Duration(days: 30)).toIso8601String(),
    );
  }

  Future<bool> isNewDebugProcess() async {
    final preferences = await SharedPreferences.getInstance();
    final previousProcess = preferences.getInt(_debugProcessKey);
    await preferences.setInt(_debugProcessKey, pid);
    return previousProcess != pid;
  }
}
