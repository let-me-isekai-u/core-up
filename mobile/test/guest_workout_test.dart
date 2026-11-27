import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/core/utils/minimum_loading_duration.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  test(
    'minimum loading starts the action immediately and only waits remainder',
    () async {
      var actionStarted = false;
      final stopwatch = Stopwatch()..start();

      final result = await withMinimumLoading(
        () async {
          actionStarted = true;
          return 42;
        },
        minimumMilliseconds: 40,
        maximumMilliseconds: 40,
      );

      expect(actionStarted, isTrue);
      expect(result, 42);
      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(35));
      expect(stopwatch.elapsedMilliseconds, lessThan(250));
    },
  );

  test('guest workout runs locally without an authenticated token', () async {
    final auth = AuthProvider(LocalStorageService())..status = AuthStatus.guest;
    final workout = WorkoutProvider(auth);

    await workout.loadExercises();
    workout.startGuestWorkout();

    expect(workout.exercises, isNotEmpty);
    expect(workout.session?['isGuest'], isTrue);
    expect(workout.session?['exercises'], hasLength(6));

    final first = Map<String, dynamic>.from(
      (workout.session!['exercises'] as List).first,
    );
    await workout.complete(first);
    await expectLater(workout.end(durationSeconds: 61), throwsStateError);
    expect(workout.session?['status'], isNull);
    expect(workout.session?['completedExercises'], 1);
    for (final exercise in (workout.session!['exercises'] as List).skip(1)) {
      await workout.complete(Map<String, dynamic>.from(exercise));
    }
    await workout.end(durationSeconds: 61);

    expect(workout.session?['completedExercises'], 6);
    expect(workout.session?['status'], 'Completed');
    expect(workout.session?['durationSeconds'], 61);
    expect(auth.token, isNull);
  });

  testWidgets('guest workout player shows set and repetition guidance', (
    tester,
  ) async {
    final auth = AuthProvider(LocalStorageService())..status = AuthStatus.guest;
    final workout = WorkoutProvider(auth)..startGuestWorkout();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: workout),
        ],
        child: const MaterialApp(home: WorkoutSessionScreen()),
      ),
    );
    await tester.pump();

    final first = (workout.session!['exercises'] as List).first;
    expect(find.text('HOÀN THÀNH HIỆP'), findsNothing);
    final start = find.text('BẮT ĐẦU');
    await tester.scrollUntilVisible(start, 250);
    await tester.tap(start);
    await tester.pump();
    final setLabel = find.text('HIỆP 1 / ${first['targetSets']}');
    await tester.scrollUntilVisible(setLabel, -200);
    expect(setLabel, findsOneWidget);
    expect(find.text('${first['targetReps']} LẦN'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('HOÀN THÀNH HIỆP'), 250);
    expect(find.text('HOÀN THÀNH HIỆP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
