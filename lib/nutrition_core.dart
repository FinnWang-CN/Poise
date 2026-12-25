import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'model.dart';

// Clean-room Dart implementation of nutrition targets, nullable macro tracking,
// and adaptive TDEE trend calibration inspired by KoaPeat/qingheng-mobile (MIT).

enum BodyGoalMode { fatLoss, weightLoss, muscleGain, weightGain }

extension BodyGoalModeInfo on BodyGoalMode {
  String get label => switch (this) {
    BodyGoalMode.fatLoss => '减脂',
    BodyGoalMode.weightLoss => '减重',
    BodyGoalMode.muscleGain => '增肌',
    BodyGoalMode.weightGain => '增重',
  };

  (double, double) get calorieFactor => switch (this) {
    BodyGoalMode.fatLoss => (0.8, 0.9),
    BodyGoalMode.weightLoss => (0.8, 0.9),
    BodyGoalMode.muscleGain => (1.05, 1.1),
    BodyGoalMode.weightGain => (1.1, 1.2),
  };

  (double, double) get proteinPerKg => switch (this) {
    BodyGoalMode.fatLoss => (1.6, 2.2),
    BodyGoalMode.weightLoss => (1.2, 1.6),
    BodyGoalMode.muscleGain => (1.6, 2.2),
    BodyGoalMode.weightGain => (1.2, 1.6),
  };

  (double, double) get fatRatio => switch (this) {
    BodyGoalMode.fatLoss => (0.25, 0.30),
    BodyGoalMode.weightLoss => (0.25, 0.30),
    BodyGoalMode.muscleGain => (0.25, 0.30),
    BodyGoalMode.weightGain => (0.25, 0.35),
  };

  static BodyGoalMode? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in BodyGoalMode.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

enum ActivityLevel { sedentary, light, moderate, high }

extension ActivityLevelInfo on ActivityLevel {
  String get label => switch (this) {
    ActivityLevel.sedentary => '久坐/很少运动',
    ActivityLevel.light => '轻度活动（每周1–3次）',
    ActivityLevel.moderate => '中度活动（每周3–5次）',
    ActivityLevel.high => '高活动（每周6–7次）',
  };

  String get shortLabel => switch (this) {
    ActivityLevel.sedentary => '久坐',
    ActivityLevel.light => '轻度',
    ActivityLevel.moderate => '中度',
    ActivityLevel.high => '高活动',
  };

  double get factor => switch (this) {
    ActivityLevel.sedentary => 1.2,
    ActivityLevel.light => 1.375,
    ActivityLevel.moderate => 1.55,
    ActivityLevel.high => 1.725,
  };

  static ActivityLevel? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in ActivityLevel.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

enum SpecialCondition { none, pregnant, lactating, medical }

extension SpecialConditionInfo on SpecialCondition {
  String get label => switch (this) {
    SpecialCondition.none => '无特殊情况',
    SpecialCondition.pregnant => '孕期',
    SpecialCondition.lactating => '哺乳期',
    SpecialCondition.medical => '特殊医疗情况',
  };

  String get shortLabel => switch (this) {
    SpecialCondition.none => '无',
    SpecialCondition.pregnant => '孕期',
    SpecialCondition.lactating => '哺乳期',
    SpecialCondition.medical => '医疗',
  };

  static SpecialCondition fromName(String? raw) {
    if (raw == null || raw.isEmpty) return SpecialCondition.none;
    for (final v in SpecialCondition.values) {
      if (v.name == raw) return v;
    }
    return SpecialCondition.none;
  }
}

enum WeighState { fasting, beforeBowel, afterBowel, postWorkout }

const String kWeighStateExtraKey = '称重状态';

extension WeighStateInfo on WeighState {
  String get label => switch (this) {
    WeighState.fasting => '空腹',
    WeighState.beforeBowel => '便前',
    WeighState.afterBowel => '便后',
    WeighState.postWorkout => '运动后',
  };

  static WeighState? fromLabel(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    for (final v in WeighState.values) {
      if (v.label == trimmed || v.name == trimmed) return v;
    }
    return null;
  }
}

enum MealType { breakfast, lunch, dinner, snack }

extension MealTypeInfo on MealType {
  String get label => switch (this) {
    MealType.breakfast => '早餐',
    MealType.lunch => '午餐',
    MealType.dinner => '晚餐',
    MealType.snack => '加餐',
  };

  static MealType fromName(String? raw) {
    for (final v in MealType.values) {
      if (v.name == raw) return v;
    }
    return MealType.lunch;
  }
}

enum NutrientStatus { severeLow, low, ideal, high, severeHigh }

extension NutrientStatusInfo on NutrientStatus {
  String get label => switch (this) {
    NutrientStatus.severeLow => '明显不足',
    NutrientStatus.low => '轻度不足',
    NutrientStatus.ideal => '合理摄入',
    NutrientStatus.high => '轻度超量',
    NutrientStatus.severeHigh => '明显超量',
  };
}

class NutrientBand {
  final double low;
  final double high;
  const NutrientBand(this.low, this.high);
}

class NutritionTargets {
  final BodyGoalMode mode;
  final ActivityLevel activityLevel;
  final int age;
  final int bmrKcal;
  final int tdeeKcal;
  final NutrientBand calorie;
  final NutrientBand protein;
  final NutrientBand carbs;
  final NutrientBand fat;
  final NutrientBand fiber;
  final NutrientBand sodium;
  final NutrientBand potassium;
  final NutrientBand calcium;
  final NutrientBand vitC;
  final List<String> restrictions;

