import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/entitlement_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:core_up_mobile/services/ad_policy.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _exercise(
  String id, {
  int? seconds,
  int? reps,
  int sets = 1,
}) => {
  'id': id,
  'exercise': {
    'name': seconds == null ? 'Crunch' : 'Plank',
    'slug': seconds == null ? 'crunch' : 'modified-knee-plank',
  },
  'targetSets': sets,
  'targetReps': reps,
  'targetDurationSeconds': seconds,
  'restSeconds': 2,
  'isCompleted': false,
};

class _WorkoutApi implements HttpClientAdapter {
  _WorkoutApi(List<Map<String, dynamic>> exercises)
    : session = {
        'id': 'workout',
        'status': 'InProgress',
        'exercises': exercises,
      };

  final Map<String, dynamic> session;
  final exerciseRequests = <Map<String, dynamic>>[];
  final finishRequests = <Map<String, dynamic>>[];
  Completer<int>? exerciseResponse;
  Completer<int>? finishResponse;

  static ResponseBody _json(Object data, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(data),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    const workoutPath = '/api/workout-sessions/workout';
    if (options.method == 'PUT' &&
        options.path.startsWith('$workoutPath/exercises/')) {
      final data = Map<String, dynamic>.from(options.data as Map);
      exerciseRequests.add(data);
      final response = exerciseResponse;
      exerciseResponse = null;
      final status = await response?.future ?? 200;
      if (status != 200) return _json({'detail': 'Lỗi lưu bài tập'}, status);

      final rows = (session['exercises'] as List).cast<Map<String, dynamic>>();
      final row = rows.singleWhere(
        (row) => row['id'] == options.uri.pathSegments.last,
      );
      row.addAll(data);
      session['completedExercises'] = rows
          .where((row) => row['isCompleted'] == true)
          .length;
      return _json(session);
    }
    if (options.method == 'GET' && options.path == workoutPath) {
      return _json(session);
    }
    if (options.method == 'POST' && options.path == '$workoutPath/complete') {
      final data = Map<String, dynamic>.from(options.data as Map);
      finishRequests.add(data);
      final response = finishResponse;
      finishResponse = null;
      final status = await response?.future ?? 200;
      if (status != 200) return _json({'detail': 'Lỗi lưu buổi tập'}, status);

      session.addAll({
        'status': 'Completed',
        'completedAt': '2026-11-27T10:00:00Z',
        'durationSeconds': 60,
        ...data,
      });
      return _json(session);
    }
    throw StateError('Unexpected request: ${options.method} ${options.path}');
  }

  @override
  void close({bool force = false}) {}
}

class _PremiumAccess implements PremiumEntitlement {
  const _PremiumAccess();

  @override
  bool get hasPremium => true;

  @override
  bool get isKnown => true;
}

class _Fixture {
  _Fixture(List<Map<String, dynamic>> exercises, {bool ads = false})
    : api = _WorkoutApi(exercises) {
    auth.dio.httpClientAdapter = api;
    workout = WorkoutProvider(
      auth,
      adPolicy: ads
          ? const AdPolicy()
          : const AdPolicy(entitlement: _PremiumAccess()),
    )..session = jsonDecode(jsonEncode(api.session)) as Map<String, dynamic>;
  }

  final _WorkoutApi api;
  final auth = AuthProvider(LocalStorageService())
    ..status = AuthStatus.authenticated
    ..token = 'test-session';
  late final WorkoutProvider workout;
  var setEvents = 0;

