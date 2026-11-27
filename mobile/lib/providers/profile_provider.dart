import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'auth_provider.dart';

class ProfileProvider extends ChangeNotifier {
  ProfileProvider(this.api);
  final AuthProvider api;
  Map<String, dynamic>? data;
  bool loading = false, missing = false;
  bool _saving = false;
  int _request = 0;
  String? error, _owner;

  String get _account => '${api.status.name}:${api.sessionOwner}';
  bool _isCurrent(String? owner, int request) =>
      owner == _owner && owner == _account && request == _request;

  void syncAccount() {
    final owner = _account;
    if (_owner == owner) return;
    _owner = owner;
    data = null;
    missing = false;
    error = null;
    loading = false;
    _saving = false;
    _request++;
  }

  Future<bool> load() async {
    if (!api.isAuthenticated) return false;
    syncAccount();
    if (_saving) return false;
    final owner = _owner;
    final request = ++_request;
    loading = true;
    missing = false;
    error = null;
    notifyListeners();
    try {
      final response = await api.dio.get('/api/profile');
      if (!_isCurrent(owner, request)) return false;
      data = Map<String, dynamic>.from(response.data);
      return true;
    } catch (e) {
      if (!_isCurrent(owner, request)) return false;
      missing = e is DioException && e.response?.statusCode == 404;
      if (missing) data = null;
      error = missing ? null : _message(e);
      return false;
    } finally {
      if (_isCurrent(owner, request)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  String _message(Object error) {
    if (error is DioException && error.response?.data is Map) {
      final body = error.response!.data as Map;
      if (body['detail'] is String) return body['detail'] as String;
      if (body['errors'] is Map)
        return 'Vui lòng kiểm tra câu trả lời, mức tập và số đo đã nhập.';
    }
    return api.message(error);
  }

  Future<Map<String, dynamic>?> recommend(List<int> answers) async {
    if (!api.isAuthenticated) return null;
    syncAccount();
    final owner = _owner;
    error = null;
    try {
      final response = await api.dio.post(
        '/api/profile/fitness-assessment/preview',
        data: {'answers': answers},
      );
      if (owner != _owner || !api.isAuthenticated) return null;
      return Map<String, dynamic>.from(response.data);
    } catch (e) {
      if (owner != _owner) return null;
      error = _message(e);
      notifyListeners();
      return null;
    }
  }

  Future<bool> saveAssessment(Map<String, dynamic> body) =>
      _save('/api/profile/fitness-assessment', body);

  Future<bool> saveMeasurements(Map<String, dynamic> body) =>
      _save('/api/profile/measurements', body, put: true);

  Future<bool> save(Map<String, dynamic> body) => _save('/api/profile', body);

  Future<bool> _save(
    String path,
    Map<String, dynamic> body, {
    bool put = false,
  }) async {
    if (!api.isAuthenticated) return false;
    syncAccount();
    if (_saving) return false;
    final owner = _owner;
    final request = ++_request;
    final token = api.token;
    final options = token == null
        ? null
        : Options(headers: {'Authorization': 'Bearer $token'});
    _saving = true;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final response = put
          ? await api.dio.put(path, data: body, options: options)
          : await api.dio.post(path, data: body, options: options);
      if (!_isCurrent(owner, request)) return false;
      data = Map<String, dynamic>.from(response.data);
      missing = false;
      api.needsProfile = false;
      return true;
    } catch (e) {
      if (_isCurrent(owner, request)) error = _message(e);
      return false;
    } finally {
      if (_isCurrent(owner, request)) {
        _saving = false;
        loading = false;
        notifyListeners();
      }
    }
  }
}
