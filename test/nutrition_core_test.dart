import 'package:bodylog/ai_service.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/nutrition_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BodyData v3 migrates cleanly and v4 round-trips goals & activity', () {
    const legacyV3 = '''
{
  "version": 3,
  "keepSamples": [],
  "healthSamples": [],
  "heightCm": 175,
  "goalKg": 70,
  "unit": "kg",
  "isMale": true,
  "birthYear": 1995,
  "records": []
}
''';
    final migrated = BodyData.decode(legacyV3);
    expect(migrated.bodyMode, isNull);
    expect(migrated.activityLevel, isNull);
    expect(migrated.specialCondition, SpecialCondition.none);

    final updated = migrated.copyWith(
      bodyMode: BodyGoalMode.muscleGain,
      activityLevel: ActivityLevel.moderate,
      specialCondition: SpecialCondition.medical,
    );
    final decoded = BodyData.decode(updated.encode());
    expect(decoded.bodyMode, BodyGoalMode.muscleGain);
    expect(decoded.activityLevel, ActivityLevel.moderate);
    expect(decoded.specialCondition, SpecialCondition.medical);
  });

  test('calculateNutritionTargets handles normal profile and restrictions', () {
    final now = DateTime(2026, 12, 24);
    final adult = BodyData(
      height: 175,
      goal: 70,
      isMale: true,
      birthYear: 1996,
      bodyMode: BodyGoalMode.fatLoss,
      activityLevel: ActivityLevel.light,
      records: [
        Measurement(id: 'r1', time: now, kg: 75),
      ],
    );
    final targets = calculateNutritionTargets(data: adult, now: now)!;
    expect(targets.bmrKcal, calculateMifflinBmr(
      weightKg: 75,
      heightCm: 175,
      age: 30,
      isMale: true,
    ));
    expect(targets.suitable, isTrue);
    expect(targets.calorie.low, lessThan(targets.tdeeKcal));
    expect(targets.protein.low, closeTo(75 * 1.6, 1));

    final minor = adult.copyWith(
      birthYear: 2012,
      specialCondition: SpecialCondition.pregnant,
    );
    final restricted = calculateNutritionTargets(data: minor, now: now)!;
    expect(restricted.suitable, isFalse);
    expect(restricted.restrictions.length, 2);
  });

  test('summarizeFoodDay keeps missing nutrients null instead of zero', () {
    final emptyDay = FoodDayLog(
      date: '2026-12-24',
      entries: const [
        FoodEntry(id: 'e1', name: '未知小吃', meal: MealType.snack),
      ],
    );
    final emptySum = summarizeFoodDay(emptyDay);
    expect(emptySum.totalKcal, isNull);
    expect(emptySum.protein, isNull);
    expect(emptySum.fiber, isNull);
    expect(emptySum.missingKcalCount, 1);

    final mixedDay = FoodDayLog(
      date: '2026-12-24',
      entries: const [
        FoodEntry(id: 'e1', name: '鸡蛋', meal: MealType.breakfast, kcal: 78, protein: 6.3),
        FoodEntry(id: 'e2', name: '无标餐品', meal: MealType.lunch),
      ],
      mealOverrides: const {MealType.lunch: 500},
    );
    final mixedSum = summarizeFoodDay(mixedDay);
    expect(mixedSum.totalKcal, 578);
    expect(mixedSum.protein, closeTo(6.3, 0.01));
    expect(mixedSum.carbs, isNull);
    expect(mixedSum.fat, isNull);
  });

  test('calculateTrendCalibration gates on 4 weigh-ins over 14 days and clamps', () {
    final end = DateTime(2026, 12, 24);
    final tooFew = BodyData(
      height: 170,
      goal: 65,
      isMale: true,
      birthYear: 1995,
      records: [
        Measurement(id: '1', time: DateTime(2026, 12, 20), kg: 70),
        Measurement(id: '2', time: DateTime(2026, 12, 22), kg: 69.8),
      ],
    );
    expect(
      calculateTrendCalibration(
        data: tooFew,
        foodData: FoodData(),
        referenceDate: end,
      ).ready,
      isFalse,
    );

    final body = BodyData(
      height: 170,
      goal: 65,
      isMale: true,
      birthYear: 1995,
      activityLevel: ActivityLevel.light,
      records: [
        Measurement(id: '1', time: DateTime(2026, 12, 1), kg: 72.0),
        Measurement(id: '2', time: DateTime(2026, 12, 8), kg: 71.5),
        Measurement(id: '3', time: DateTime(2026, 12, 15), kg: 71.0),
        Measurement(id: '4', time: DateTime(2026, 12, 22), kg: 70.5),
      ],
    );
    final food = FoodData(
      days: {
        '2026-12-05': FoodDayLog(
          date: '2026-12-05',
          entries: const [
            FoodEntry(id: 'f1', name: 'A', meal: MealType.lunch, kcal: 1800),
          ],
        ),
        '2026-12-12': FoodDayLog(
          date: '2026-12-12',
          entries: const [
            FoodEntry(id: 'f2', name: 'B', meal: MealType.lunch, kcal: 1800),
          ],
        ),
      },
    );
    final cal = calculateTrendCalibration(
      data: body,
      foodData: food,
      referenceDate: end,
    );
    expect(cal.ready, isTrue);
    expect(cal.weeklyKg, closeTo(-0.5, 0.05));
    expect(cal.averageIntake, 1800);
    expect(cal.inferredExpenditure, greaterThan(2200));
    expect(cal.adjustment, inInclusiveRange(-400, 400));
  });

  test('AiFoodDraft parses fenced JSON and preserves nulls', () {
    const raw = '''
```json
{
  "items": [
    {"name": "Beef noodles", "amount": 1, "unit": "bowl", "kcal": 520, "protein": 24, "carbs": 62, "fat": 16, "fiber": null, "sodium": null, "confidence": "medium", "note": "Check broth"}
  ],
  "notes": "Portion estimated conservatively."
}
```
''';
    final draft = AiFoodDraft.fromModelText(raw, meal: MealType.dinner);
    expect(draft.items.length, 1);
    expect(draft.items.first.meal, MealType.dinner);
    expect(draft.items.first.kcal, 520);
    expect(draft.items.first.fiber, isNull);
    expect(draft.items.first.sodium, isNull);
    expect(draft.items.first.fromAi, isTrue);
    expect(draft.notes, 'Portion estimated conservatively.');
  });

  test('buildBodyChatContext injects goals, weigh state, and food summary', () {
    final now = DateTime(2026, 12, 24);
    final data = BodyData(
      height: 175,
      goal: 70,
      isMale: true,
      birthYear: 1996,
      bodyMode: BodyGoalMode.fatLoss,
      activityLevel: ActivityLevel.moderate,
      records: [
        Measurement(
          id: 'r1',
          time: now,
          kg: 74,
          extras: const {kWeighStateExtraKey: '空腹'},
        ),
      ],
    );
    final food = FoodData(
      days: {
        dateLabel(now): FoodDayLog(
          date: dateLabel(now),
          entries: const [
            FoodEntry(
              id: 'f1',
              name: 'Lunch',
              meal: MealType.lunch,
              kcal: 1650,
              protein: 110,
            ),
          ],
        ),
      },
    );
    final payload = buildBodyChatContext(
      data: data,
      foodData: food,
      rangeDays: 30,
      english: true,
      now: now,
    );
    expect(payload.userPrompt, contains('Goal mode: fatLoss'));
    expect(payload.userPrompt, contains('state: 空腹'));
    expect(payload.userPrompt, contains('avg intake 1650 kcal/day'));
    expect(payload.userPrompt, contains('avg protein 110 g/day'));
  });

  test('collectFoodSeries excludes unlogged days and aggregateFoodBuckets handles 7/30/90/365', () {
    final end = DateTime(2026, 12, 24);
    final food = FoodData(
      days: {
        '2026-12-20': FoodDayLog(
          date: '2026-12-20',
          entries: const [
            FoodEntry(id: '1', name: 'A', meal: MealType.lunch, kcal: 1800, protein: 120),
          ],
        ),
        '2026-12-22': FoodDayLog(
          date: '2026-12-22',
          entries: const [
            FoodEntry(id: '2', name: 'B', meal: MealType.lunch, kcal: 2400, protein: 90),
          ],
        ),
        // Missing 2026-12-21, 2026-12-23, 2026-12-24 must not count as 0.
      },
    );
    const band = NutrientBand(1700, 2000);
    final start7 = DateTime(2026, 12, 18);
    final stats = collectFoodSeries(
      foodData: food,
      start: start7,
      end: end,
      calorieTarget: band,
    );
    expect(stats.loggedDays, 2);
    expect(stats.totalDays, 7);
    expect(stats.avgKcal, 2100);
    expect(stats.avgProtein, 105);
    expect(stats.idealDays, 1);
    expect(stats.targetHitPercent, 50);

    final dailyBuckets = aggregateFoodBuckets(
      daily: stats.daily,
      start: start7,
      end: end,
      rangeDays: 7,
      english: false,
      calorieTarget: band,
    );
    expect(dailyBuckets.length, 7);
    expect(dailyBuckets.where((b) => b.loggedDays > 0).length, 2);

    final start90 = DateTime(2026, 9, 26);
    final weeklyBuckets = aggregateFoodBuckets(
      daily: stats.daily,
      start: start90,
      end: end,
      rangeDays: 90,
      english: false,
      calorieTarget: band,
    );
    expect(weeklyBuckets.length, 13);

    final start365 = DateTime(2025, 12, 25);
    final monthlyEn = aggregateFoodBuckets(
      daily: stats.daily,
      start: start365,
      end: end,
      rangeDays: 365,
      english: true,
      calorieTarget: band,
    );
    expect(monthlyEn.length, 13);
    expect(monthlyEn.last.shortLabel, 'Dec');
  });

  test('buildDemoFoodData creates realistic multi-day logs with skipped days', () {
    final now = DateTime(2026, 12, 24);
    final demo = buildDemoFoodData(now: now);
    expect(demo.days.length, 41); // 45 days minus 4 intentionally skipped days
    expect(demo.favorites.length, greaterThanOrEqualTo(2));
    final stats = collectFoodSeries(
      foodData: demo,
      start: DateTime(2026, 11, 10),
      end: now,
    );
    expect(stats.loggedDays, 41);
    expect(stats.avgKcal, inInclusiveRange(1500, 2300));
  });
}