  Future<void> show(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1300);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: workout),
          ChangeNotifierProvider(create: (_) => EntitlementProvider(auth)),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: WorkoutSessionScreen(onSetCompleted: () => setEvents++),
        ),
      ),
    );
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  testWidgets('timed sets auto-complete and each rest starts the right set', (
    tester,
  ) async {
    final fixture = _Fixture([
      _exercise('hold', seconds: 2, sets: 2),
      _exercise('reps', reps: 4),
    ]);
    await fixture.show(tester);
    await _tap(tester, 'BẮT ĐẦU');

    await tester.pump(const Duration(milliseconds: 1999));
    expect(fixture.setEvents, 0);
    expect(find.byType(RestScreen), findsNothing);
    expect(find.text('HOÀN THÀNH HIỆP'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.setEvents, 1);
    expect(fixture.api.exerciseRequests, isEmpty);
    expect(find.byType(RestScreen), findsOneWidget);
    expect(find.text('HIỆP TIẾP THEO · HIỆP 2 / 2'), findsOneWidget);

    await _tap(tester, 'Tạm dừng');
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(RestScreen), findsOneWidget);
    expect(fixture.setEvents, 1);
    await _tap(tester, 'Tiếp tục');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('HIỆP 2 / 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(fixture.setEvents, 2);
    expect(fixture.api.exerciseRequests.single, {
      'completedSets': 2,
      'completedReps': 0,
      'completedDurationSeconds': 4,
      'isCompleted': true,
    });
    expect(find.text('BÀI TIẾP THEO'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Bài 2 / 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(fixture.setEvents, 2);
    expect(fixture.api.exerciseRequests, hasLength(1));

    await _tap(tester, 'HOÀN THÀNH HIỆP');
    await tester.pumpAndSettle();
    expect(fixture.setEvents, 3);
    expect(fixture.api.exerciseRequests.last['completedReps'], 4);
    expect(fixture.api.finishRequests.single['activeTrainingSeconds'], 7);
    expect(find.byType(WorkoutCompleteScreen), findsOneWidget);
  });

  testWidgets(
    'pause, background and reassemble preserve the last active second',
    (tester) async {
      final fixture = _Fixture([_exercise('hold', seconds: 2)]);
      await fixture.show(tester);
      await _tap(tester, 'BẮT ĐẦU');
      await tester.pump(const Duration(milliseconds: 1750));
      await _tap(tester, 'Tạm dừng');
      await tester.pump(const Duration(seconds: 8));
      expect(fixture.setEvents, 0);
      expect(find.text('Thời gian vận động • 00:01'), findsOneWidget);

      await _tap(tester, 'Tiếp tục');
      await tester.pump(const Duration(milliseconds: 750));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 8));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 8));
      expect(fixture.api.exerciseRequests, isEmpty);
      expect(find.text('Đang tạm dừng'), findsOneWidget);

      await _tap(tester, 'Tiếp tục');
      await tester.pump(const Duration(milliseconds: 750));
      final reassembled = tester.binding.reassembleApplication();
      await tester.pump();
      await reassembled;
      await tester.pump(const Duration(milliseconds: 999));
      expect(fixture.setEvents, 0);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(fixture.setEvents, 1);
      expect(fixture.api.exerciseRequests, hasLength(1));
      expect(fixture.api.finishRequests.single['activeTrainingSeconds'], 2);
      expect(find.byType(WorkoutCompleteScreen), findsOneWidget);
    },
  );

  testWidgets(
    'failed exercise and workout saves retry without replaying the set',
    (tester) async {
      final fixture = _Fixture([_exercise('hold', seconds: 1)]);
      final failingExercise = fixture.api.exerciseResponse = Completer<int>();
      await fixture.show(tester);
      await _tap(tester, 'BẮT ĐẦU');
      await tester.pump(const Duration(seconds: 1));

      expect(fixture.setEvents, 1);
      expect(fixture.api.exerciseRequests, hasLength(1));
      await tester.pump(const Duration(seconds: 5));
      expect(fixture.api.exerciseRequests, hasLength(1));
      expect(find.text('Đang lưu kết quả...'), findsOneWidget);
      failingExercise.complete(500);
      await tester.pumpAndSettle();
      expect(
        (fixture.workout.session!['exercises'] as List).single['isCompleted'],
        isFalse,
      );
      expect(find.text('THỬ LƯU BÀI TẬP LẠI'), findsOneWidget);
      expect(fixture.api.finishRequests, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      expect(fixture.api.exerciseRequests, hasLength(1));

      final pendingExercise = fixture.api.exerciseResponse = Completer<int>();
      final failingFinish = fixture.api.finishResponse = Completer<int>();
      final retry = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'THỬ LƯU BÀI TẬP LẠI'),
          )
          .onPressed!;
      retry();
      retry();
      await tester.pumpAndSettle();
      expect(find.text('Đang lưu kết quả...'), findsOneWidget);
      expect(fixture.api.exerciseRequests, hasLength(2));
      expect(
        fixture.api.exerciseRequests.last,
        fixture.api.exerciseRequests.first,
      );
      pendingExercise.complete(200);
      await tester.pumpAndSettle();
      expect(fixture.api.finishRequests, hasLength(1));
      failingFinish.complete(500);
      await tester.pumpAndSettle();
      expect(fixture.workout.session!['status'], 'InProgress');
      expect(find.byType(WorkoutCompleteScreen), findsNothing);

      await _tap(tester, 'THỬ LƯU BUỔI TẬP LẠI');
      await tester.pumpAndSettle();
      expect(fixture.api.finishRequests, [
        {'activeTrainingSeconds': 1},
        {'activeTrainingSeconds': 1},
      ]);
      expect(fixture.setEvents, 1);
      expect(find.byType(WorkoutCompleteScreen), findsOneWidget);
    },
  );

  testWidgets('confirmed summary waits for resume and navigates once', (
    tester,
  ) async {
    final fixture = _Fixture([_exercise('hold', seconds: 1)]);
    final pending = fixture.api.finishResponse = Completer<int>();
    await fixture.show(tester);
    await _tap(tester, 'BẮT ĐẦU');
    await tester.pump(const Duration(seconds: 1));
    expect(fixture.api.finishRequests, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    pending.complete(200);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutCompleteScreen), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutCompleteScreen), findsNothing);
    await _tap(tester, 'Tiếp tục');
    await tester.pumpAndSettle();
    expect(fixture.api.finishRequests, hasLength(1));
    expect(find.byType(WorkoutCompleteScreen), findsOneWidget);
  });

  testWidgets('timed exercise keeps ad before advancing the workout', (
    tester,
  ) async {
    final fixture = _Fixture([
      _exercise('hold', seconds: 1),
      _exercise('reps', reps: 4),
    ], ads: true);
    await fixture.show(tester);
    await _tap(tester, 'BẮT ĐẦU');
    await tester.pump(const Duration(seconds: 1));
    expect(fixture.api.exerciseRequests, hasLength(1));
    expect(find.byType(SimulatedAd), findsOneWidget);
    expect(find.byType(RestScreen), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await _tap(tester, 'ĐÓNG QUẢNG CÁO');
    expect(find.byType(RestScreen), findsOneWidget);
    expect(find.text('BÀI TIẾP THEO'), findsOneWidget);
  });

  testWidgets('disposing during exercise save prevents late navigation', (
    tester,
  ) async {
    final fixture = _Fixture([_exercise('hold', seconds: 1)]);
    final pending = fixture.api.exerciseResponse = Completer<int>();
    await fixture.show(tester);
    await _tap(tester, 'BẮT ĐẦU');
    await tester.pump(const Duration(seconds: 1));
    expect(fixture.api.exerciseRequests, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    pending.complete(200);
    await tester.pump(const Duration(seconds: 5));
    expect(fixture.api.finishRequests, isEmpty);
    expect(fixture.setEvents, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposing before expiry cancels the timer', (tester) async {
    final fixture = _Fixture([_exercise('hold', seconds: 1)]);
    await fixture.show(tester);
    await _tap(tester, 'BẮT ĐẦU');
    await tester.pump(const Duration(milliseconds: 999));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    expect(fixture.api.exerciseRequests, isEmpty);
    expect(fixture.setEvents, 0);
  });
}
