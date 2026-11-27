import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/utils/device_time_zone.dart';
import '../models/premium/premium_models.dart';
import 'auth_provider.dart';

enum CalendarPeriod { day, week, month }

/// Client for /api/premium/* (PremiumPlanningController). Every call is
/// authorised server-side; this provider never infers Premium access itself.
class PremiumProvider extends ChangeNotifier {
  PremiumProvider(this.api);
  final AuthProvider api;
  String? _owner;
  int _calendarRequest = 0, _checkInsRequest = 0, _reminderRequest = 0;

  Future<bool>? _coachRequest;
  CoachSchedule? coachSchedule;
  String? coachError;

  String? get _requestOwner =>
      api.isAuthenticated && api.sessionOwner == _owner ? _owner : null;
  bool _owns(String owner) => _requestOwner == owner;
  Options _asOwner(String owner) => Options(
    headers: {'Authorization': 'Bearer ${_owns(owner) ? api.token : owner}'},
  );

  List<PremiumCheckIn> checkIns = [];
  bool checkInsLoaded = false;
  CheckInReminder? reminder;
  PremiumCalendar? calendar;
  CalendarPeriod period = CalendarPeriod.week;
  DateTime anchor = DateTime.now();
  TrainingProposal? proposal;
  NutritionGuidance? nutrition;

  bool loadingCalendar = false, loadingCheckIns = false, submitting = false;
  String? calendarError, checkInError, reminderError, error;

  void syncAccount() {
    final owner = api.isAuthenticated ? api.sessionOwner : null;
    if (_owner == owner) return;
    _owner = owner;
    checkIns = [];
    checkInsLoaded = false;
    reminder = null;
    calendar = null;
    _coachRequest = null;
    coachSchedule = null;
    coachError = null;
    resumableStatus = null;
    proposal = null;
    nutrition = null;
    calendarError = checkInError = reminderError = error = null;
    loadingCalendar = loadingCheckIns = submitting = false;
    period = CalendarPeriod.week;
    anchor = DateTime.now();
  }

  /// Forms call this on entry so an earlier screen's error is not shown.
  void clearError() => error = null;

  String message(Object e) {
    if (e is DioException) {
      final body = e.response?.data;
      if (body is Map && body['detail'] is String)
        return body['detail'] as String;
      if (e.response?.statusCode == 403)
        return 'Tính năng cần quyền Premium đang có hiệu lực.';
      if (e.response?.statusCode == 409)
        return 'Dữ liệu đã thay đổi. Hãy làm mới và thử lại.';
    }
    return api.message(e);
  }

  /// GET /training/proposals/resumable → None | Stale | Available.
  String? resumableStatus;
  Future<String?> loadResumable() async {
    final owner = _requestOwner;
    if (owner == null) return null;
    try {
      final r = await api.dio.get(
        '/api/premium/training/proposals/resumable',
        options: _asOwner(owner),
      );
      if (!_owns(owner)) return null;
      final body = Map<String, dynamic>.from(r.data);
      resumableStatus = body['status']?.toString();
      if (resumableStatus == 'Available' && body['proposal'] is Map) {
        proposal = TrainingProposal.fromJson(
          Map<String, dynamic>.from(body['proposal']),
        );
      }
      return resumableStatus;
    } catch (_) {
      return null;
    } finally {
      if (_owns(owner)) notifyListeners();
    }
  }

  /// The latest check-in of the current local week (backend weekStart = Monday).
  PremiumCheckIn? get thisWeekCheckIn {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    for (final item in checkIns) {
      final start = item.weekStart;
      if (start != null &&
          start.year == monday.year &&
          start.month == monday.month &&
          start.day == monday.day)
        return item;
    }
    return null;
  }

  PremiumCheckIn? get latestCheckIn => checkIns.isEmpty ? null : checkIns.first;