  const NutritionTargets({
    required this.mode,
    required this.activityLevel,
    required this.age,
    required this.bmrKcal,
    required this.tdeeKcal,
    required this.calorie,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.sodium,
    required this.potassium,
    required this.calcium,
    required this.vitC,
    required this.restrictions,
  });

  bool get suitable => restrictions.isEmpty;
}

int calculateMifflinBmr({
  required double weightKg,
  required double heightCm,
  required int age,
  required bool isMale,
}) {
  final offset = isMale ? 5.0 : -161.0;
  return (10.0 * weightKg + 6.25 * heightCm - 5.0 * age + offset).round();
}

NutritionTargets? calculateNutritionTargets({
  required BodyData data,
  double? referenceWeightKg,
  DateTime? now,
}) {
  final age = data.ageAt(now ?? DateTime.now());
  final isMale = data.isMale;
  if (age == null || isMale == null) return null;

  final latest =
      referenceWeightKg ??
      () {
        final all = data.allRecords.toList()..sort(compareMeasurements);
        return all.isEmpty ? data.goal : all.last.kg;
      }();
  final weight = latest.clamp(20.0, 400.0).toDouble();
  final mode = data.bodyMode ?? BodyGoalMode.fatLoss;
  final level = data.activityLevel ?? ActivityLevel.light;
  final bmr = calculateMifflinBmr(
    weightKg: weight,
    heightCm: data.height,
    age: age,
    isMale: isMale,
  );
  final tdee = (bmr * level.factor).round();

  final calLow = (tdee * mode.calorieFactor.$1).round().toDouble();
  final calHigh = (tdee * mode.calorieFactor.$2).round().toDouble();
  final proLow = (weight * mode.proteinPerKg.$1).round().toDouble();
  final proHigh = (weight * mode.proteinPerKg.$2).round().toDouble();
  final fatLow = (calLow * mode.fatRatio.$1 / 9.0).round().toDouble();
  final fatHigh = (calHigh * mode.fatRatio.$2 / 9.0).round().toDouble();
  final carbLow = math.max(
    0.0,
    ((calLow - proHigh * 4.0 - fatHigh * 9.0) / 4.0).round().toDouble(),
  );
  final carbHigh = math.max(
    carbLow,
    ((calHigh - proLow * 4.0 - fatLow * 9.0) / 4.0).round().toDouble(),
  );

  final restrictions = <String>[];
  if (age < 18) {
    restrictions.add('未成年人不适用成人减脂/增肌目标，请由监护人与专业人员评估。');
  }
  switch (data.specialCondition) {
    case SpecialCondition.pregnant:
      restrictions.add('孕期不自动给出减重目标，请以产科或注册营养师建议为准。');
    case SpecialCondition.lactating:
      restrictions.add('哺乳期能量与营养需求不同，请以专业建议为准。');
    case SpecialCondition.medical:
      restrictions.add('存在特殊健康状况时，目标仅作记录参考，请遵循医生或营养师方案。');
    case SpecialCondition.none:
      break;
  }

  return NutritionTargets(
    mode: mode,
    activityLevel: level,
    age: age,
    bmrKcal: bmr,
    tdeeKcal: tdee,
    calorie: NutrientBand(calLow, calHigh),
    protein: NutrientBand(proLow, proHigh),
    carbs: NutrientBand(carbLow, carbHigh),
    fat: NutrientBand(fatLow, fatHigh),
    fiber: const NutrientBand(25, 35),
    sodium: const NutrientBand(0, 2000),
    potassium: isMale
        ? const NutrientBand(3000, 4000)
        : const NutrientBand(2600, 3600),
    calcium: const NutrientBand(800, 1200),
    vitC: isMale ? const NutrientBand(90, 140) : const NutrientBand(75, 120),
    restrictions: restrictions,
  );
}

NutrientStatus evaluateNutrientStatus(
  double value,
  NutrientBand band, {
  bool maximumOnly = false,
}) {
  final v = math.max(0.0, value);
  final high = math.max(band.low, band.high);
  if (maximumOnly) {
    if (v <= high) return NutrientStatus.ideal;
    if (v <= high * 1.2) return NutrientStatus.high;
    return NutrientStatus.severeHigh;
  }
  if (v < band.low * 0.6) return NutrientStatus.severeLow;
  if (v < band.low) return NutrientStatus.low;
  if (v <= high) return NutrientStatus.ideal;
  if (v <= high * 1.2) return NutrientStatus.high;
  return NutrientStatus.severeHigh;
}

class TrendCalibration {
  final bool ready;
  final int days;
  final int spanDays;
  final int intakeDays;
  final double? weeklyKg;
  final int? averageIntake;
  final int? observedDailyBalance;
  final int? inferredExpenditure;
  final int? expectedExpenditure;
  final int? adjustment;
  final String message;

