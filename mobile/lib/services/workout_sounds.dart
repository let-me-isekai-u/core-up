import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum WorkoutCue { start, setCompleted }

/// Local workout cues played through a small native channel ("coreup/sound"):
/// AVAudioPlayer (iOS, .ambient → obeys the Ring/Silent switch and volume)
/// and MediaPlayer (Android, skipped unless the ringer is normal). No new
/// package and no network; the original PCM tones are bundled Flutter assets.
abstract final class WorkoutSounds {
  static const _channel = MethodChannel('coreup/sound');
  static const assets = {
    WorkoutCue.start: 'assets/workout_start_tone.wav',
    WorkoutCue.setCompleted: 'assets/workout_set_tone.wav',
  };

  /// Mirrors [WorkoutSoundSettings]; read synchronously by the cues.
  static bool enabled = true;

  /// Session ids that already played the start cue. Survives retries,
  /// rebuilds and hot reload, so the start tone plays once per session.
  static final Set<String> _startedSessions = {};

  static Future<void> _invoke(String asset) async {
    try {
      await _channel.invokeMethod<void>('play', {'asset': asset});
    } catch (_) {
      // Missing channel (tests/desktop) or audio failure must never block a workout.
    }
  }

  /// Fire-and-forget: never awaited by navigation or saving.
  static void play(WorkoutCue cue) {
    if (!enabled) return;
    unawaited(_invoke(assets[cue]!));
  }

  static void playWorkoutStart(String? sessionId) {
    if (sessionId == null || !_startedSessions.add(sessionId)) return;
    play(WorkoutCue.start);
  }

  @visibleForTesting
  static bool hasStarted(String id) => _startedSessions.contains(id);
}

/// Device-only preference (default on), stored with shared_preferences.
class WorkoutSoundSettings extends ChangeNotifier {
  static const _key = 'workout_sounds_enabled';
  bool _enabled = true;
  bool get enabled => _enabled;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_key) ?? true;
    } catch (_) {
      _enabled = true;
    }
    WorkoutSounds.enabled = _enabled;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    WorkoutSounds.enabled = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, value);
    } catch (_) {
      /* The in-memory choice still applies for this run. */
    }
  }
}

/// Passed to WorkoutSessionScreen.onSetCompleted (emitted once per set by the
/// session screen; save retries do not emit again).
void playSetCompletedCue() => WorkoutSounds.play(WorkoutCue.setCompleted);
