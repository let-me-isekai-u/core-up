// Fixtures below mirror the JSON shape of PremiumContracts.cs /
// NutritionGuidanceService.cs for parsing tests only; runtime always calls the API.
import 'package:core_up_mobile/core/utils/device_time_zone.dart';
import 'package:core_up_mobile/models/premium/premium_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'nutrition guidance keeps TDEE/target null and parses raw-edible basket',
    () {
      final result = NutritionGuidance.fromJson({
        'status': 'NeedsReviewedPolicy',
        'ruleVersion': 'nutrition-general-ree-v1',
        'goal': 'Maintain',
        'reeEstimateKcalPerDay': 1523.8,
        'tdeeEstimateKcalPerDay': null,
        'energyTargetKcalPerDay': null,
        'guidance': ['a'],
        'missingInputs': <String>[],
        'limits': ['b'],
        'sources': ['https://example.test/source'],
        'foodBasketStatus': 'Available',
        'foodBasket': {
          'mode': 'GeneralIllustrativeFoodBasket',
          'version': 'food-basket-v1',
          'dayNumber': 1,
          'illustrativeOnly': true,
          'disclaimer': 'd',
          'ingredients': [
            {
              'code': 'rice',
              'name': 'Gạo',
              'basis': 'Dry',
              'quantity': {'minGrams': 100, 'maxGrams': 150},
            },
            {
              'code': 'chicken',
              'name': 'Thịt gà',
              'basis': 'RawEdiblePortion',
              'quantity': null,
            },
          ],
          'meals': [
            {
              'slot': 'Breakfast',
              'description': 'x',
              'ingredientCodes': ['rice'],
            },
          ],
          'substitutions': [
            {
              'replaceIngredientCode': 'rice',
              'alternative': {
                'code': 'sweet-potato',
                'name': 'Khoai lang',
                'basis': 'RawEdiblePortion',
                'quantity': null,
              },
            },
          ],
          'guidance': <String>[],
          'sources': <String>[],
        },
      });
      expect(result.tdeeKcal, isNull);
      expect(result.energyTargetKcal, isNull);
      expect(result.reeKcal, closeTo(1523.8, .01));
      final basket = result.foodBasket!;
      expect(basket.ingredient('rice')!.minGrams, 100);
      expect(basket.ingredient('chicken')!.hasQuantity, isFalse);
      expect(basket.substitutions.single.alternative.code, 'sweet-potato');
    },
  );

  test('calendar parses DateOnly as local dates and finds today', () {
    final calendar = PremiumCalendar.fromJson({
      'timeZoneId': 'Asia/Ho_Chi_Minh',
      'today': '2026-11-27',
      'from': '2026-11-23',
      'through': '2026-11-29',
      'days': [
        {
          'localDate': '2026-11-27',
          'timeZoneId': 'Asia/Ho_Chi_Minh',
          'status': 'Workout',
          'scheduleDayId': 'd1',
          'workoutPlanId': 'p1',
          'actualCompletedSessions': 0,
        },
      ],
      'planned': 1,
      'scheduledCompleted': 0,
      'remaining': 1,
      'actualCompleted': 0,
      'scheduledSessionStreak': 0,
      'checkIns': <Object>[],
      'review': 'r',
    });
    expect(calendar.dayOf(DateTime(2026, 11, 27))!.status, 'Workout');
    expect(isoDate(calendar.from), '2026-11-23');
  });

  test('proposal without preview is not ready and labels missing inputs', () {
    final p = TrainingProposal.fromJson({
      'status': 'InsufficientData',
      'missingInputs': ['recentRecoveryCheckIn'],
      'warnings': <String>[],
    });
    expect(p.ready, isFalse);
    expect(missingInputLabel('recentRecoveryCheckIn'), contains('14 ngày'));
  });

  test('time zone fallback uses IANA names the backend accepts', () {
    expect(fallbackZoneForOffset(const Duration(hours: 7)), 'Asia/Ho_Chi_Minh');
    expect(fallbackZoneForOffset(const Duration(hours: -5)), 'Etc/GMT+5');
    expect(fallbackZoneForOffset(Duration.zero), 'UTC');
  });
}