  const TrendCalibration({
    required this.ready,
    required this.days,
    this.spanDays = 0,
    this.intakeDays = 0,
    this.weeklyKg,
    this.averageIntake,
    this.observedDailyBalance,
    this.inferredExpenditure,
    this.expectedExpenditure,
    this.adjustment,
    required this.message,
  });
}

TrendCalibration calculateTrendCalibration({
  required BodyData data,
  required FoodData foodData,
  DateTime? referenceDate,
}) {
  final end = dayOf(referenceDate ?? DateTime.now());
  final cutoff = DateTime(end.year, end.month, end.day - 27);
  final daily = data.daily(cutoff, end);
  if (daily.length < 4) {
    return TrendCalibration(
      ready: false,
      days: daily.length,
      message: '至少需要跨越 14 天的 4 次称重记录，才能进行趋势校准。',
    );
  }
  final firstDay = dayOf(daily.first.time);
  final lastDay = dayOf(daily.last.time);
  final spanDays = lastDay.difference(firstDay).inDays;
  if (spanDays < 13) {
    return TrendCalibration(
      ready: false,
      days: daily.length,
      spanDays: spanDays + 1,
      message: '至少需要跨越 14 天的 4 次称重记录，才能进行趋势校准。',
    );
  }

  final n = daily.length;
  double sx = 0, sy = 0, sxy = 0, sxx = 0;
  for (final r in daily) {
    final x = dayOf(r.time).difference(cutoff).inDays.toDouble();
    final y = r.kg;
    sx += x;
    sy += y;
    sxy += x * y;
    sxx += x * x;
  }
  final denom = math.max(1.0, n * sxx - sx * sx);
  final weeklyKg = double.parse(
    (((n * sxy - sx * sy) / denom) * 7.0).toStringAsFixed(2),
  );

  final intakes = <double>[];
  for (var d = firstDay; !d.isAfter(lastDay); d = d.add(const Duration(days: 1))) {
    final summary = foodData.summaryForDate(dateLabel(d));
    if (summary.totalKcal != null && summary.totalKcal! > 0) {
      intakes.add(summary.totalKcal!);
    }
  }
  final avgIntake =
      intakes.isEmpty
          ? null
          : (intakes.reduce((a, b) => a + b) / intakes.length).round();
  final observedBalance = (weeklyKg * 7700.0 / 7.0).round();
  final inferred = avgIntake == null ? null : avgIntake - observedBalance;
  final targets = calculateNutritionTargets(
    data: data,
    referenceWeightKg: daily.last.kg,
    now: end,
  );
  final expected = targets?.tdeeKcal;
  final adjustment =
      inferred == null || expected == null
          ? null
          : (inferred - expected).clamp(-400, 400);

  return TrendCalibration(
    ready: true,
    days: n,
    spanDays: spanDays + 1,
    intakeDays: intakes.length,
    weeklyKg: weeklyKg,
    averageIntake: avgIntake,
    observedDailyBalance: observedBalance,
    inferredExpenditure: inferred,
    expectedExpenditure: expected,
    adjustment: adjustment,
    message: '趋势只用于小幅校准；水分、经期、盐分和训练会影响结果。',
  );
}

double? _optDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final v = raw.toDouble();
    return v.isFinite && v >= 0 ? v : null;
  }
  final parsed = double.tryParse(raw.toString().trim());
  if (parsed == null || !parsed.isFinite || parsed < 0) return null;
  return parsed;
}

const int kMaxMealPhotos = 4;

class FoodEntry {
  final String id;
  final String name;
  final MealType meal;
  final double amount;
  final String unit;
  // Nullable nutrients: missing values stay null and are never treated as 0.
  final double? kcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fiber;
  final double? sodium;
  final double? potassium;
  final double? calcium;
  final double? vitC;
  final String confidence; // 'high' | 'medium' | 'low' | ''
  final String note;
  final bool fromAi;
  final String? _photoId;
  final List<String> _photoIds;

  List<String> get photoIds {
    if (_photoIds.isNotEmpty) return _photoIds;
    final single = _photoId?.trim() ?? '';
    return single.isEmpty ? const [] : [single];
  }

  String? get photoId {
    if (_photoIds.isNotEmpty) return _photoIds.first;
    final single = _photoId?.trim() ?? '';
    return single.isEmpty ? null : single;
  }

  const FoodEntry({
    required this.id,
    required this.name,
    required this.meal,
    this.amount = 1,
    this.unit = '份',
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.fiber,
    this.sodium,
    this.potassium,
    this.calcium,
    this.vitC,
    this.confidence = '',
    this.note = '',
    this.fromAi = false,
    String? photoId,
    List<String> photoIds = const [],
  }) : _photoId = photoId,
       _photoIds = photoIds;

  static List<String> _normalizePhotoIds(
    List<String>? photoIds,
    String? singlePhotoId,
  ) {
    final result = <String>[];
    void add(String? raw) {
      final t = raw?.trim() ?? '';
      if (t.isEmpty || result.contains(t) || result.length >= kMaxMealPhotos) {
        return;
      }
      result.add(t);
    }

    if (photoIds != null) {
      for (final id in photoIds) {
        add(id);
      }
    }
    if (result.isEmpty) {
      add(singlePhotoId);
    }
    return List.unmodifiable(result);
  }

