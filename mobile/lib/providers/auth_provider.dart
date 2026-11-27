import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/auth/auth_response.dart';
import '../services/google_auth_service.dart';
import '../core/storage/local_storage_service.dart';

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:5027',
);

enum AuthStatus { initial, unauthenticated, guest, authenticated }

class AuthProvider extends ChangeNotifier {
  // The native macOS login Keychain supports the project's ad-hoc desktop
  // development signing. iOS/Android keep their existing secure-storage defaults.
  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  final LocalStorageService localStorage;
  final String tokenStorageKey;
  final VoidCallback? onSessionExpired;
  bool _disposed = false;
  late final Dio dio;
  String? token, error;
  String? _initialAccessToken, _refreshToken;
  Future<String?>? _pendingRefresh;
  String? get sessionOwner =>
      token == null ? null : _initialAccessToken ?? token;
  String get _refreshStorageKey => '${tokenStorageKey}_refresh';
  static const _requestOwner = 'coreup.auth.owner';
  static const _retried = 'coreup.auth.retried';
  Map<String, String> fieldErrors = {};
  AuthStatus status = AuthStatus.initial;
  bool needsProfile = false;
  bool needsEmailVerification = false;
  bool verificationRequired = false;
  String? email;
  String? userId;
  bool submitting = false;
  AuthProvider(
    this.localStorage, {
    this.tokenStorageKey = 'access_token',
    this.onSessionExpired,
  }) {
    dio = Dio(
      BaseOptions(
        baseUrl: apiBaseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          final currentToken = token;
          if (currentToken != null) {
            o.headers.putIfAbsent(
              'Authorization',
              () => 'Bearer $currentToken',
            );
          }
          if (currentToken != null &&
              o.headers['Authorization'] == 'Bearer $currentToken') {
            o.extra[_requestOwner] ??= sessionOwner;
          }
          h.next(o);
        },
        onError: _onError,
      ),
    );
  }
  bool get isGuest => status == AuthStatus.guest;
  bool get isAuthenticated => status == AuthStatus.authenticated;

  bool _isSessionRequest(String path) =>
      !path.startsWith('/api/auth/') || path == '/api/auth/me';

  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final request = error.requestOptions;
    final owner = request.extra[_requestOwner];
    if (_disposed ||
        error.response?.statusCode != 401 ||
        !_isSessionRequest(request.path) ||
        owner == null ||
        owner != sessionOwner) {
      handler.next(error);
      return;
    }
    if (request.extra[_retried] != true) {
      try {
        final renewed = request.headers['Authorization'] != 'Bearer $token'
            ? token
            : await _refreshAccessToken(owner as String);
        if (renewed != null && owner == sessionOwner) {
          request.headers['Authorization'] = 'Bearer $renewed';
          request.extra[_retried] = true;
          handler.resolve(await dio.fetch<dynamic>(request));
          return;
        }
      } on DioException catch (failure) {
        // A temporary network failure should leave the stored credentials intact.
        if (failure.response?.statusCode != 401) {
          handler.reject(failure);
          return;
        }
      } catch (_) {
        // An unavailable credential store must not strand the intercepted request.
      }
    }
    if (isAuthenticated && owner == sessionOwner) await _expireSession();
    handler.next(error);
  }

  Future<String?> _refreshAccessToken(String owner) async {
    final credential = _refreshToken;
    if (credential == null) return null;
    final pending = _pendingRefresh ??= _rotate(owner, credential);
    try {
      return await pending;
    } finally {
      if (identical(_pendingRefresh, pending)) _pendingRefresh = null;
    }
  }

  Future<String?> _rotate(String owner, String credential) async {
    final result = await dio.post(
      '/api/auth/refresh',
      data: {'refreshToken': credential},
    );
    final session = AuthResponse.fromJson(
      Map<String, dynamic>.from(result.data),
    );
    if (_disposed || sessionOwner != owner || session.refreshToken == null)
      return null;
    await _writeCredentials(session);
    if (_disposed || sessionOwner != owner) return null;
    _initialAccessToken ??= token;
    _refreshToken = session.refreshToken;
    token = session.accessToken;
    return token;
  }

  Future<void> _writeCredentials(AuthResponse session) async {
    await _storage.write(key: _refreshStorageKey, value: session.refreshToken);
    await _storage.write(key: tokenStorageKey, value: session.accessToken);
  }

  Future<void> _saveSignIn(AuthResponse session) async {
    await _writeCredentials(session);
    await localStorage.saveSessionMode('authenticated');
    token = _initialAccessToken = session.accessToken;
    _refreshToken = session.refreshToken;
    needsProfile = session.needsProfile;
    needsEmailVerification = session.needsEmailVerification;
    verificationRequired = session.verificationRequired;
    email = session.email;
    userId = session.userId;
    status = AuthStatus.authenticated;
  }

  Future<void> _clearCredentials({bool revoke = false}) async {
    final credential = _refreshToken;
    final pending = _pendingRefresh;
    token = _initialAccessToken = _refreshToken = null;
    _pendingRefresh = null;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
    await _deleteStoredToken();
    if (revoke && credential != null) {
      try {
        await dio.post(
          '/api/auth/logout',
          data: {'refreshToken': credential},
          options: Options(receiveTimeout: const Duration(seconds: 3)),
        );
      } on DioException {
        // Offline logout still clears device credentials.
      }
    }
  }

  Future<void> _expireSession() async {
    try {
      await Future.wait([_clearCredentials(), localStorage.clearSessionMode()]);
    } catch (_) {
      // An unavailable local store must not keep a rejected session active.
    }
    if (_disposed || token != null || !isAuthenticated) return;
    status = AuthStatus.unauthenticated;
    needsProfile = needsEmailVerification = verificationRequired = false;
    email = null;
    userId = null;
    fieldErrors = {};
    error = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    notifyListeners();
    onSessionExpired?.call();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _deleteStoredToken() async {
    // The macOS plugin probes synchronizable variants when deleting. On an
    // ad-hoc build, deleting an absent key can return a missing-entitlement error.
    // Read the configured key first so logout/reset/Guest cleanup is idempotent.
    if (await _storage.read(key: tokenStorageKey) != null) {
      await _storage.delete(key: tokenStorageKey);
    }
    if (await _storage.read(key: _refreshStorageKey) != null) {
      await _storage.delete(key: _refreshStorageKey);
    }
  }

  Future<AuthStatus> restoreSession() async {
    final savedMode = await localStorage.sessionMode();
    if (savedMode == 'guest') {
      userId = null;
      await _clearCredentials();
      status = AuthStatus.guest;
      notifyListeners();
      return status;
    }
    token = _initialAccessToken = await _storage.read(key: tokenStorageKey);
    _refreshToken = await _storage.read(key: _refreshStorageKey);
    if (token != null) {
      try {
        final me = Map<String, dynamic>.from(
          (await dio.get('/api/auth/me')).data,
        );
        needsProfile = me['needsProfile'] == true;
        needsEmailVerification = me['needsEmailVerification'] == true;
        verificationRequired = me['verificationRequired'] == true;
        email = me['email']?.toString();
        userId = me['id']?.toString();
        status = AuthStatus.authenticated;
        await localStorage.saveSessionMode('authenticated');
        notifyListeners();
        return status;
      } on DioException catch (e) {
        if (e.response?.statusCode != 401) {
          needsProfile = e.response?.statusCode == 404;
          error = needsProfile ? null : message(e);
          status = AuthStatus.authenticated;
          notifyListeners();
          return status;
        }
        userId = null;
        await _clearCredentials();
        await localStorage.clearSessionMode();
      }
    }
    status = await localStorage.sessionMode() == 'guest'
        ? AuthStatus.guest
        : AuthStatus.unauthenticated;
    notifyListeners();
    return status;
  }

  Future<void> continueAsGuest() async {
    userId = null;
    needsProfile = false;
    needsEmailVerification = false;
    email = null;
    await _clearCredentials(revoke: true);
    await localStorage.saveSessionMode('guest');
    status = AuthStatus.guest;
    error = null;
    notifyListeners();
  }

  Future<AuthResponse?> auth(
    String path,
    String username,
    String password, {
    String? email,
  }) async {
    if (submitting) return null;
    submitting = true;
    error = null;
    fieldErrors = {};
    notifyListeners();
    try {
      final r = await dio.post(
        '/api/auth/' + path,
        data: {
          'username': username.trim(),
          'password': password,
          if (path == 'register') 'email': email?.trim(),
        },
      );
      final data = AuthResponse.fromJson(Map<String, dynamic>.from(r.data));
      await _saveSignIn(data);
      notifyListeners();
      return data;
    } catch (e) {
      error = message(e);
      if (e is DioException) {
        if (path == 'register' && e.response?.statusCode == 409) {
          fieldErrors[error!.startsWith('Email') ? 'email' : 'username'] =
              error!;
        }
        final body = e.response?.data;
        if (body is Map && body['errors'] is Map) {
          for (final key in (body['errors'] as Map).keys) {
            final field = key.toString().toLowerCase();
            fieldErrors[field] = switch (field) {
              'username' => 'Dùng 3–24 chữ Latin, số hoặc dấu gạch dưới',
              'email' => 'Nhập email hợp lệ',
              'password' => 'Mật khẩu cần từ 8 đến 128 ký tự',
              _ => 'Thông tin chưa hợp lệ',
            };
          }
        }
      }
      notifyListeners();
      return null;
    } finally {
      submitting = false;
      notifyListeners();
    }
  }

  void _requireGoogleTransport() {
    final uri = Uri.parse(apiBaseUrl);
    final localDebug =
        kDebugMode &&
        ['localhost', '127.0.0.1', '10.0.2.2', '::1'].contains(uri.host);
    if (uri.scheme != 'https' && !localDebug) {
      throw StateError(
        'Google Sign-In yêu cầu backend HTTPS (HTTP chỉ dành cho localhost debug).',
      );
    }
  }

  Future<AuthResponse?> googleSignIn() async {
    if (submitting) return null;
    submitting = true;
    error = null;
    fieldErrors = {};
    notifyListeners();
    try {
      _requireGoogleTransport();
      final idToken = await GoogleAuthService.instance.idToken();
      if (idToken == null) return null;
      final response = await dio.post(
        '/api/auth/google',
        data: {'idToken': idToken},
      );
      final data = AuthResponse.fromJson(
        Map<String, dynamic>.from(response.data),
      );
      await _saveSignIn(data);
      return data;
    } catch (e) {
      error = e is StateError ? e.message.toString() : message(e);
      return null;
    } finally {
      submitting = false;
      notifyListeners();
    }
  }

  Future<bool> linkGoogle(String password) async {
    if (!isAuthenticated || submitting) return false;
    submitting = true;
    error = null;
    notifyListeners();
    final owner = sessionOwner;
    try {
      _requireGoogleTransport();
      final idToken = await GoogleAuthService.instance.idToken();
      if (idToken == null || sessionOwner != owner) return false;
      await dio.post(
        '/api/auth/google/link',
        data: {'idToken': idToken, 'currentPassword': password},
      );
      await logout();
      return true;
    } catch (e) {
      error = e is StateError ? e.message.toString() : securityMessage(e);
      return false;
    } finally {
      submitting = false;
      notifyListeners();
    }
  }

  Future<bool> securityAction(String path, Map<String, dynamic> data) async {
    error = null;
    try {
      await dio.post('/api/auth/$path', data: data);
      return true;
    } catch (e) {
      error = securityMessage(e);
      notifyListeners();
      return false;
    }
  }

  String securityMessage(Object e) {
    if (e is DioException && e.response?.data is Map) {
      final body = e.response!.data as Map;
      if (body['detail'] is String) return body['detail'] as String;
      if (body['errors'] is Map)
        return 'Kiểm tra mã OTP, mật khẩu và xác nhận mật khẩu.';
    }
    return message(e);
  }

  Future<void> logout() async {
    await _clearCredentials(revoke: true);
    await GoogleAuthService.instance.signOut();
    needsProfile = false;
    needsEmailVerification = false;
    email = null;
    userId = null;
    await localStorage.clearSessionMode();
    status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  String message(Object e) {
    if (e is DioException) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout)
        return 'Không thể kết nối tới máy chủ.';
      if (e.response?.statusCode == 400) {
        return 'Thông tin chưa hợp lệ. Kiểm tra tên tài khoản, email và mật khẩu.';
      }
      if (e.response?.statusCode == 401) {
        if (_isSessionRequest(e.requestOptions.path)) {
          return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
        }
        return 'Tên tài khoản hoặc mật khẩu không đúng.';
      }
      if (e.response?.statusCode == 429) {
        return 'Bạn thao tác quá nhanh. Vui lòng thử lại sau.';
      }
      if ((e.response?.statusCode ?? 0) >= 500) {
        return 'Máy chủ đang gặp sự cố. Vui lòng thử lại sau.';
      }
      final d = e.response?.data;
      if (d is Map)
        return (d['detail'] ?? d['title'] ?? 'Yêu cầu thất bại.').toString();
    }
    return 'Đã có lỗi xảy ra.';
  }
}
