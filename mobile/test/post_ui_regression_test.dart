import 'dart:async';
import 'dart:convert';
import 'dart:io' show pid;

import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/entitlement_provider.dart';
import 'package:core_up_mobile/providers/profile_provider.dart';
import 'package:core_up_mobile/providers/theme_provider.dart';
import 'package:core_up_mobile/providers/premium_provider.dart';
import 'package:core_up_mobile/providers/readiness_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:core_up_mobile/screens/onboarding/onboarding_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Map<String, Object> _calendar(String from) => {
  'timeZoneId': 'Asia/Ho_Chi_Minh',
  'today': '2026-11-27',
  'from': from,
  'through': '2026-11-29',
};

Map<String, Object?> _coach(String status, {bool allowExtra = false}) => {
  'status': status,
  'today': '2026-11-27',
  'timeZoneId': 'Asia/Ho_Chi_Minh',
  'startsOn': status == 'StartsLater' ? '2026-11-28' : '2026-11-23',
  'planName': 'Premium Core Plan',
  'extraWorkoutAllowed': allowExtra,
  if ([
    'Workout',
    'Rest',
    'Recovery',
    'Completed',
    'Rescheduled',
  ].contains(status))
    'day': {
      'status': status,
      'localDate': '2026-11-27',
      'scheduleDayId': 'day',
      'workoutPlanId': 'scheduled-plan',
      if (status == 'Rescheduled') 'rescheduledTo': '2026-11-30',
    },
};

AuthProvider _signedIn() => AuthProvider(LocalStorageService())
  ..token = 'first-session'
  ..status = AuthStatus.authenticated;

Widget _startupApp(
  AuthProvider auth,
  EntitlementProvider entitlement,
  Widget home,
) => MultiProvider(
  providers: [
    Provider.value(value: auth.localStorage),
    ChangeNotifierProvider.value(value: auth),
    ChangeNotifierProvider.value(value: entitlement),
    ChangeNotifierProvider(create: (_) => ThemeProvider(auth.localStorage)),
    ChangeNotifierProvider(create: (_) => ProfileProvider(auth)),
    ChangeNotifierProvider(
      create: (_) => ReadinessProvider(auth)..syncAccount(),
    ),
    ChangeNotifierProvider(create: (_) => PremiumProvider(auth)..syncAccount()),
    ChangeNotifierProvider(create: (_) => WorkoutProvider(auth)),
  ],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ),
    home: home,
  ),
);