  FoodEntry copyWith({
    String? id,
    String? name,
    MealType? meal,
    double? amount,
    String? unit,
    double? kcal,
    bool clearKcal = false,
    double? protein,
    bool clearProtein = false,
    double? carbs,
    bool clearCarbs = false,
    double? fat,
    bool clearFat = false,
    double? fiber,
    bool clearFiber = false,
    double? sodium,
    bool clearSodium = false,
    double? potassium,
    bool clearPotassium = false,
    double? calcium,
    bool clearCalcium = false,
    double? vitC,
    bool clearVitC = false,
    String? confidence,
    String? note,
    bool? fromAi,
    String? photoId,
    List<String>? photoIds,
    bool clearPhotoId = false,
  }) => FoodEntry(
    id: id ?? this.id,
    name: name ?? this.name,
    meal: meal ?? this.meal,
    amount: amount ?? this.amount,
    unit: unit ?? this.unit,
    kcal: clearKcal ? null : (kcal ?? this.kcal),
    protein: clearProtein ? null : (protein ?? this.protein),
    carbs: clearCarbs ? null : (carbs ?? this.carbs),
    fat: clearFat ? null : (fat ?? this.fat),
    fiber: clearFiber ? null : (fiber ?? this.fiber),
    sodium: clearSodium ? null : (sodium ?? this.sodium),
    potassium: clearPotassium ? null : (potassium ?? this.potassium),
    calcium: clearCalcium ? null : (calcium ?? this.calcium),
    vitC: clearVitC ? null : (vitC ?? this.vitC),
    confidence: confidence ?? this.confidence,
    note: note ?? this.note,
    fromAi: fromAi ?? this.fromAi,
    photoIds:
        clearPhotoId
            ? const []
            : _normalizePhotoIds(photoIds ?? this.photoIds, photoId),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'meal': meal.name,
    'amount': amount,
    'unit': unit,
    if (kcal != null) 'kcal': kcal,
    if (protein != null) 'protein': protein,
    if (carbs != null) 'carbs': carbs,
    if (fat != null) 'fat': fat,
    if (fiber != null) 'fiber': fiber,
    if (sodium != null) 'sodium': sodium,
    if (potassium != null) 'potassium': potassium,
    if (calcium != null) 'calcium': calcium,
    if (vitC != null) 'vitC': vitC,
    if (confidence.isNotEmpty) 'confidence': confidence,
    if (note.isNotEmpty) 'note': note,
    if (fromAi) 'fromAi': true,
    if (photoIds.isNotEmpty) 'photoIds': photoIds,
  };

  factory FoodEntry.fromJson(Map<String, dynamic> j) {
    final name = (j['name'] as String? ?? '').trim();
    final id = (j['id'] as String? ?? '').trim();
    if (name.isEmpty || id.isEmpty) {
      throw const FormatException('饮食条目缺少名称或 ID');
    }
    final amountRaw = _optDouble(j['amount']) ?? 1.0;
    final amount = amountRaw <= 0 ? 1.0 : amountRaw.clamp(0.01, 10000.0);
    final rawPhotoId = (j['photoId'] as String? ?? '').trim();
    final rawPhotoIds =
        j['photoIds'] is List
            ? (j['photoIds'] as List)
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList()
            : null;
    final unitText = (j['unit'] as String? ?? '份').trim();
    return FoodEntry(
      id: id,
      name: name.length > 120 ? name.substring(0, 120) : name,
      meal: MealTypeInfo.fromName(j['meal'] as String?),
      amount: amount.toDouble(),
      unit: unitText.isEmpty ? '份' : unitText,
      kcal: _optDouble(j['kcal']),
      protein: _optDouble(j['protein']),
      carbs: _optDouble(j['carbs']),
      fat: _optDouble(j['fat']),
      fiber: _optDouble(j['fiber']),
      sodium: _optDouble(j['sodium']),
      potassium: _optDouble(j['potassium']),
      calcium: _optDouble(j['calcium']),
      vitC: _optDouble(j['vitC']),
      confidence: (j['confidence'] as String? ?? '').trim(),
      note: (j['note'] as String? ?? '').trim(),
      fromAi: j['fromAi'] == true,
      photoIds: _normalizePhotoIds(rawPhotoIds, rawPhotoId.isEmpty ? null : rawPhotoId),
    );
  }
}

class FoodDayLog {
  final String date; // YYYY-MM-DD
  final List<FoodEntry> entries;
  final double? activityKcal;
  final double? calorieOverride;
  final Map<MealType, double> mealOverrides;
  final String note;

  FoodDayLog({
    required this.date,
    List<FoodEntry>? entries,
    this.activityKcal,
    this.calorieOverride,
    Map<MealType, double>? mealOverrides,
    this.note = '',
  }) : entries = List.unmodifiable(entries ?? const []),
       mealOverrides = Map.unmodifiable(mealOverrides ?? const {});

  bool get isEmpty =>
      entries.isEmpty &&
      activityKcal == null &&
      calorieOverride == null &&
      mealOverrides.isEmpty &&
      note.trim().isEmpty;