  Future<bool> loadCheckIns() async {
    final owner = _requestOwner;
    if (owner == null) return false;
    final request = ++_checkInsRequest;
    bool isCurrent() => _owns(owner) && request == _checkInsRequest;
    loadingCheckIns = true;
    checkInError = null;
    notifyListeners();
    try {
      final r = await api.dio.get(
        '/api/premium/check-ins',
        options: _asOwner(owner),
      );
      if (!isCurrent()) return false;
      checkIns = (r.data as List)
          .map((e) => PremiumCheckIn.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      checkInsLoaded = true;
      return true;
    } catch (e) {
      if (isCurrent()) checkInError = message(e);
      return false;
    } finally {
      if (isCurrent()) {
        loadingCheckIns = false;
        notifyListeners();
      }
    }
  }

  Future<PremiumCheckIn?> submitCheckIn(Map<String, dynamic> fields) async {
    final owner = _requestOwner;
    if (submitting || owner == null) return null;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final timeZone = await deviceTimeZoneId();
      if (!_owns(owner)) return null;
      final r = await api.dio.post(
        '/api/premium/check-ins',
        options: _asOwner(owner),
        data: {
          ...fields,
          'timeZoneId': timeZone,
          'consentVersion': checkInConsentVersion,
        },
      );
      if (!_owns(owner)) return null;
      final created = PremiumCheckIn.fromJson(
        Map<String, dynamic>.from(r.data),
      );
      _checkInsRequest++;
      loadingCheckIns = false;
      checkInError = null;
      checkIns = [created, ...checkIns.where((item) => item.id != created.id)];
      checkInsLoaded = true;
      return created;
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return null;
    } finally {
      if (_owns(owner)) {
        submitting = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadReminder() async {
    final owner = _requestOwner;
    if (owner == null) return;
    final request = ++_reminderRequest;
    bool isCurrent() => _owns(owner) && request == _reminderRequest;
    reminderError = null;
    notifyListeners();
    try {
      final r = await api.dio.get(
        '/api/premium/check-ins/reminder',
        options: _asOwner(owner),
      );
      if (isCurrent())
        reminder = CheckInReminder.fromJson(Map<String, dynamic>.from(r.data));
    } catch (e) {
      if (isCurrent()) reminderError = message(e);
    } finally {
      if (isCurrent()) notifyListeners();
    }
  }

  Future<bool> saveReminder({
    required bool enabled,
    String? dayOfWeek,
    String? localTime,
  }) async {
    final owner = _requestOwner;
    if (owner == null) return false;
    error = null;
    try {
      final timeZone = enabled ? await deviceTimeZoneId() : null;
      if (!_owns(owner)) return false;
      final r = await api.dio.put(
        '/api/premium/check-ins/reminder',
        options: _asOwner(owner),
        data: {
          'enabled': enabled,
          if (enabled) 'dayOfWeek': dayOfWeek,
          if (enabled) 'localTime': localTime,
          if (enabled) 'timeZoneId': timeZone,
        },
      );
      if (!_owns(owner)) return false;
      _reminderRequest++;
      reminderError = null;
      reminder = CheckInReminder.fromJson(Map<String, dynamic>.from(r.data));
      return true;
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return false;
    } finally {
      if (_owns(owner)) notifyListeners();
    }
  }

  Future<bool> loadCoachSchedule({bool refreshAfterChange = false}) async {
    final owner = _requestOwner;
    if (owner == null) return false;
    final pending = _coachRequest;
    if (pending != null) {
      final loaded = await pending;
      if (!refreshAfterChange) return loaded;
      if (!_owns(owner)) return false;
    }
    final request = _fetchCoachSchedule(owner);
    _coachRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_coachRequest, request)) _coachRequest = null;
    }
  }

  Future<bool> _fetchCoachSchedule(String owner) async {
    try {
      final zone = await deviceTimeZoneId();
      if (!_owns(owner)) return false;
      final response = await api.dio.get(
        '/api/premium/calendar/coach-today',
        options: _asOwner(owner),
        queryParameters: {'timeZoneId': zone},
      );
      if (!_owns(owner)) return false;
      coachSchedule = CoachSchedule.fromJson(
        Map<String, dynamic>.from(response.data),
      );
      coachError = null;
      return true;
    } catch (e) {
      if (_owns(owner)) {
        coachSchedule = null;
        coachError = message(e);
      }
      return false;
    } finally {
      if (_owns(owner)) notifyListeners();
    }
  }

