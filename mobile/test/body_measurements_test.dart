import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/models/profile/readiness_models.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/profile_provider.dart';
import 'package:core_up_mobile/providers/readiness_provider.dart';
import 'package:core_up_mobile/providers/workout_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'username_auth_test.dart' show AuthAdapter, jsonBody;

class _Fixture {
  _Fixture({required String tier, Map<String, dynamic>? saved}) {
    auth = AuthProvider(LocalStorageService())
      ..status = AuthStatus.authenticated
      ..token = 'test-session'
      ..userId = 'test-user';
    profile = ProfileProvider(auth)
      ..data = saved
      ..missing = saved == null;
    readiness = ReadinessProvider(auth)
      ..syncAccount()
      ..data = SurveyReadiness.fromJson({'tier': tier});
    workout = WorkoutProvider(auth)..syncAccount();
  }

  late final AuthProvider auth;
  late final ProfileProvider profile;
  late final ReadinessProvider readiness;
  late final WorkoutProvider workout;

  Widget app({bool allowDefer = true}) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: profile),
      ChangeNotifierProvider.value(value: readiness),
      ChangeNotifierProvider.value(value: workout),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [BodyMeasurementsCard(allowDefer: allowDefer)],
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const zoneChannel = MethodChannel('coreup/timezone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      zoneChannel,
      (_) async => 'Asia/Ho_Chi_Minh',
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(zoneChannel, null));

  for (final tier in ['Free', 'Premium']) {
    testWidgets('$tier shows optional measurements even without a profile', (
      tester,
    ) async {
      final fixture = _Fixture(tier: tier);
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      expect(find.text('Chỉ số cơ thể'), findsOneWidget);
      expect(find.text('Chưa cung cấp'), findsNWidgets(2));
      expect(find.text('Chưa đủ số đo'), findsOneWidget);
      expect(find.text('Bổ sung ngay'), findsOneWidget);
      expect(find.text('Để sau'), findsOneWidget);
    });
  }

  testWidgets(
    'deferral persists for this account and keeps the editor accessible',
    (tester) async {
      final fixture = _Fixture(tier: 'Free');
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      expect(find.text('Để sau'), findsNothing);
      expect(find.text('Bổ sung số đo'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_Fixture(tier: 'Free').app());
      await tester.pumpAndSettle();
      expect(find.text('Để sau'), findsNothing);
      expect(find.text('Bổ sung số đo'), findsOneWidget);

      final other = _Fixture(tier: 'Premium');
      other.auth.userId = 'a-different-test-user';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(other.app());
      await tester.pumpAndSettle();
      expect(find.text('Để sau'), findsOneWidget);
    },
  );

  testWidgets(
    'a pending survey keeps one prominent prompt and a direct measurements link',
    (tester) async {
      final fixture = _Fixture(tier: 'Premium');
      fixture.readiness.data = SurveyReadiness.fromJson({
        'tier': 'Premium',
        'surveyIncomplete': true,
      });
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      expect(find.text('Bổ sung ngay'), findsNothing);
      expect(find.text('Bổ sung số đo'), findsOneWidget);
      await tester.tap(find.text('Bổ sung số đo'));
      await tester.pumpAndSettle();
      expect(find.text('Số đo cơ thể'), findsOneWidget);
    },
  );

  testWidgets('Guest Home never asks for measurements or displays BMI', (
    tester,
  ) async {
    final auth = AuthProvider(LocalStorageService())..status = AuthStatus.guest;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: Scaffold(body: HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sẵn sàng tập luyện?'), findsOneWidget);
    expect(find.text('Chỉ số cơ thể'), findsNothing);
    expect(find.text('BMI'), findsNothing);
  });

  testWidgets(
    'partial profile prefills height and hides a legacy BMI without weight',
    (tester) async {
      final fixture = _Fixture(
        tier: 'Free',
        saved: {'heightCm': 180, 'bmi': 22},
      );
      await tester.pumpWidget(fixture.app(allowDefer: false));
      expect(find.text('180 cm'), findsOneWidget);
      expect(find.text('Chưa đủ số đo'), findsOneWidget);
      expect(find.text('22.0 kg/m²'), findsNothing);
      await tester.tap(find.text('Bổ sung số đo'));
      await tester.pumpAndSettle();
      final height = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Chiều cao (cm)'),
      );
      final weight = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Cân nặng (kg)'),
      );
      expect(height.controller!.text, '180');
      expect(weight.controller!.text, isEmpty);
    },
  );

  testWidgets(
    'validation and save errors preserve input, then success updates the card',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(450, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture(tier: 'Free');
      var saveAttempts = 0;
      final adapter = AuthAdapter((request) {
        if (request.path == '/api/profile/measurements') {
          saveAttempts++;
          expect(request.method, 'PUT');
          expect((request.data as Map)['heightCm'], 180);
          expect((request.data as Map)['weightKg'], 80.5);
          if (saveAttempts == 1)
            return jsonBody('{"detail":"Chưa lưu được số đo."}', 503);
          return jsonBody(
            '{"id":"profile","heightCm":180,"weightKg":80.5,"bmi":24.8,"bmiCategory":null}',
          );
        }
        if (request.path == '/api/profile/readiness')
          return jsonBody('{"tier":"Free"}');
        return jsonBody(request.path == '/api/progress/summary' ? '{}' : '[]');
      });
      fixture.auth.dio.httpClientAdapter = adapter;
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bổ sung ngay'));
      await tester.pumpAndSettle();
      final height = find.widgetWithText(TextFormField, 'Chiều cao (cm)');
      final weight = find.widgetWithText(TextFormField, 'Cân nặng (kg)');
      await tester.enterText(height, '1.8');
      await tester.enterText(weight, '80,5');
      await tester.tap(find.text('Tôi đồng ý lưu các số đo trên'));
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(saveAttempts, 0);
      await tester.enterText(height, '180');
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa lưu được số đo.'), findsOneWidget);
      expect(tester.widget<TextFormField>(weight).controller!.text, '80,5');
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(saveAttempts, 2);
      expect(find.text('80.5 kg'), findsOneWidget);
      expect(find.text('24.8 kg/m²'), findsOneWidget);
      expect(find.text('Cập nhật số đo'), findsOneWidget);
    },
  );

  testWidgets(
    'Premium explicitly confirms current measurements for REE using existing consent',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(460, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture(
        tier: 'Premium',
        saved: {'heightCm': 170, 'weightKg': 70, 'bmi': 24.2},
      );
      fixture.readiness.data = SurveyReadiness.fromJson({
        'tier': 'Premium',
        'nutritionReady': true,
        'nutritionDraft': {
          'revision': 'nutrition-revision',
          'consent': 'Granted',
          'consentVersion': 'nutrition-v1',
          'inputs': {
            'screening': 'NoListedFlags',
            'ageYears': 30,
            'equationBranch': 'MaleCoefficient',
          },
        },
      });
      var reeRequests = 0;
      fixture.auth.dio.httpClientAdapter = AuthAdapter((request) {
        switch (request.path) {
          case '/api/profile/measurements':
            return jsonBody('{"heightCm":170,"weightKg":66,"bmi":22.8}');
          case '/api/profile/readiness/nutrition':
            reeRequests++;
            expect(request.data, {
              'revision': 'nutrition-revision',
              'consent': 'Granted',
              'consentVersion': 'nutrition-v1',
              'confirmCurrentMeasurements': true,
              'inputs': {
                'screening': 'NoListedFlags',
                'ageYears': 30,
                'equationBranch': 'MaleCoefficient',
                'heightCm': 170,
                'weightKg': 66,
              },
            });
            return jsonBody('{"revision":"next"}');
          case '/api/profile/readiness':
            return jsonBody('{"tier":"Premium","reeReady":true}');
          default:
            return jsonBody(
              request.path == '/api/progress/summary' ? '{}' : '[]',
            );
        }
      });
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cập nhật số đo'));
      await tester.pumpAndSettle();
      final weight = find.widgetWithText(TextFormField, 'Cân nặng (kg)');
      await tester.enterText(weight, '66');
      await tester.tap(find.text('Tôi đồng ý lưu các số đo trên'));
      await tester.pump();
      await tester.tap(find.text('Dùng số đo hiện tại để cập nhật REE'));
      await tester.pump();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(
                CheckboxListTile,
                'Dùng số đo hiện tại để cập nhật REE',
              ),
            )
            .value,
        isTrue,
      );
      await tester.tap(find.text('Lưu số đo'));
      await tester.pumpAndSettle();
      expect(reeRequests, 1);
      expect(find.text('22.8 kg/m²'), findsOneWidget);
      expect(fixture.readiness.data?.reeReady, isTrue);
    },
  );
}