  FoodDayLog copyWith({
    List<FoodEntry>? entries,
    double? activityKcal,
    bool clearActivityKcal = false,
    double? calorieOverride,
    bool clearCalorieOverride = false,
    Map<MealType, double>? mealOverrides,
    String? note,
  }) => FoodDayLog(
    date: date,
    entries: entries ?? this.entries,
    activityKcal:
        clearActivityKcal ? null : (activityKcal ?? this.activityKcal),
    calorieOverride:
        clearCalorieOverride ? null : (calorieOverride ?? this.calorieOverride),
    mealOverrides: mealOverrides ?? this.mealOverrides,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'date': date,
    if (entries.isNotEmpty) 'entries': entries.map((e) => e.toJson()).toList(),
    if (activityKcal != null) 'activityKcal': activityKcal,
    if (calorieOverride != null) 'calorieOverride': calorieOverride,
    if (mealOverrides.isNotEmpty)
      'mealOverrides': {
        for (final e in mealOverrides.entries) e.key.name: e.value,
      },
    if (note.trim().isNotEmpty) 'note': note.trim(),
  };

  factory FoodDayLog.fromJson(Map<String, dynamic> j) {
    final date = (j['date'] as String? ?? '').trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('饮食日期格式不合法');
    }
    final entries = <FoodEntry>[];
    final rawEntries = j['entries'];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        if (item is Map<String, dynamic>) {
          try {
            entries.add(FoodEntry.fromJson(item));
          } catch (_) {}
        }
      }
    }
    final overrides = <MealType, double>{};
    final rawOverrides = j['mealOverrides'];
    if (rawOverrides is Map) {
      for (final e in rawOverrides.entries) {
        final v = _optDouble(e.value);
        if (v != null) {
          overrides[MealTypeInfo.fromName(e.key.toString())] = v;
        }
      }
    }
    return FoodDayLog(
      date: date,
      entries: entries,
      activityKcal: _optDouble(j['activityKcal']),
      calorieOverride: _optDouble(j['calorieOverride']),
      mealOverrides: overrides,
      note: (j['note'] as String? ?? '').trim(),
    );
  }
}

class FoodDaySummary {
  final double? totalKcal;
  final bool kcalOverridden;
  final Map<MealType, double?> mealKcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fiber;
  final double? sodium;
  final double? potassium;
  final double? calcium;
  final double? vitC;
  final int entryCount;
  final int missingKcalCount;

  const FoodDaySummary({
    required this.totalKcal,
    required this.kcalOverridden,
    required this.mealKcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.sodium,
    required this.potassium,
    required this.calcium,
    required this.vitC,
    required this.entryCount,
    required this.missingKcalCount,
  });
}

double? _sumNullable(Iterable<double?> values) {
  double? acc;
  for (final v in values) {
    if (v != null && v.isFinite) {
      acc = (acc ?? 0) + v;
    }
  }
  return acc;
}

FoodDaySummary summarizeFoodDay(FoodDayLog log) {
  final mealKcal = <MealType, double?>{};
  for (final meal in MealType.values) {
    if (log.mealOverrides.containsKey(meal)) {
      mealKcal[meal] = log.mealOverrides[meal];
    } else {
      mealKcal[meal] = _sumNullable(
        log.entries.where((e) => e.meal == meal).map((e) => e.kcal),
      );
    }
  }
  final totalKcal =
      log.calorieOverride ?? _sumNullable(mealKcal.values);
  final missingKcalCount = log.entries.where((e) => e.kcal == null).length;

  return FoodDaySummary(
    totalKcal: totalKcal,
    kcalOverridden: log.calorieOverride != null,
    mealKcal: mealKcal,
    protein: _sumNullable(log.entries.map((e) => e.protein)),
    carbs: _sumNullable(log.entries.map((e) => e.carbs)),
    fat: _sumNullable(log.entries.map((e) => e.fat)),
    fiber: _sumNullable(log.entries.map((e) => e.fiber)),
    sodium: _sumNullable(log.entries.map((e) => e.sodium)),
    potassium: _sumNullable(log.entries.map((e) => e.potassium)),
    calcium: _sumNullable(log.entries.map((e) => e.calcium)),
    vitC: _sumNullable(log.entries.map((e) => e.vitC)),
    entryCount: log.entries.length,
    missingKcalCount: missingKcalCount,
  );
}

class FoodData {
  final Map<String, FoodDayLog> days;
  final List<FoodEntry> favorites;

  FoodData({
    Map<String, FoodDayLog>? days,
    List<FoodEntry>? favorites,
  }) : days = Map.unmodifiable(days ?? const {}),
       favorites = List.unmodifiable(favorites ?? const []);

  FoodDayLog day(String date) => days[date] ?? FoodDayLog(date: date);

  FoodDaySummary summaryForDate(String date) => summarizeFoodDay(day(date));

  int get totalEntries =>
      days.values.fold<int>(0, (sum, d) => sum + d.entries.length);

  FoodData withDay(FoodDayLog log) {
    final next = Map<String, FoodDayLog>.from(days);
    if (log.isEmpty) {
      next.remove(log.date);
    } else {
      next[log.date] = log;
    }
    return FoodData(days: next, favorites: favorites);
  }

