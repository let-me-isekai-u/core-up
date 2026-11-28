import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/models/workout/progress_analytics.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _ProgressFixture extends WorkoutProvider {
  _ProgressFixture(super.auth, {this.rows = const []});

  final List<Map<String, dynamic>> rows;
  var requests = 0;
  var historyRequests = 0;
  var failHistory = false;

  @override
  Future<bool> loadProgress() async {
    requests++;
    if (requests == 1) return false;
    progress = {'totalWorkouts': 3, 'currentStreakDays': 1};
    return true;
  }

  @override
  Future<List<Map<String, dynamic>>> loadHistorySince(
    DateTime since, {
    int maxPages = 8,
  }) async {
    historyRequests++;
    if (failHistory) throw StateError('history down');
    return rows;
  }
}

Widget _host(AuthProvider auth, WorkoutProvider workout, {double scale = 1}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider<WorkoutProvider>.value(value: workout),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(414, 896), // iPhone XR
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: const Scaffold(body: ProgressScreen()),
        ),
      ),
    );

Map<String, dynamic> _session(DateTime at, int seconds) => {
  'workoutName': 'Core cơ bản',
  'startedAt': at.toUtc().toIso8601String(),
  'completedAt': at.toUtc().toIso8601String(),
  'durationSeconds': seconds,
};

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  late AuthProvider auth;
  setUp(() {
    auth = AuthProvider(LocalStorageService())
      ..status = AuthStatus.authenticated;
  });

  testWidgets('progress error offers retry and suppresses empty totals', (
    tester,
  ) async {
    final workout = _ProgressFixture(auth);
    await tester.pumpWidget(_host(auth, workout));
    await _settle(tester);
    expect(find.text('Không tải được tiến độ.'), findsOneWidget);
    expect(find.text('BUỔI HOÀN THÀNH'), findsNothing);

    await tester.tap(find.text('Thử lại'));
    await _settle(tester);
    expect(workout.requests, 2);
    expect(find.text('BUỔI HOÀN THÀNH'), findsOneWidget);
    expect(find.text('TUẦN'), findsOneWidget);
    expect(find.text('THÁNG'), findsOneWidget);
    expect(find.text('QUÝ'), findsOneWidget);
  });

  testWidgets('dashboard aggregates only returned sessions and switches period', (
    tester,
  ) async {
    final now = DateTime.now();
    final workout = _ProgressFixture(
      auth,
      rows: [_session(now, 600), _session(now, 900)],
    )..requests = 1; // first loadProgress succeeds
    await tester.pumpWidget(_host(auth, workout));
    await _settle(tester);

    expect(find.text('BUỔI HOÀN THÀNH'), findsOneWidget);
    expect(find.text('25 phút'), findsOneWidget); // 600 s + 900 s
    expect(find.text('Ngày có tập trong kỳ'.toUpperCase()), findsOneWidget);

    await tester.tap(find.text('THÁNG'));
    await _settle(tester);
    final month = ProgressRange.containing(ProgressPeriod.month, now);
    expect(find.text(month.label), findsOneWidget);

    await tester.tap(find.text('QUÝ'));
    await _settle(tester);
    // The current period has no "next" period.
    final next = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.chevron_right_rounded),
    );
    expect(next.onPressed, isNull);

    await tester.scrollUntilVisible(
      find.text('THEO THÁNG'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Chạm vào cột để xem chi tiết.'), findsOneWidget);
  });

  testWidgets('empty history shows explanatory states, not fake values', (
    tester,
  ) async {
    final workout = _ProgressFixture(auth)..requests = 1;
    await tester.pumpWidget(_host(auth, workout));
    await _settle(tester);
    await tester.scrollUntilVisible(
      find.text('Chưa có buổi tập trong kỳ này'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Nhìn lại tuần trước'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Chưa đủ dữ liệu'),
      findsOneWidget,
    );
  });

  testWidgets('history API error shows retry', (tester) async {
    final workout = _ProgressFixture(auth)
      ..requests = 1
      ..failHistory = true;
    await tester.pumpWidget(_host(auth, workout));
    await _settle(tester);
    expect(find.text('Chưa tải được lịch sử tập'), findsOneWidget);
    workout.failHistory = false;
    await tester.tap(find.text('Thử lại'));
    await _settle(tester);
    expect(find.text('BUỔI HOÀN THÀNH'), findsOneWidget);
  });

  testWidgets('large text on iPhone XR renders without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(828, 1792);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final workout = _ProgressFixture(auth, rows: [_session(now, 1200)])
      ..requests = 1;
    await tester.pumpWidget(_host(auth, workout, scale: 2));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('BUỔI HOÀN THÀNH'), findsOneWidget);
  });
}
