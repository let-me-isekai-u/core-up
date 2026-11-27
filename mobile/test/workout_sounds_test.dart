import 'package:core_up_mobile/services/workout_sounds.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('coreup/sound');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final played = <String>[];

  setUp(() {
    played.clear();
    WorkoutSounds.enabled = true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      played.add((call.arguments as Map)['asset'] as String);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('start cue plays once per session id (retries do not replay)', () async {
    WorkoutSounds.playWorkoutStart('session-1');
    WorkoutSounds.playWorkoutStart('session-1');
    WorkoutSounds.playWorkoutStart(null);
    await Future<void>.delayed(Duration.zero);
    expect(played, ['assets/sounds/workout_start.mp3']);
    WorkoutSounds.playWorkoutStart('session-2');
    await Future<void>.delayed(Duration.zero);
    expect(played, hasLength(2));
  });

  test('set cue and disabled setting', () async {
    playSetCompletedCue();
    await Future<void>.delayed(Duration.zero);
    expect(played, ['assets/sounds/set_completed.mp3']);
    final settings = WorkoutSoundSettings();
    await settings.setEnabled(false);
    playSetCompletedCue();
    WorkoutSounds.playWorkoutStart('session-3');
    await Future<void>.delayed(Duration.zero);
    expect(played, hasLength(1));
    final reloaded = WorkoutSoundSettings();
    await reloaded.load();
    expect(reloaded.enabled, isFalse);
  });

  test('a missing native channel never throws', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(playSetCompletedCue, returnsNormally);
    await Future<void>.delayed(Duration.zero);
  });
}