  FoodData withFavorite(FoodEntry entry) {
    final normalizedName = entry.name.trim().toLowerCase();
    final next = [
      entry.copyWith(
        id: 'fav-${DateTime.now().microsecondsSinceEpoch}',
        clearPhotoId: true,
      ),
      ...favorites.where((f) => f.name.trim().toLowerCase() != normalizedName),
    ];
    return FoodData(
      days: days,
      favorites: next.length > 60 ? next.sublist(0, 60) : next,
    );
  }

  FoodData withoutFavorite(String id) => FoodData(
    days: days,
    favorites: favorites.where((f) => f.id != id).toList(),
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'days': {
      for (final e in days.entries)
        if (!e.value.isEmpty) e.key: e.value.toJson(),
    },
    if (favorites.isNotEmpty)
      'favorites': favorites.map((e) => e.toJson()).toList(),
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory FoodData.fromJson(Map<String, dynamic> j) {
    final days = <String, FoodDayLog>{};
    final rawDays = j['days'];
    if (rawDays is Map) {
      for (final e in rawDays.entries) {
        if (e.value is Map<String, dynamic>) {
          try {
            final log = FoodDayLog.fromJson({
              'date': e.key.toString(),
              ...(e.value as Map<String, dynamic>),
            });
            if (!log.isEmpty) days[log.date] = log;
          } catch (_) {}
        }
      }
    }
    final favorites = <FoodEntry>[];
    final rawFavs = j['favorites'];
    if (rawFavs is List) {
      for (final item in rawFavs) {
        if (item is Map<String, dynamic>) {
          try {
            favorites.add(FoodEntry.fromJson(item));
          } catch (_) {}
        }
      }
    }
    return FoodData(days: days, favorites: favorites);
  }

  factory FoodData.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('饮食备份格式不合法');
    }
    return FoodData.fromJson(decoded);
  }
}

class FoodStore {
  static const dataKey = 'bodylog.food.v1';
  static const enabledKey = 'poise.food.enabled.v1';

  Future<bool> loadEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(enabledKey) ?? false;
  }

  Future<void> saveEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(enabledKey, value);
  }

  Future<FoodData> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(dataKey);
    if (raw == null || raw.isEmpty) return FoodData();
    return FoodData.decode(raw);
  }

  Future<void> save(FoodData data) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(dataKey, data.encode())) {
      throw StateError('饮食数据写入失败');
    }
  }
}

class AiFoodDraft {
  final List<FoodEntry> items;
  final String notes;

  const AiFoodDraft({required this.items, required this.notes});