ResponseBody _startupResponse(RequestOptions request, {bool premium = false}) =>
    switch (request.path) {
      '/api/account/entitlement' => _json({
        'hasPremium': premium,
        'status': premium ? 'Active' : 'None',
      }),
      '/api/profile' => _json({'id': 'profile-id', 'fullName': 'Core Up'}),
      '/api/profile/readiness' => _json({'tier': premium ? 'Premium' : 'Free'}),
      '/api/workout-plans/active' => _json({}, 404),
      '/api/progress/summary' => _json({'workoutsThisWeek': 2}),
      '/api/weight-records' ||
      '/api/workout-sessions/history' ||
      '/api/premium/check-ins' => _json([]),
      '/api/premium/calendar' => _json(_calendar('2026-11-23')),
      '/api/premium/calendar/coach-today' => _json(_coach('Unplanned')),
      '/api/premium/payments/offer' => _json({'available': false}),
      '/api/premium/check-ins/reminder' => _json({'enabled': false}),
      final path => throw StateError('Unexpected endpoint: $path'),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const zoneChannel = MethodChannel('coreup/timezone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(zoneChannel, (_) async => 'Asia/Saigon');
  });

  tearDown(() => messenger.setMockMethodCallHandler(zoneChannel, null));

  test(
    'calendar keeps latest period when a previous response arrives last',
    () async {
      final auth = _signedIn();
      final premium = PremiumProvider(auth)..syncAccount();
      final dayRequested = Completer<void>();
      final dayResponse = Completer<ResponseBody>();
      auth.dio.httpClientAdapter = _Adapter((request) {
        expect(request.queryParameters['timeZoneId'], 'Asia/Ho_Chi_Minh');
        if (request.queryParameters['period'] == 'Day') {
          dayRequested.complete();
          return dayResponse.future;
        }
        return _json(_calendar('2026-11-23'));
      });

      final day = premium.loadCalendar(
        period: CalendarPeriod.day,
        date: DateTime(2026, 11, 27),
      );
      await dayRequested.future;
      expect(await premium.loadCalendar(period: CalendarPeriod.week), isTrue);
      dayResponse.complete(_json(_calendar('2026-11-27')));
      expect(await day, isFalse);
      expect(premium.period, CalendarPeriod.week);
      expect(premium.calendar!.from, DateTime(2026, 11, 23));
      expect(premium.loadingCalendar, isFalse);
    },
  );

  test(
    'a request waiting for timezone cannot submit data under a new login',
    () async {
      final auth = _signedIn();
      final premium = PremiumProvider(auth)..syncAccount();
      final zoneRequested = Completer<void>();
      final zone = Completer<String>();
      messenger.setMockMethodCallHandler(zoneChannel, (_) {
        zoneRequested.complete();
        return zone.future;
      });
      final adapter = _Adapter((_) => _json({}));
      auth.dio.httpClientAdapter = adapter;

      final pending = premium.submitCheckIn({'waistCm': 81});
      await zoneRequested.future;
      auth.token = 'other-session';
      premium.syncAccount();
      zone.complete('Asia/Ho_Chi_Minh');

      expect(await pending, isNull);
      expect(adapter.requests, isEmpty);
      expect(premium.submitting, isFalse);
    },
  );

  test('Premium mutations use server methods and known field names', () async {
    final auth = _signedIn();
    final premium = PremiumProvider(auth)..syncAccount();
    final workout = WorkoutProvider(auth)..syncAccount();
    final adapter = _Adapter((request) {
      if (request.method == 'GET') return _json(_calendar('2026-11-23'));
      if (request.path.endsWith('/check-ins'))
        return _json({'id': 'check-in'}, 201);
      if (request.path.endsWith('/reschedule'))
        return ResponseBody.fromString('', 204);
      if (request.path.endsWith('/start')) return _json({'id': 'started'});
      final data = request.data as Map<String, dynamic>;
      if (request.path.endsWith('/decision')) {
        return _json({
          'state': switch (data['decision']) {
            'Accept' => 'Accepted',
            'Reject' => 'Rejected',
            _ => 'Deferred',
          },
        });
      }
      if (request.path.endsWith('/guidance')) {
        return _json({
          'status': 'NeedsReviewedPolicy',
          'foodBasketStatus': 'NeedsAvoidanceReview',
        });
      }
      return _json({
        'status': 'Ready',
        'id': 'proposal',
        'state': 'Pending',
        'preview': <String, dynamic>{},
      });
    });
    auth.dio.httpClientAdapter = adapter;

    expect(await premium.submitCheckIn({'waistCm': 81}), isNotNull);
    expect(
      await premium.createProposal(preferredMinutes: 20, consent: true),
      isNotNull,
    );
    for (final (decision, state) in [
      ('Defer', 'Deferred'),
      ('Reject', 'Rejected'),
      ('Accept', 'Accepted'),
    ]) {
      expect((await premium.decide('proposal', decision))?.state, state);
    }
    expect(await premium.reschedule('day', DateTime(2026, 11, 29)), isTrue);
    expect(
      await workout.startScheduled(workoutPlanId: 'plan', scheduleDayId: 'day'),
      isTrue,
    );
    final nutrition = await premium.requestNutrition({
      'consentVersion': 'nutrition-v1',
      'avoidedFoods': ['hạt điều'],
    });
    expect(nutrition?.foodBasketStatus, 'NeedsAvoidanceReview');
    expect(nutrition?.foodBasket, isNull);

    final writes = adapter.requests
        .where((request) => request.method == 'POST')
        .toList();
    expect(writes.map((request) => request.path), [
      '/api/premium/check-ins',
      '/api/premium/training/proposals',
      for (var i = 0; i < 3; i++)
        '/api/premium/training/proposals/proposal/decision',
      '/api/premium/calendar/days/day/reschedule',
      '/api/workout-sessions/start',
      '/api/premium/nutrition/guidance',
    ]);
    expect(writes[0].data, {
      'waistCm': 81,
      'timeZoneId': 'Asia/Ho_Chi_Minh',
      'consentVersion': 'health-check-in-v1',
    });
    expect((writes[1].data as Map)['consentVersion'], 'training-v1');
    expect(writes[5].data, {'localDate': '2026-11-29'});
    expect(writes[6].data, {'workoutPlanId': 'plan', 'scheduleDayId': 'day'});
  });

  test('a protected 401 expires only the session that sent it', () async {
    final expired = Completer<void>();
    FlutterSecureStorage.setMockInitialValues({'access_token': 'active-token'});
    final auth =
        AuthProvider(LocalStorageService(), onSessionExpired: expired.complete)
          ..token = 'active-token'
          ..status = AuthStatus.authenticated;
    final adapter = _Adapter((_) => _json({}, 401));
    auth.dio.httpClientAdapter = adapter;

    await expectLater(
      auth.dio.get(
        '/api/profile',
        options: Options(headers: {'Authorization': 'Bearer old-token'}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(auth.token, 'active-token');
    await expectLater(
      auth.dio.get('/api/profile'),
      throwsA(isA<DioException>()),
    );
    await expired.future;
    expect(auth.status, AuthStatus.unauthenticated);
    expect(auth.token, isNull);
    expect(
      await const FlutterSecureStorage().read(key: 'access_token'),
      isNull,
    );
  });

  test(
    'an expired restored JWT rotates once and keeps the same account scope',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'old-access',
        'access_token_refresh': 'old-refresh',
      });
      final auth = AuthProvider(LocalStorageService());
      final adapter = _Adapter((request) {
        if (request.path == '/api/auth/refresh') {
          expect(request.data, {'refreshToken': 'old-refresh'});
          return _json({
            'userId': 'existing-account',
            'email': 'fixture@example.invalid',
            'accessToken': 'new-access',
            'refreshToken': 'new-refresh',
          });
        }
        if (request.path == '/api/auth/me') {
          return request.headers['Authorization'] == 'Bearer new-access'
              ? _json({'id': 'existing-account'})
              : _json({}, 401);
        }
        throw StateError('Unexpected path: ${request.path}');
      });
      auth.dio.httpClientAdapter = adapter;
      expect(await auth.restoreSession(), AuthStatus.authenticated);
      expect(auth.token, 'new-access');
      expect(auth.sessionOwner, 'old-access');
      expect(auth.userId, 'existing-account');
      expect(
        await const FlutterSecureStorage().read(key: 'access_token_refresh'),
        'new-refresh',
      );
      expect(
        adapter.requests.where((r) => r.path == '/api/auth/refresh'),
        hasLength(1),
      );
      auth.dispose();
    },
  );

  testWidgets(
    'nutrition without consent offers the survey and never posts guidance',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 2200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final auth = _signedIn();
      final premium = PremiumProvider(auth)..syncAccount();
      final readiness = ReadinessProvider(auth)..syncAccount();
      final adapter = _Adapter((request) {
        expect(request.method, 'GET');
        expect(request.path, '/api/profile/readiness');
        return _json({
          'tier': 'Premium',
          'surveyIncomplete': true,
          'nutrition': {
            'status': 'Incomplete',
            'missingFields': ['nutritionConsent'],
            'needsConsent': true,
            'nextAction': 'CompleteNutritionSurvey',
            'warnings': [],
          },
          'assessment': {
            'status': 'Ready',
            'missingFields': [],
            'needsConsent': false,
            'nextAction': 'None',
            'warnings': [],
          },
          'training': {
            'status': 'Incomplete',
            'missingFields': [],
            'needsConsent': true,
            'nextAction': 'CompleteTrainingSurvey',
            'warnings': [],
          },
          'existingMeasurements': {},
        });
      });
      auth.dio.httpClientAdapter = adapter;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: premium),
            ChangeNotifierProvider.value(value: readiness),
          ],
          child: const MaterialApp(home: NutritionGuidanceScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('BỔ SUNG THÔNG TIN'), findsOneWidget);
      expect(find.text('Chưa tính'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.contains('nutrition')),
        isEmpty,
      );
    },
  );

  testWidgets('workout player resumes at the first unrecorded exercise', (
    tester,
  ) async {
    final auth = AuthProvider(LocalStorageService())..status = AuthStatus.guest;
    final workout = WorkoutProvider(auth)..startGuestWorkout();
    final rows = workout.session!['exercises'] as List;
    rows.first['isCompleted'] = true;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: workout,
        child: const MaterialApp(home: WorkoutSessionScreen()),
      ),
    );
    expect(find.text('Bài 2 / ${rows.length}'), findsOneWidget);
    expect(find.text(rows[1]['exercise']['name'] as String), findsOneWidget);
  });

  testWidgets(
    'splash covers session restoration and readiness without a duplicate load',
    (tester) async {
      SharedPreferences.setMockInitialValues({'debug_process_id': pid});
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'restore-session',
      });
      final me = Completer<ResponseBody>();
      final readiness = Completer<ResponseBody>();
      final auth = AuthProvider(LocalStorageService());
      final entitlement = EntitlementProvider(auth);
      final adapter = _Adapter(
        (request) => switch (request.path) {
          '/api/auth/me' => me.future,
          '/api/profile/readiness' => readiness.future,
          _ => _startupResponse(request),
        },
      );
      auth.dio.httpClientAdapter = adapter;

      await tester.pumpWidget(
        _startupApp(auth, entitlement, const SplashScreen()),
      );
      await tester.pump();
      expect(find.text('Đang khởi động Core-Up…'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('assets/crunch_chibi_01.png')),
        findsOneWidget,
      );
      expect(find.byType(CoreNavBar), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Đang mất thêm chút thời gian.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('assets/crunch_chibi_01.png')),
        findsOneWidget,
      );

      me.complete(_json({'id': 'user-id'}));
      await tester.pumpAndSettle();
      expect(find.text('Đang tải kế hoạch hôm nay…'), findsOneWidget);
      expect(find.byType(CoreNavBar), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == '/api/profile/readiness'),
        hasLength(1),
      );

      readiness.complete(_json({'tier': 'Free'}));
      await tester.pumpAndSettle();
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.text('Trang chủ'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('2 buổi'), 240);
      expect(find.text('2 buổi'), findsOneWidget);
      for (final path in [
        '/api/account/entitlement',
        '/api/profile',
        '/api/profile/readiness',
        '/api/progress/summary',
      ]) {
        expect(
          adapter.requests.where((r) => r.path == path),
          hasLength(1),
          reason: path,
        );
      }
    },
  );

  testWidgets(
    'restored Guest has three tabs and can open profile without Premium',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'debug_process_id': pid,
        'app_session_mode': 'guest',
      });
      final auth = AuthProvider(LocalStorageService());
      final entitlement = EntitlementProvider(auth);
      final adapter = _Adapter(_startupResponse);
      auth.dio.httpClientAdapter = adapter;

      await tester.pumpWidget(
        _startupApp(auth, entitlement, const SplashScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1499));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(CoreNavBar), findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(find.byType(CoreNavBar), findsOneWidget);
      await tester.pumpAndSettle();

      final bar = tester.widget<CoreNavBar>(find.byType(CoreNavBar));
      expect(bar.items, hasLength(3));
      expect(find.text('Premium'), findsNothing);
      expect(find.byType(PremiumHubScreen, skipOffstage: false), findsNothing);
      await tester.tap(find.text('Cá nhân'));
      await tester.pumpAndSettle();
      expect(find.text('Bạn đang dùng chế độ khách'), findsOneWidget);
      expect(adapter.requests, isEmpty);
    },
  );

  testWidgets(
    'Free sees an unavailable checkout and Premium activation dismisses it',
    (tester) async {
      final auth = _signedIn();
      final entitlement = EntitlementProvider(auth);
      var premium = false;
      final adapter = _Adapter(
        (request) => _startupResponse(request, premium: premium),
      );
      auth.dio.httpClientAdapter = adapter;
      entitlement.syncAccount();

      await tester.pumpWidget(
        _startupApp(
          auth,
          entitlement,
          const ShellScreen(initialTab: shellPremiumTab),
        ),
      );
      await tester.pumpAndSettle();
      final upgrade = find.text('NÂNG CẤP PREMIUM');
      await tester.ensureVisible(upgrade);
      await tester.pumpAndSettle();
      await tester.tap(upgrade);
      await tester.pumpAndSettle();
      expect(find.text('Nâng cấp Core-Up Premium'), findsOneWidget);
      expect(find.textContaining('chưa khả dụng'), findsNothing);
      expect(find.text('Vui lòng thử lại sau.'), findsOneWidget);
      expect(find.textContaining('Development'), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.where((r) => r.path == '/api/premium/payments/offer'),
        hasLength(2),
      );
      // Unavailable checkout never shows a price or a QR.
      expect(find.textContaining('₫'), findsNothing);
      expect(find.textContaining('Quét bằng ứng dụng'), findsNothing);
      expect(
        find.textContaining(RegExp('demo', caseSensitive: false)),
        findsNothing,
      );
      expect(adapter.requests.any((r) => r.method != 'GET'), isFalse);

      premium = true;
      final refresh = entitlement.refresh();
      await tester.pumpAndSettle();
      await refresh;
      expect(find.byType(PremiumPaywallScreen), findsNothing);
      expect(entitlement.hasPremium, isTrue);
      expect(find.byType(CoreNavBar), findsOneWidget);
      expect(
        tester.widget<CoreNavBar>(find.byType(CoreNavBar)).selectedIndex,
        shellPremiumTab,
      );
      expect(find.text('Đề xuất giáo trình'), findsOneWidget);

      expect(upgrade, findsNothing);
      expect(
        adapter.requests.where((r) => r.path == '/api/premium/calendar'),
        isNotEmpty,
      );

      await tester.tap(find.text('Cá nhân'));
      await tester.pumpAndSettle();
      expect(find.text('Nâng cấp Premium'), findsNothing);
      final active = find.text('Premium đang hoạt động');
      await tester.ensureVisible(active);
      await tester.pumpAndSettle();
      await tester.tap(active);
      await tester.pumpAndSettle();
      expect(find.text('Đề xuất giáo trình'), findsOneWidget);
      expect(find.textContaining('Dùng thử'), findsNothing);
      expect(adapter.requests.any((r) => r.method != 'GET'), isFalse);
    },
  );

  testWidgets(
    'Accepted schedule starts tomorrow and is never shown as a new proposal',
    (tester) async {
      final auth = _signedIn();
      final entitlement = EntitlementProvider(auth);
      final adapter = _Adapter((request) {
        return switch (request.path) {
          '/api/premium/calendar/coach-today' => _json(_coach('StartsLater')),
          '/api/profile/readiness' => _json({
            'tier': 'Premium',
            'assessment': {'status': 'Ready'},
            'training': {'status': 'Ready'},
            'trainingPlanReady': true,
            'standardWorkoutAvailable': true,
          }),
          _ => _startupResponse(request, premium: true),
        };
      });
      auth.dio.httpClientAdapter = adapter;
      entitlement.syncAccount();
      await tester.pumpWidget(
        _startupApp(
          auth,
          entitlement,
          const Scaffold(body: StartWorkoutHero()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('BẮT ĐẦU TẬP'));
      await tester.pumpAndSettle();
      expect(find.text('Lịch của bạn đã được xác nhận'), findsOneWidget);
      expect(
        find.textContaining('Kế hoạch bắt đầu vào T7, 28/11'),
        findsOneWidget,
      );
      expect(find.text('Xem đề xuất lịch'), findsNothing);
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'Home reloads current coach status, opens the scheduled preview, and handles recovery safely',
    (tester) async {
      final auth = _signedIn();
      final entitlement = EntitlementProvider(auth);
      var status = 'Rest';
      var fail = false;
      final adapter = _Adapter((request) {
        return switch (request.path) {
          '/api/premium/calendar/coach-today' =>
            fail
                ? _json({'detail': 'Không tải được lịch'}, 503)
                : _json(_coach(status)),
          '/api/profile/readiness' => _json({
            'tier': 'Premium',
            'assessment': {'status': 'Ready'},
            'training': {'status': 'Ready'},
            'trainingPlanReady': true,
            'standardWorkoutAvailable': true,
          }),
          '/api/workout-plans/scheduled-plan' => _json({
            'name': 'Kế hoạch từ backend',
            'exercises': [],
          }),
          _ => _startupResponse(request, premium: true),
        };
      });
      auth.dio.httpClientAdapter = adapter;
      entitlement.syncAccount();
      await tester.pumpWidget(
        _startupApp(
          auth,
          entitlement,
          const Scaffold(body: StartWorkoutHero()),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.text('BẮT ĐẦU TẬP');
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('Hôm nay là ngày nghỉ'), findsWidgets);
      expect(find.text('Cân nhắc tập thêm'), findsNothing);
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      status = 'Rescheduled';
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('Buổi hôm nay đã được dời'), findsWidgets);
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      status = 'Recovery';
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('Hôm nay là ngày phục hồi'), findsWidgets);
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      fail = true;
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('Không tải được lịch'), findsOneWidget);
      expect(find.text('Xem đề xuất lịch'), findsNothing);
      fail = false;
      status = 'Workout';
      await tester.tap(start);
      await tester.pumpAndSettle();
      final preview = tester.widget<WorkoutPreviewScreen>(
        find.byType(WorkoutPreviewScreen),
      );
      expect(preview.day?.scheduleDayId, 'day');
      expect(preview.day?.workoutPlanId, 'scheduled-plan');
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'Premium checkout stays pending until reconcile then refreshes the entitlement',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(414, 896));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final auth = _signedIn();
      final entitlement = EntitlementProvider(auth);
      var premium = false;
      var payment = 'Pending';
      var createRequests = 0;
      Map<String, Object> order() => {
        'id': 'fixture-order',
        'status': payment,
        'provider': 'LocalSandbox',
        'amount': 1000,
        'expiresAtUtc': DateTime.now()
            .add(const Duration(minutes: 10))
            .toUtc()
            .toIso8601String(),
        'transferReference': 'FIXTURE',
        if (payment == 'Pending') 'qrPayload': 'COREUP-SANDBOX:FIXTURE',
      };
      final adapter = _Adapter((request) {
        return switch (request.path) {
          '/api/premium/payments/offer' => _json({
            'available': true,
            'mode': 'LocalSandbox',
            'amount': 1000,
            'entitlementDays': 30,
          }),
          '/api/premium/payments/orders' when ++createRequests == 1 =>
            throw DioException.connectionError(
              requestOptions: request,
              reason: 'fixture',
            ),
          '/api/premium/payments/orders' => _json(order(), 201),
          '/api/premium/payments/orders/fixture-order/reconcile' => _json(
            order(),
          ),
          _ => _startupResponse(request, premium: premium),
        };
      });
      auth.dio.httpClientAdapter = adapter;
      entitlement.syncAccount();
      await tester.pumpWidget(
        _startupApp(auth, entitlement, const PremiumPaywallScreen()),
      );
      await tester.pumpAndSettle();
      expect(createRequests, 1);
      expect(find.byType(QrImageView), findsNothing);
      expect(
        find.text('Không thể tải thông tin thanh toán. Vui lòng thử lại.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      // The QR popup opens by itself once the order is pending.
      expect(find.text('Quét mã để thanh toán'), findsOneWidget);
      expect(find.text('HAN CONG DAO'), findsNothing);
      expect(find.text('56050702705'), findsOneWidget);
      // Popup lives 5 minutes; amount and plan length are not shown on it.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              RegExp(r'^Tự đóng sau 0(5:00|4:5\d)$').hasMatch(w.data ?? ''),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('₫'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('30 ngày'),
        ),
        findsNothing,
      );
      final qr = find.byType(QrImageView);
      expect(
        find.descendant(of: qr, matching: find.byType(CustomPaint)),
        findsOneWidget,
      );
      expect(tester.getRect(qr).size, const Size(260, 260));
      expect(tester.getRect(qr).bottom, lessThan(896));
      expect(tester.takeException(), isNull);
      expect(createRequests, 2);
      expect(adapter.requests.any((r) => r.path.endsWith('/qr')), isFalse);
      for (final hidden in ['mô phỏng', 'thử nghiệm', 'kiểm thử', 'CUP', 'Mã đơn', 'Hạn đơn']) {
        expect(find.textContaining(hidden), findsNothing, reason: hidden);
      }

      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Đang chờ thanh toán'), findsOneWidget);
      expect(find.text('Mở mã QR thanh toán'), findsOneWidget);
      expect(find.text('Thanh toán thành công'), findsNothing);
      expect(entitlement.hasPremium, isFalse);
      payment = 'Paid';
      premium = true;
      await tester.ensureVisible(find.text('Kiểm tra trạng thái'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiểm tra trạng thái').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Thanh toán thành công'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(entitlement.hasPremium, isTrue);
      expect(find.text('Vào Premium'), findsOneWidget);
      expect(
        adapter.requests.any((r) => r.path == '/api/profile/readiness'),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('An expired bank order can enter review without showing Paid', (
    tester,
  ) async {
    final auth = _signedIn();
    final entitlement = EntitlementProvider(auth);
    Map<String, Object> order(String status) => {
      'id': 'bank-fixture',
      'status': status,
      'amount': 10000,
      'expiresAtUtc': '2026-01-01T00:00:00Z',
      'transferReference': 'CUP12345678901234567890',
    };
    auth.dio.httpClientAdapter = _Adapter(
      (request) => switch (request.path) {
        '/api/premium/payments/offer' => _json({
          'available': false,
          'mode': 'Unavailable',
          'openOrder': order('Expired')..['qrPayload'] = 'STALE-FIXTURE',
        }),
        '/api/premium/payments/orders/bank-fixture/reconcile' => _json(
          order('NeedsReview'),
        ),
        _ => _startupResponse(request),
      },
    );
    entitlement.syncAccount();
    await tester.pumpWidget(
      _startupApp(auth, entitlement, const PremiumPaywallScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Đơn đã hết hạn'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    await tester.tap(find.text('Kiểm tra trạng thái'));
    await tester.pumpAndSettle();
    expect(find.text('Đang xác nhận thanh toán'), findsOneWidget);
    expect(find.text('Thanh toán thành công'), findsNothing);
    expect(find.text('Vào Premium'), findsNothing);
    expect(entitlement.hasPremium, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'onboarding and Guest summary fit a small screen with large text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      MaterialApp app(Widget home) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2), disableAnimations: true),
          child: child!,
        ),
        home: home,
      );
      await tester.pumpWidget(
        app(
          OnboardingScreen(destinationBuilder: (_) => const SizedBox.shrink()),
        ),
      );
      await tester.tap(find.text('Tiếp tục'));
      await tester.pump();
      expect(find.text('Giáo trình chuẩn theo mức'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final auth = AuthProvider(LocalStorageService())
        ..status = AuthStatus.guest;
      final workout = WorkoutProvider(auth)..startGuestWorkout();
      await tester.pumpWidget(
        app(
          ChangeNotifierProvider.value(
            value: workout,
            child: const WorkoutCompleteScreen(),
          ),
        ),
      );
      await tester.scrollUntilVisible(find.text('VỀ TRANG CHỦ'), 200);
      expect(find.text('VỀ TRANG CHỦ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
