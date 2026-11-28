// Typed views of the Premium planning contracts in
// src/CoreUp.Application/PremiumContracts.cs and
// src/CoreUp.Infrastructure/Premium/{NutritionGuidanceService,IllustrativeFoodBasket}.cs.
// Enums arrive as strings (JsonStringEnumConverter); DateOnly as yyyy-MM-dd.

const checkInConsentVersion = 'health-check-in-v1';
const trainingConsentVersion = 'training-v1';
const nutritionConsentVersion = 'nutrition-v1';

/// Backend DayOfWeek names, Monday first for Vietnamese display.
const weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const weekdayShort = {
  'Monday': 'T2',
  'Tuesday': 'T3',
  'Wednesday': 'T4',
  'Thursday': 'T5',
  'Friday': 'T6',
  'Saturday': 'T7',
  'Sunday': 'CN',
};

String weekdayName(DateTime date) => weekdayNames[date.weekday - 1];

DateTime? _date(Object? value) {
  final text = value?.toString();
  if (text == null || text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  // DateOnly values carry no zone: keep them as local calendar dates.
  return text.length == 10
      ? DateTime(parsed.year, parsed.month, parsed.day)
      : parsed;
}

double? _num(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
int? _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
List<String> _strings(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : const [];
Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};
List<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

String isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class PremiumCheckIn {
  PremiumCheckIn.fromJson(Map<String, dynamic> j)
    : id = j['id'].toString(),
      recordedAtUtc = _date(j['recordedAtUtc']),
      localDate = _date(j['localDate']),
      weekStart = _date(j['weekStart']),
      weightKg = _num(j['weightKg']),
      waistCm = _num(j['waistCm']),
      bmi = _num(j['bmi']),
      sleepQuality = _int(j['sleepQuality']),
      fatigue = _int(j['fatigue']),
      rpe = _int(j['rpe']),
      recovery = j['recovery']?.toString(),
      painOrLimitation = j['painOrLimitation'] as bool?,
      availableWeekdays = _strings(j['availableWeekdays']),
      notes = j['notes']?.toString();
  final String id;
  final DateTime? recordedAtUtc, localDate, weekStart;
  final double? weightKg, waistCm, bmi;
  final int? sleepQuality, fatigue, rpe;
  final String? recovery, notes;
  final bool? painOrLimitation;
  final List<String> availableWeekdays;
}

class CheckInReminder {
  CheckInReminder.fromJson(Map<String, dynamic> j)
    : enabled = j['enabled'] == true,
      dayOfWeek = j['dayOfWeek']?.toString(),
      localTime = j['localTime']?.toString(),
      timeZoneId = j['timeZoneId']?.toString();
  final bool enabled;
  final String? dayOfWeek, localTime, timeZoneId;
}

class ProposalExercise {
  ProposalExercise.fromJson(Map<String, dynamic> j)
    : exerciseId = j['exerciseId'].toString(),
      slug = j['slug'].toString(),
      name = j['name'].toString(),
      order = _int(j['order']) ?? 0,
      sets = _int(j['sets']) ?? 0,
      reps = _int(j['reps']),
      durationSeconds = _int(j['durationSeconds']),
      restSeconds = _int(j['restSeconds']) ?? 0;
  final String exerciseId, slug, name;
  final int order, sets, restSeconds;
  final int? reps, durationSeconds;
  String get dose => durationSeconds != null
      ? '$sets hiệp × $durationSeconds giây'
      : '$sets hiệp × ${reps ?? 0} lần';
}

class ProposalDay {
  ProposalDay.fromJson(Map<String, dynamic> j)
    : localDate = _date(j['localDate'])!,
      kind = j['kind'].toString();
  final DateTime localDate;
  final String kind;
}

class TrainingPreview {
  TrainingPreview.fromJson(Map<String, dynamic> j)
    : timeZoneId = j['timeZoneId']?.toString() ?? '',
      level = j['level']?.toString() ?? 'Beginner',
      goal = j['goal']?.toString() ?? '',
      estimatedMinutes = _int(j['estimatedMinutes']) ?? 0,
      exercises = _maps(j['exercises']).map(ProposalExercise.fromJson).toList(),
      days = _maps(j['days']).map(ProposalDay.fromJson).toList(),
      recentValidSessions = _int(j['recentValidSessions']) ?? 0,
      reasons = _strings(j['reasons']),
      warnings = _strings(j['warnings']),
      evidenceReferences = _strings(j['evidenceReferences']),
      ruleVersion = j['ruleVersion']?.toString() ?? '';
  final String timeZoneId, level, goal, ruleVersion;
  final int estimatedMinutes, recentValidSessions;
  final List<ProposalExercise> exercises;
  final List<ProposalDay> days;
  final List<String> reasons, warnings, evidenceReferences;
}

class TrainingProposal {
  TrainingProposal.fromJson(Map<String, dynamic> j)
    : status = j['status']?.toString() ?? 'Unknown',
      id = j['id']?.toString(),
      state = j['state']?.toString(),
      workoutPlanId = j['workoutPlanId']?.toString(),
      createdAtUtc = _date(j['createdAtUtc']),
      decidedAtUtc = _date(j['decidedAtUtc']),
      preview = j['preview'] is Map
          ? TrainingPreview.fromJson(_map(j['preview']))
          : null,
      missingInputs = _strings(j['missingInputs']),
      warnings = _strings(j['warnings']);
  final String status;
  final String? id, state, workoutPlanId;
  final DateTime? createdAtUtc, decidedAtUtc;
  final TrainingPreview? preview;
  final List<String> missingInputs, warnings;
  bool get ready => status == 'Ready' && id != null && preview != null;
  bool get pending => state == 'Pending' || state == 'Deferred';
}

class CalendarDay {
  CalendarDay.fromJson(Map<String, dynamic> j)
    : localDate = _date(j['localDate'])!,
      timeZoneId = j['timeZoneId']?.toString() ?? '',
      status = j['status']?.toString() ?? 'Unplanned',
      scheduleDayId = j['scheduleDayId']?.toString(),
      workoutPlanId = j['workoutPlanId']?.toString(),
      completedSessionId = j['completedSessionId']?.toString(),
      rescheduledTo = _date(j['rescheduledTo']),
      actualCompletedSessions = _int(j['actualCompletedSessions']) ?? 0;
  final DateTime localDate;
  final String timeZoneId, status;
  final String? scheduleDayId, workoutPlanId, completedSessionId;
  final DateTime? rescheduledTo;
  final int actualCompletedSessions;
}

class CoachSchedule {
  CoachSchedule.fromJson(Map<String, dynamic> j)
    : status = j['status'].toString(),
      timeZoneId = j['timeZoneId'].toString(),
      today = _date(j['today'])!,
      startsOn = _date(j['startsOn']),
      endsOn = _date(j['endsOn']),
      planName = j['planName']?.toString(),
      day = j['day'] is Map ? CalendarDay.fromJson(_map(j['day'])) : null,
      extraWorkoutAllowed = j['extraWorkoutAllowed'] == true;

  final String status, timeZoneId;
  final DateTime today;
  final DateTime? startsOn, endsOn;
  final String? planName;
  final CalendarDay? day;
  final bool extraWorkoutAllowed;
}

class CalendarCheckInPoint {
  CalendarCheckInPoint.fromJson(Map<String, dynamic> j)
    : localDate = _date(j['localDate'])!,
      weightKg = _num(j['weightKg']),
      waistCm = _num(j['waistCm']);
  final DateTime localDate;
  final double? weightKg, waistCm;
}

class PremiumCalendar {
  PremiumCalendar.fromJson(Map<String, dynamic> j)
    : timeZoneId = j['timeZoneId']?.toString() ?? '',
      today = _date(j['today'])!,
      from = _date(j['from'])!,
      through = _date(j['through'])!,
      days = _maps(j['days']).map(CalendarDay.fromJson).toList(),
      planned = _int(j['planned']) ?? 0,
      scheduledCompleted = _int(j['scheduledCompleted']) ?? 0,
      remaining = _int(j['remaining']) ?? 0,
      actualCompleted = _int(j['actualCompleted']) ?? 0,
      scheduledSessionStreak = _int(j['scheduledSessionStreak']) ?? 0,
      checkIns = _maps(
        j['checkIns'],
      ).map(CalendarCheckInPoint.fromJson).toList(),
      review = j['review']?.toString() ?? '';
  final String timeZoneId, review;
  final DateTime today, from, through;
  final List<CalendarDay> days;
  final int planned,
      scheduledCompleted,
      remaining,
      actualCompleted,
      scheduledSessionStreak;
  final List<CalendarCheckInPoint> checkIns;

  CalendarDay? dayOf(DateTime date) {
    for (final day in days) {
      if (day.localDate.year == date.year &&
          day.localDate.month == date.month &&
          day.localDate.day == date.day)
        return day;
    }
    return null;
  }
}

class IllustrativeFood {
  IllustrativeFood.fromJson(Map<String, dynamic> j)
    : code = j['code'].toString(),
      name = j['name'].toString(),
      basis = j['basis']?.toString() ?? '',
      minGrams = _int(_map(j['quantity'])['minGrams']),
      maxGrams = _int(_map(j['quantity'])['maxGrams']);
  final String code, name, basis;
  final int? minGrams, maxGrams;
  bool get hasQuantity => minGrams != null && maxGrams != null;
}

class IllustrativeMeal {
  IllustrativeMeal.fromJson(Map<String, dynamic> j)
    : slot = j['slot'].toString(),
      description = j['description']?.toString() ?? '',
      ingredientCodes = _strings(j['ingredientCodes']);
  final String slot, description;
  final List<String> ingredientCodes;
}

class FoodSubstitution {
  FoodSubstitution.fromJson(Map<String, dynamic> j)
    : replaceIngredientCode = j['replaceIngredientCode'].toString(),
      alternative = IllustrativeFood.fromJson(_map(j['alternative']));
  final String replaceIngredientCode;
  final IllustrativeFood alternative;
}

class FoodBasket {
  FoodBasket.fromJson(Map<String, dynamic> j)
    : mode = j['mode']?.toString() ?? '',
      version = j['version']?.toString() ?? '',
      dayNumber = _int(j['dayNumber']) ?? 1,
      illustrativeOnly = j['illustrativeOnly'] != false,
      disclaimer = j['disclaimer']?.toString() ?? '',
      ingredients = _maps(
        j['ingredients'],
      ).map(IllustrativeFood.fromJson).toList(),
      meals = _maps(j['meals']).map(IllustrativeMeal.fromJson).toList(),
      substitutions = _maps(
        j['substitutions'],
      ).map(FoodSubstitution.fromJson).toList(),
      guidance = _strings(j['guidance']),
      sources = _strings(j['sources']);
  final String mode, version, disclaimer;
  final int dayNumber;
  final bool illustrativeOnly;
  final List<IllustrativeFood> ingredients;
  final List<IllustrativeMeal> meals;
  final List<FoodSubstitution> substitutions;
  final List<String> guidance, sources;

  IllustrativeFood? ingredient(String code) {
    for (final food in ingredients) {
      if (food.code == code) return food;
    }
    return null;
  }
}

class NutritionGuidance {
  NutritionGuidance.fromJson(Map<String, dynamic> j)
    : status = j['status']?.toString() ?? 'Unknown',
      ruleVersion = j['ruleVersion']?.toString() ?? '',
      goal = j['goal']?.toString(),
      reeKcal = _num(j['reeEstimateKcalPerDay']),
      tdeeKcal = _num(j['tdeeEstimateKcalPerDay']),
      energyTargetKcal = _num(j['energyTargetKcalPerDay']),
      guidance = _strings(j['guidance']),
      missingInputs = _strings(j['missingInputs']),
      limits = _strings(j['limits']),
      sources = _strings(j['sources']),
      foodBasketStatus = j['foodBasketStatus']?.toString(),
      foodBasket = j['foodBasket'] is Map
          ? FoodBasket.fromJson(_map(j['foodBasket']))
          : null;
  final String status, ruleVersion;
  final String? goal, foodBasketStatus;
  final double? reeKcal, tdeeKcal, energyTargetKcal;
  final List<String> guidance, missingInputs, limits, sources;
  final FoodBasket? foodBasket;
}

/// Vietnamese labels for backend `missingInputs` codes.
String missingInputLabel(String code) =>
    const {
      'nutritionConsent': 'Đồng ý dùng thông tin cho hướng dẫn dinh dưỡng',
      'screening': 'Câu hỏi sàng lọc sức khỏe',
      'ageYears': 'Tuổi (hoặc ngày sinh trong hồ sơ)',
      'currentHeightCm': 'Chiều cao hiện tại',
      'currentWeightKg': 'Cân nặng hiện tại',
      'equationBranch': 'Hệ số phương trình REE',
      'activityBeyondCore': 'Mức vận động ngoài giờ tập',
      'trainingConsent': 'Đồng ý dùng thông tin cho đề xuất giáo trình',
      'confirmedAssessment': 'Questionnaire và mức tập đã xác nhận',
      'recentRecoveryCheckIn':
          'Check-in phục hồi trong 14 ngày (có trả lời mức hồi phục và đau/hạn chế)',
    }[code] ??
    code;

class PremiumPaymentOffer {
  PremiumPaymentOffer.fromJson(Map<String, dynamic> j)
    : available = j['available'] == true,
      mode = j['mode']?.toString(),
      amount = _int(j['amount']),
      days = _int(j['entitlementDays']),
      order = j['openOrder'] is Map
          ? PremiumPaymentOrder.fromJson(_map(j['openOrder']))
          : null;

  final bool available;
  final String? mode;
  final int? amount, days;
  final PremiumPaymentOrder? order;
}

class PremiumPaymentOrder {
  PremiumPaymentOrder.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      status = j['status'] as String,
      amount = _int(j['amount'])!,
      expiresAt = _date(j['expiresAtUtc'])!,
      reference = j['transferReference']?.toString(),
      provider = j['provider'] as String?,
      qrPayload = j['qrPayload'] as String?,
      sandboxQrPath = j['sandboxQrPath']?.toString(),
      transfer = j['transfer'] is Map
          ? PremiumTransferInstructions.fromJson(_map(j['transfer']))
          : null;

  final String id, status;
  final int amount;
  final DateTime expiresAt;
  final String? reference, provider, qrPayload, sandboxQrPath;
  final PremiumTransferInstructions? transfer;
}

class PremiumTransferInstructions {
  PremiumTransferInstructions.fromJson(Map<String, dynamic> j)
    : bank = j['bank'] as String,
      account = j['account'] as String,
      accountName = j['accountName'] as String,
      qrPath = j['qrPath'] as String?;

  final String bank, account, accountName;
  final String? qrPath;
}
