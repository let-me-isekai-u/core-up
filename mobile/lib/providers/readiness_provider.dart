import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/utils/device_time_zone.dart';
import '../models/profile/readiness_models.dart';
import 'auth_provider.dart';

/// Thrown by draft saves when the server revision moved on (HTTP 409).
class SurveyConflict implements Exception {
  const SurveyConflict(this.message);
  final String message;
}

/// GET /api/profile/readiness + PUT /api/profile/readiness/{section}.
/// Readiness is server-authoritative; entitlement is never used as a proxy.
class ReadinessProvider extends ChangeNotifier {
  ReadinessProvider(this.api);
  final AuthProvider api;
  String? _owner;
  int _request = 0;

  SurveyReadiness? data;
  bool loading = false, saving = false;
  String? error;

  /// The once-per-session survey prompt. Memory only: a cold launch or a new
  /// login (new token) may show it again; tab switches/resume/reload do not.
  static final Set<String> _promptedSessions = {};
  bool get promptAlreadyShown =>
      _owner != null && _promptedSessions.contains(_owner);
  void markPromptShown() {
    if (_owner != null) _promptedSessions.add(_owner!);
  }

  String? get _requestOwner =>
      api.isAuthenticated && api.sessionOwner == _owner ? _owner : null;
  bool _owns(String owner) => _requestOwner == owner;
  Options _asOwner(String owner) => Options(
    headers: {'Authorization': 'Bearer ${_owns(owner) ? api.token : owner}'},
  );

  void syncAccount() {
    final owner = api.isAuthenticated ? api.sessionOwner : null;
    if (_owner == owner) return;
    _owner = owner;
    data = null;
    error = null;
    loading = saving = false;
    _request++;
  }

  String message(Object e) {
    if (e is DioException) {
      final body = e.response?.data;
      if (body is Map && body['detail'] is String)
        return body['detail'] as String;
    }
    return api.message(e);
  }

  Future<bool> load() async {
    final owner = _requestOwner;
    if (owner == null) return false;
    final request = ++_request;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final zone = await deviceTimeZoneId();
      final r = await api.dio.get(
        '/api/profile/readiness',
        queryParameters: {'timeZoneId': zone},
        options: _asOwner(owner),
      );
      if (!_owns(owner) || request != _request) return false;
      data = SurveyReadiness.fromJson(Map<String, dynamic>.from(r.data));
      return true;
    } catch (e) {
      if (_owns(owner) && request == _request) error = message(e);
      return false;
    } finally {
      if (_owns(owner) && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// section: assessment | training | nutrition. Returns the saved draft or
  /// throws [SurveyConflict] after reloading the newest server state.
  Future<SurveyDraft?> saveDraft(
    String section, {
    required String? revision,
    String? consent,
    String? consentVersion,
    required Map<String, dynamic> inputs,
    bool confirmCurrentMeasurements = false,
  }) async {
    final owner = _requestOwner;
    if (owner == null || saving) return null;
    saving = true;
    error = null;
    notifyListeners();
    try {
      final r = await api.dio.put(
        '/api/profile/readiness/$section',
        options: _asOwner(owner),
        data: {
          'revision': revision,
          'consent': consent,
          'consentVersion': consentVersion,
          'inputs': inputs,
          'confirmCurrentMeasurements': confirmCurrentMeasurements,
        },
      );
      if (!_owns(owner)) return null;
      return SurveyDraft.fromJson(Map<String, dynamic>.from(r.data));
    } on DioException catch (e) {
      if (!_owns(owner)) return null;
      if (e.response?.statusCode == 409) {
        final text = message(e);
        saving = false;
        await load();
        throw SurveyConflict(text);
      }
      error = message(e);
      return null;
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return null;
    } finally {
      if (_owns(owner)) {
        saving = false;
        notifyListeners();
      }
    }
  }

  /// PUT /api/premium/check-ins/{id}/complete-recovery for this week's check-in.
  Future<bool> completeRecovery(
    String checkInId, {
    required String recovery,
    required bool pain,
  }) async {
    final owner = _requestOwner;
    if (owner == null || saving) return false;
    saving = true;
    error = null;
    notifyListeners();
    try {
      await api.dio.put(
        '/api/premium/check-ins/$checkInId/complete-recovery',
        options: _asOwner(owner),
        data: {'recovery': recovery, 'painOrLimitation': pain},
      );
      return _owns(owner);
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return false;
    } finally {
      if (_owns(owner)) {
        saving = false;
        notifyListeners();
      }
    }
  }
}
