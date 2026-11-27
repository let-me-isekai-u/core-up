// Fixtures mirror SurveyReadinessResponse (SurveyContracts.cs) for parsing and
// provider behaviour only; the app always reads readiness from the API.
import 'dart:async';
import 'dart:convert';

import 'package:core_up_mobile/core/storage/local_storage_service.dart';
import 'package:core_up_mobile/models/profile/readiness_models.dart';
import 'package:core_up_mobile/providers/auth_provider.dart';
import 'package:core_up_mobile/providers/readiness_provider.dart';
import 'package:core_up_mobile/screens/core_up_screens.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

Map<String, Object?> _section(
  String status, [
  List<String> missing = const [],
]) => {
  'status': status,
  'missingFields': missing,
  'needsConsent': false,
  'nextAction': 'None',
  'warnings': <String>[],
};

Map<String, Object?> _readiness({String nutritionRevision = 'rev-1'}) => {
  'tier': 'Premium',
  'surveyStatus': 'Incomplete',
  'surveyIncomplete': true,
  'nextAction': 'CompleteAssessment',
  'standardWorkoutAvailable': false,
  'trainingPlanReady': false,
  'nutritionReady': true,
  'reeReady': false,
  'missingSections': ['assessment', 'training'],
  'missingFields': ['confirmedAssessment'],
  'assessment': _section('Incomplete', ['confirmedAssessment']),
  'training': _section('Incomplete', ['trainingConsent', 'preferredMinutes']),
  'nutrition': _section('Ready'),
  'reeMissingFields': ['confirmCurrentMeasurements'],
  'existingMeasurements': {
    'dateOfBirth': '1995-01-01',
    'heightCm': 170,
    'weightKg': 65,
  },
  'nutritionDraft': {
    'revision': nutritionRevision,
    'consent': 'Granted',
    'consentVersion': 'nutrition-v1',
    'updatedAtUtc': '2026-11-27T03:00:00Z',
    'inputs': {
      'screening': 'NoListedFlags',
      'heightCm': 168,
      'weightKg': 64,
      'includeFoodBasket': true,
      'goal': null,
    },
  },
};

AuthProvider _signedIn(String token) => AuthProvider(LocalStorageService())
  ..token = token
  ..status = AuthStatus.authenticated;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const zone = MethodChannel('coreup/timezone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(
    () => messenger.setMockMethodCallHandler(
      zone,
      (_) async => 'Asia/Ho_Chi_Minh',
    ),
  );
  tearDown(() => messenger.setMockMethodCallHandler(zone, null));

  test('readiness keeps tier and survey completion separate', () {
    final r = SurveyReadiness.fromJson(_readiness());
    expect(r.premium, isTrue);
    expect(r.trainingPlanReady, isFalse);
    expect(r.actionableSections, ['assessment', 'training']);
    expect(r.nutritionDraft!.revision, 'rev-1');
  });

  test('nutrition request reuses the draft and drops stale measurements', () {
    final body = nutritionRequestFromDraft(
      SurveyReadiness.fromJson(_readiness()),
    )!;
    expect(body['consentVersion'], 'nutrition-v1');
    expect(body['screening'], 'NoListedFlags');
    expect(body.containsKey('heightCm'), isFalse);
    expect(body.containsKey('goal'), isFalse);
  });

  test(
    'a 409 draft conflict reloads readiness and reports the conflict',
    () async {
      final auth = _signedIn('t-409');
      final provider = ReadinessProvider(auth)..syncAccount();
      final adapter = _Adapter((request) {
        if (request.method == 'PUT')
          return _json({'detail': 'Bản khảo sát đã thay đổi.'}, 409);
        expect(request.queryParameters['timeZoneId'], 'Asia/Ho_Chi_Minh');
        return _json(_readiness(nutritionRevision: 'rev-2'));
      });
      auth.dio.httpClientAdapter = adapter;
      await expectLater(
        provider.saveDraft(
          'nutrition',
          revision: 'rev-1',
          consent: 'Granted',
          consentVersion: 'nutrition-v1',
          inputs: {},
        ),
        throwsA(isA<SurveyConflict>()),
      );
      expect(provider.data!.nutritionDraft!.revision, 'rev-2');
      final put = adapter.requests.firstWhere((r) => r.method == 'PUT');
      expect(put.path, '/api/profile/readiness/nutrition');
      expect((put.data as Map)['revision'], 'rev-1');
    },
  );

  test('survey prompt is shown once per session token', () {
    final first = ReadinessProvider(_signedIn('session-a'))..syncAccount();
    expect(first.promptAlreadyShown, isFalse);
    first.markPromptShown();
    expect(
      (ReadinessProvider(
        _signedIn('session-a'),
      )..syncAccount()).promptAlreadyShown,
      isTrue,
    );
    expect(
      (ReadinessProvider(
        _signedIn('session-b'),
      )..syncAccount()).promptAlreadyShown,
      isFalse,
    );
  });
}