  Future<bool> loadCalendar({CalendarPeriod? period, DateTime? date}) async {
    final owner = _requestOwner;
    if (owner == null) return false;
    final requestedPeriod = period ?? this.period;
    final requestedDate = date ?? anchor;
    final request = ++_calendarRequest;
    bool isCurrent() => _owns(owner) && request == _calendarRequest;
    if (requestedPeriod != this.period ||
        isoDate(requestedDate) != isoDate(anchor)) {
      calendar = null;
    }
    this.period = requestedPeriod;
    anchor = requestedDate;
    loadingCalendar = true;
    calendarError = null;
    notifyListeners();
    try {
      final timeZone = await deviceTimeZoneId();
      if (!isCurrent()) return false;
      final r = await api.dio.get(
        '/api/premium/calendar',
        options: _asOwner(owner),
        queryParameters: {
          'timeZoneId': timeZone,
          'period': switch (requestedPeriod) {
            CalendarPeriod.day => 'Day',
            CalendarPeriod.week => 'Week',
            CalendarPeriod.month => 'Month',
          },
          'date': isoDate(requestedDate),
        },
      );
      if (!isCurrent()) return false;
      calendar = PremiumCalendar.fromJson(Map<String, dynamic>.from(r.data));
      return true;
    } catch (e) {
      if (isCurrent()) calendarError = message(e);
      return false;
    } finally {
      if (isCurrent()) {
        loadingCalendar = false;
        notifyListeners();
      }
    }
  }

  Future<bool> reschedule(String scheduleDayId, DateTime target) async {
    final owner = _requestOwner;
    if (submitting || owner == null) return false;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      await api.dio.post(
        '/api/premium/calendar/days/$scheduleDayId/reschedule',
        options: _asOwner(owner),
        data: {'localDate': isoDate(target)},
      );
      if (!_owns(owner)) return false;
      await loadCalendar();
      await loadCoachSchedule(refreshAfterChange: true);
      return _owns(owner);
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return false;
    } finally {
      if (_owns(owner)) {
        submitting = false;
        notifyListeners();
      }
    }
  }

  Future<TrainingProposal?> createProposal({
    required int preferredMinutes,
    List<String>? availableWeekdays,
    String? goal,
    required bool consent,
  }) async {
    final owner = _requestOwner;
    if (submitting || owner == null) return null;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final timeZone = await deviceTimeZoneId();
      if (!_owns(owner)) return null;
      final r = await api.dio.post(
        '/api/premium/training/proposals',
        options: _asOwner(owner),
        data: {
          'timeZoneId': timeZone,
          // Without consent the backend answers InsufficientData(trainingConsent).
          'consentVersion': consent ? trainingConsentVersion : 'not-given',
          'preferredMinutes': preferredMinutes,
          if (availableWeekdays != null && availableWeekdays.isNotEmpty)
            'availableWeekdays': availableWeekdays,
          if (goal != null) 'goal': goal,
        },
      );
      if (!_owns(owner)) return null;
      return proposal = TrainingProposal.fromJson(
        Map<String, dynamic>.from(r.data),
      );
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return null;
    } finally {
      if (_owns(owner)) {
        submitting = false;
        notifyListeners();
      }
    }
  }

  /// decision: Accept | Reject | Defer.
  Future<TrainingProposal?> decide(String id, String decision) async {
    final owner = _requestOwner;
    if (submitting || owner == null) return null;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final r = await api.dio.post(
        '/api/premium/training/proposals/$id/decision',
        options: _asOwner(owner),
        data: {'decision': decision},
      );
      if (!_owns(owner)) return null;
      final result = TrainingProposal.fromJson(
        Map<String, dynamic>.from(r.data),
      );
      proposal = result;
      if (result.state == 'Accepted') {
        await loadCoachSchedule(refreshAfterChange: true);
        await loadCalendar(date: coachSchedule?.startsOn ?? DateTime.now());
      }
      return _owns(owner) ? result : null;
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return null;
    } finally {
      if (_owns(owner)) {
        submitting = false;
        notifyListeners();
      }
    }
  }

  Future<NutritionGuidance?> requestNutrition(
    Map<String, dynamic> fields,
  ) async {
    final owner = _requestOwner;
    if (submitting || owner == null) return null;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final timeZone = await deviceTimeZoneId();
      if (!_owns(owner)) return null;
      final r = await api.dio.post(
        '/api/premium/nutrition/guidance',
        options: _asOwner(owner),
        data: {...fields, 'timeZoneId': timeZone},
      );
      if (!_owns(owner)) return null;
      return nutrition = NutritionGuidance.fromJson(
        Map<String, dynamic>.from(r.data),
      );
    } catch (e) {
      if (_owns(owner)) error = message(e);
      return null;
    } finally {
      if (_owns(owner)) {
        submitting = false;
        notifyListeners();
      }
    }
  }
}
