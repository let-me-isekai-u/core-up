// Typed view of SurveyReadinessResponse / SurveyStep<T> in
// src/CoreUp.Infrastructure/Premium/SurveyContracts.cs (2026-11-27).
// The server owns every readiness decision; the client only renders it.

List<String> _strings(Object? v) =>
    v is List ? v.map((e) => e.toString()).toList() : const [];
Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : const {};
double? _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
int? _int(Object? v) =>
    v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

class SurveySectionState {
  SurveySectionState.fromJson(Map<String, dynamic> j)
    : status = j['status']?.toString() ?? 'NotApplicable',
      missingFields = _strings(j['missingFields']),
      needsConsent = j['needsConsent'] == true,
      nextAction = j['nextAction']?.toString() ?? 'None',
      warnings = _strings(j['warnings']);
  final String status, nextAction;
  final List<String> missingFields, warnings;
  final bool needsConsent;
  bool get ready => status == 'Ready';
  bool get incomplete => status == 'Incomplete';
  bool get needsReview => status == 'NeedsReview';
  bool get skipped => status == 'OptionalSkipped';
  bool get applicable => status != 'NotApplicable';
}

/// One saved draft. `revision` must be echoed on the next PUT (409 otherwise).
class SurveyDraft {
  SurveyDraft.fromJson(Map<String, dynamic> j)
    : revision = j['revision']?.toString(),
      consent = j['consent']?.toString(),
      consentVersion = j['consentVersion']?.toString(),
      updatedAtUtc = DateTime.tryParse(j['updatedAtUtc']?.toString() ?? ''),
      inputs = _map(j['inputs']);
  final String? revision, consent, consentVersion;
  final DateTime? updatedAtUtc;
  final Map<String, dynamic> inputs;
  bool get granted => consent == 'Granted';
  bool get declined => consent == 'Declined';

  List<int?> get answers {
    final raw = inputs['answers'];
    final list = List<int?>.filled(7, null);
    if (raw is List) {
      for (var i = 0; i < raw.length && i < 7; i++) {
        list[i] = _int(raw[i]);
      }
    }
    return list;
  }

  List<String> get weekdays => _strings(inputs['availableWeekdays']);
  List<String> get avoidedFoods => _strings(inputs['avoidedFoods']);
  String? text(String key) => inputs[key]?.toString();
  int? integer(String key) => _int(inputs[key]);
  double? decimal(String key) => _num(inputs[key]);
}

class SurveyReadiness {
  SurveyReadiness.fromJson(Map<String, dynamic> j)
    : tier = j['tier']?.toString() ?? 'Free',
      surveyStatus = j['surveyStatus']?.toString() ?? '',
      surveyIncomplete = j['surveyIncomplete'] == true,
      nextAction = j['nextAction']?.toString() ?? 'None',
      standardWorkoutAvailable = j['standardWorkoutAvailable'] == true,
      trainingPlanReady = j['trainingPlanReady'] == true,
      nutritionReady = j['nutritionReady'] == true,
      reeReady = j['reeReady'] == true,
      needsConsent = j['needsConsent'] == true,
      scheduledPlanNeedsReview = j['scheduledPlanNeedsReview'] == true,
      missingSections = _strings(j['missingSections']),
      missingFields = _strings(j['missingFields']),
      assessment = SurveySectionState.fromJson(_map(j['assessment'])),
      training = SurveySectionState.fromJson(_map(j['training'])),
      nutrition = SurveySectionState.fromJson(_map(j['nutrition'])),
      foodBasketStatus = j['foodBasketStatus']?.toString(),
      reeMissingFields = _strings(j['reeMissingFields']),
      dateOfBirth = _map(j['existingMeasurements'])['dateOfBirth']?.toString(),
      heightCm = _num(_map(j['existingMeasurements'])['heightCm']),
      weightKg = _num(_map(j['existingMeasurements'])['weightKg']),
      assessmentDraft = j['assessmentDraft'] is Map
          ? SurveyDraft.fromJson(_map(j['assessmentDraft']))
          : null,
      trainingDraft = j['trainingDraft'] is Map
          ? SurveyDraft.fromJson(_map(j['trainingDraft']))
          : null,
      nutritionDraft = j['nutritionDraft'] is Map
          ? SurveyDraft.fromJson(_map(j['nutritionDraft']))
          : null;

  final String tier, surveyStatus, nextAction;
  final bool surveyIncomplete,
      standardWorkoutAvailable,
      trainingPlanReady,
      nutritionReady,
      reeReady;
  final bool needsConsent, scheduledPlanNeedsReview;
  final List<String> missingSections, missingFields, reeMissingFields;
  final SurveySectionState assessment, training, nutrition;
  final String? foodBasketStatus, dateOfBirth;
  final double? heightCm, weightKg;
  final SurveyDraft? assessmentDraft, trainingDraft, nutritionDraft;

  bool get premium => tier == 'Premium';

  /// Safety screening blocked the plan (assessment answer or reported pain).
  bool get safetyBlocked =>
      training.needsReview ||
      nutrition.status == 'NeedsReview' &&
          nutrition.nextAction == 'ReviewNutritionScreening';

  /// Survey sections the user can still act on, in display order.
  List<String> get actionableSections => [
    if (assessment.incomplete) 'assessment',
    if (premium && training.incomplete) 'training',
    if (premium && nutrition.incomplete) 'nutrition',
  ];
}

String readinessFieldLabel(String code) =>
    const {
      'confirmedAssessment': 'Bảng hỏi khả năng tập và mức tập',
      'trainingConsent': 'Đồng ý dùng dữ liệu cho lịch tập',
      'recentRecoveryCheckIn': 'Check-in phục hồi trong 14 ngày',
      'recovery': 'Mức hồi phục tuần này',
      'painOrLimitation': 'Đau hoặc hạn chế vận động',
      'preferredMinutes': 'Thời lượng mỗi buổi',
      'timeZoneId': 'Múi giờ thiết bị',
      'nutritionConsent': 'Đồng ý dùng dữ liệu dinh dưỡng',
      'screening': 'Câu hỏi sàng lọc dinh dưỡng',
      'ageYears': 'Tuổi (hoặc ngày sinh)',
      'currentHeightCm': 'Chiều cao hiện tại',
      'currentWeightKg': 'Cân nặng hiện tại',
      'equationBranch': 'Hệ số phương trình REE',
      'activityBeyondCore': 'Vận động ngoài giờ tập',
      'confirmCurrentMeasurements': 'Xác nhận số đo hiện tại',
    }[code] ??
    code;