  factory AiFoodDraft.fromModelText(
    String text, {
    required MealType meal,
  }) {
    final trimmed = text.trim();
    final fence = RegExp(
      r'```(?:json)?\s*([\s\S]*?)\s*```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final cleaned = fence != null ? fence.group(1)!.trim() : trimmed;
    final dynamic decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('AI 返回的饮食草稿格式不正确');
    }
    final rawItems = decoded['items'];
    if (rawItems is! List) {
      throw const FormatException('AI 返回的饮食草稿缺少 items 列表');
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final items = <FoodEntry>[];
    for (var i = 0; i < rawItems.length && items.length < 8; i++) {
      final raw = rawItems[i];
      if (raw is! Map<String, dynamic>) continue;
      final name = (raw['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      final amountRaw = _optDouble(raw['amount']) ?? 1.0;
      final amount = amountRaw <= 0 ? 1.0 : amountRaw.clamp(0.01, 10000.0);
      final unit = (raw['unit'] as String? ?? '份').trim();
      final conf = (raw['confidence'] as String? ?? 'medium').toLowerCase();
      items.add(
        FoodEntry(
          id: 'ai-$stamp-$i',
          name: name.length > 120 ? name.substring(0, 120) : name,
          meal: meal,
          amount: amount.toDouble(),
          unit: unit.isEmpty ? '份' : unit,
          kcal: _optDouble(raw['kcal']),
          protein: _optDouble(raw['protein']),
          carbs: _optDouble(raw['carbs']),
          fat: _optDouble(raw['fat']),
          fiber: _optDouble(raw['fiber']),
          sodium: _optDouble(raw['sodium']),
          potassium: _optDouble(raw['potassium']),
          calcium: _optDouble(raw['calcium']),
          vitC: _optDouble(raw['vitC']),
          confidence:
              const {'high', 'medium', 'low'}.contains(conf) ? conf : 'medium',
          note: (raw['note'] as String? ?? '').trim(),
          fromAi: true,
        ),
      );
    }
    return AiFoodDraft(
      items: items,
      notes: (decoded['notes'] as String? ?? '').trim(),
    );
  }
}

class FoodDailyPoint {
  final DateTime date;
  final double kcal;
  final double? protein;
  final double? carbs;
  final double? fat;
  final NutrientStatus? status;

  const FoodDailyPoint({
    required this.date,
    required this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.status,
  });
}

class FoodPeriodStats {
  final List<FoodDailyPoint> daily;
  final int loggedDays;
  final int totalDays;
  final double? avgKcal;
  final double? avgProtein;
  final int idealDays;
  final int? targetHitPercent;

  const FoodPeriodStats({
    required this.daily,
    required this.loggedDays,
    required this.totalDays,
    required this.avgKcal,
    required this.avgProtein,
    required this.idealDays,
    required this.targetHitPercent,
  });
}

class FoodBucketPoint {
  final String shortLabel;
  final String fullLabel;
  final double avgKcal;
  final int loggedDays;
  final NutrientStatus? status;
  final DateTime? day;

  const FoodBucketPoint({
    required this.shortLabel,
    required this.fullLabel,
    required this.avgKcal,
    required this.loggedDays,
    this.status,
    this.day,
  });
}

FoodPeriodStats collectFoodSeries({
  required FoodData foodData,
  required DateTime start,
  required DateTime end,
  NutrientBand? calorieTarget,
}) {
  final s = dayOf(start);
  final e = dayOf(end);
  if (e.isBefore(s)) {
    return const FoodPeriodStats(
      daily: [],
      loggedDays: 0,
      totalDays: 0,
      avgKcal: null,
      avgProtein: null,
      idealDays: 0,
      targetHitPercent: null,
    );
  }
  final totalDays = e.difference(s).inDays + 1;
  final points = <FoodDailyPoint>[];
  var kcalSum = 0.0;
  var proteinSum = 0.0;
  var proteinCount = 0;
  var idealDays = 0;

  for (var d = s; !d.isAfter(e); d = DateTime(d.year, d.month, d.day + 1)) {
    final summary = foodData.summaryForDate(dateLabel(d));
    final kcal = summary.totalKcal;
    if (kcal == null || kcal <= 0) continue;
    final status =
        calorieTarget == null
            ? null
            : evaluateNutrientStatus(kcal, calorieTarget);
    if (status == NutrientStatus.ideal) idealDays++;
    kcalSum += kcal;
    if (summary.protein != null && summary.protein! > 0) {
      proteinSum += summary.protein!;
      proteinCount++;
    }
    points.add(
      FoodDailyPoint(
        date: d,
        kcal: kcal,
        protein: summary.protein,
        carbs: summary.carbs,
        fat: summary.fat,
        status: status,
      ),
    );
  }

  final loggedDays = points.length;
  return FoodPeriodStats(
    daily: points,
    loggedDays: loggedDays,
    totalDays: totalDays,
    avgKcal: loggedDays == 0 ? null : kcalSum / loggedDays,
    avgProtein: proteinCount == 0 ? null : proteinSum / proteinCount,
    idealDays: idealDays,
    targetHitPercent:
        (calorieTarget == null || loggedDays == 0)
            ? null
            : ((idealDays / loggedDays) * 100).round(),
  );
}

List<FoodBucketPoint> aggregateFoodBuckets({
  required List<FoodDailyPoint> daily,
  required DateTime start,
  required DateTime end,
  required int rangeDays,
  required bool english,
  NutrientBand? calorieTarget,
}) {
  final s = dayOf(start);
  final e = dayOf(end);
  if (e.isBefore(s)) return const [];

  const enMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  final byDay = <DateTime, FoodDailyPoint>{
    for (final p in daily) dayOf(p.date): p,
  };

  if (rangeDays <= 30) {
    final out = <FoodBucketPoint>[];
    for (var d = s; !d.isAfter(e); d = DateTime(d.year, d.month, d.day + 1)) {
      final p = byDay[d];
      out.add(
        FoodBucketPoint(
          shortLabel: '${d.month}/${d.day}',
          fullLabel: dateLabel(d),
          avgKcal: p?.kcal ?? 0,
          loggedDays: p == null ? 0 : 1,
          status: p?.status,
          day: d,
        ),
      );
    }
    return out;
  }

  if (rangeDays <= 90) {
    final out = <FoodBucketPoint>[];
    for (
      var wStart = s;
      !wStart.isAfter(e);
      wStart = DateTime(wStart.year, wStart.month, wStart.day + 7)
    ) {
      final rawEnd = DateTime(wStart.year, wStart.month, wStart.day + 6);
      final wEnd = rawEnd.isAfter(e) ? e : rawEnd;
      var sum = 0.0;
      var count = 0;
      for (
        var d = wStart;
        !d.isAfter(wEnd);
        d = DateTime(d.year, d.month, d.day + 1)
      ) {
        final p = byDay[d];
        if (p != null) {
          sum += p.kcal;
          count++;
        }
      }
      final avg = count == 0 ? 0.0 : sum / count;
      out.add(
        FoodBucketPoint(
          shortLabel: '${wStart.month}/${wStart.day}',
          fullLabel: '${wStart.month}/${wStart.day}–${wEnd.month}/${wEnd.day}',
          avgKcal: avg,
          loggedDays: count,
          status:
              (count == 0 || calorieTarget == null)
                  ? null
                  : evaluateNutrientStatus(avg, calorieTarget),
        ),
      );
    }
    return out;
  }

  final out = <FoodBucketPoint>[];
  var cursor = DateTime(s.year, s.month);
  final lastMonth = DateTime(e.year, e.month);
  while (!cursor.isAfter(lastMonth)) {
    final mStart = cursor.isBefore(s) ? s : cursor;
    final nextMonth = DateTime(cursor.year, cursor.month + 1);
    final rawEnd = DateTime(nextMonth.year, nextMonth.month, 0);
    final mEnd = rawEnd.isAfter(e) ? e : rawEnd;
    var sum = 0.0;
    var count = 0;
    for (
      var d = mStart;
      !d.isAfter(mEnd);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      final p = byDay[d];
      if (p != null) {
        sum += p.kcal;
        count++;
      }
    }
    final avg = count == 0 ? 0.0 : sum / count;
    final shortLabel =
        english ? enMonths[cursor.month - 1] : '${cursor.month}月';
    final fullLabel =
        english
            ? '${enMonths[cursor.month - 1]} ${cursor.year}'
            : '${cursor.year}年${cursor.month}月';
    out.add(
      FoodBucketPoint(
        shortLabel: shortLabel,
        fullLabel: fullLabel,
        avgKcal: avg,
        loggedDays: count,
        status:
            (count == 0 || calorieTarget == null)
                ? null
                : evaluateNutrientStatus(avg, calorieTarget),
      ),
    );
    cursor = nextMonth;
  }
  return out;
}

FoodData buildDemoFoodData({DateTime? now}) {
  final anchor = dayOf(now ?? DateTime.now());
  final days = <String, FoodDayLog>{};

  for (var i = 0; i < 45; i++) {
    // Skip a few days so "missing stays blank" is visible in calendar & trends.
    if (i == 6 || i == 19 || i == 31 || i == 40) continue;
    final d = DateTime(anchor.year, anchor.month, anchor.day - 44 + i);
    final key = dateLabel(d);
    final wave = math.sin(i * 0.7);
    final isSpike = i == 11 || i == 26 || i == 37;
    final isLow = i == 4 || i == 22;

    final bKcal = (410 + wave * 45).round().toDouble();
    final lKcal =
        isSpike
            ? 980.0
            : isLow
            ? 430.0
            : (680 + math.cos(i * 0.5) * 90).round().toDouble();
    final dKcal =
        isSpike
            ? 860.0
            : isLow
            ? 390.0
            : (620 + wave * 80).round().toDouble();
    final sKcal = isSpike ? 340.0 : (i.isEven ? 160.0 : 0.0);

    final entries = <FoodEntry>[
      FoodEntry(
        id: 'demo-food-$i-b',
        name: i.isEven ? '燕麦牛奶与水煮蛋' : '全麦吐司与美式',
        meal: MealType.breakfast,
        amount: 1,
        unit: '份',
        kcal: bKcal,
        protein: (bKcal * 0.055).roundToDouble(),
        carbs: (bKcal * 0.11).roundToDouble(),
        fat: (bKcal * 0.032).roundToDouble(),
        fiber: i.isEven ? 5.2 : 3.8,
      ),
      FoodEntry(
        id: 'demo-food-$i-l',
        name: isSpike ? '周末聚餐烤肉拌饭' : (i % 3 == 0 ? '鸡胸肉糙米碗' : '番茄牛肉盖饭'),
        meal: MealType.lunch,
        amount: 1,
        unit: '份',
        kcal: lKcal,
        protein: (lKcal * 0.068).roundToDouble(),
        carbs: (lKcal * 0.105).roundToDouble(),
        fat: (lKcal * 0.03).roundToDouble(),
        sodium: isSpike ? 1420 : 780,
      ),
      FoodEntry(
        id: 'demo-food-$i-d',
        name: isLow ? '蔬菜豆腐汤' : '清蒸鱼与杂粮饭',
        meal: MealType.dinner,
        amount: 1,
        unit: '份',
        kcal: dKcal,
        protein: (dKcal * 0.072).roundToDouble(),
        carbs: (dKcal * 0.088).roundToDouble(),
        fat: (dKcal * 0.028).roundToDouble(),
        fiber: 6.4,
      ),
      if (sKcal > 0)
        FoodEntry(
          id: 'demo-food-$i-s',
          name: isSpike ? '奶茶与曲奇' : '无糖酸奶与坚果',
          meal: MealType.snack,
          amount: 1,
          unit: '份',
          kcal: sKcal,
          protein: isSpike ? 4 : 9,
          carbs: isSpike ? 48 : 12,
          fat: isSpike ? 14 : 8,
        ),
    ];

    days[key] = FoodDayLog(
      date: key,
      entries: entries,
      activityKcal: (i % 2 == 0) ? (260 + (i % 4) * 75).toDouble() : null,
    );
  }

  return FoodData(
    days: days,
    favorites: const [
      FoodEntry(
        id: 'fav-demo-1',
        name: '鸡胸肉糙米碗',
        meal: MealType.lunch,
        amount: 1,
        unit: '份',
        kcal: 620,
        protein: 45,
        carbs: 68,
        fat: 16,
      ),
      FoodEntry(
        id: 'fav-demo-2',
        name: '无糖酸奶与坚果',
        meal: MealType.snack,
        amount: 1,
        unit: '份',
        kcal: 160,
        protein: 9,
        carbs: 12,
        fat: 8,
      ),
    ],
  );
}
