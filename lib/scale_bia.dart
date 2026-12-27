import 'dart:math' as math;

class BiaUserProfile {
  final double heightCm;
  final int? birthYear;
  final bool? isMale;
  final double? currentWeightKg;
  final double? goalWeightKg;

  const BiaUserProfile({
    required this.heightCm,
    this.birthYear,
    this.isMale,
    this.currentWeightKg,
    this.goalWeightKg,
  });

  int? ageAt(DateTime now) {
    final year = birthYear;
    if (year == null || year < 1900 || year > now.year) return null;
    final age = now.year - year;
    return age < 10 || age > 99 ? null : age;
  }

  bool get canEstimateBia =>
      heightCm >= 90 &&
      heightCm <= 230 &&
      isMale != null &&
      ageAt(DateTime.now()) != null;
}

enum MetricBadgeLevel { low, normal, optimal, high, veryHigh }

class BiaBodyComposition {
  final double fatPercent;
  final double fatMassKg;
  final double musclePercent;
  final double muscleMassKg;
  final double skeletalMusclePercent;
  final double boneMassKg;
  final double proteinPercent;
  final double proteinMassKg;
  final double waterPercent;
  final double waterMassKg;
  final double subcutaneousFatPercent;
  final double visceralFat;
  final int? bodyAge;
  final int bmrKcal;
  final double fatFreeMassKg;
  final double standardWeightKg;
  final String obesityLevel;
  final String bodyType;
  final double recommendedWeightKg;
  final double weightControlKg;
  final double fatControlKg;
  final double muscleControlKg;

  const BiaBodyComposition({
    required this.fatPercent,
    required this.fatMassKg,
    required this.musclePercent,
    required this.muscleMassKg,
    required this.skeletalMusclePercent,
    required this.boneMassKg,
    required this.proteinPercent,
    required this.proteinMassKg,
    required this.waterPercent,
    required this.waterMassKg,
    required this.subcutaneousFatPercent,
    required this.visceralFat,
    required this.bodyAge,
    required this.bmrKcal,
    required this.fatFreeMassKg,
    required this.standardWeightKg,
    required this.obesityLevel,
    required this.bodyType,
    required this.recommendedWeightKg,
    required this.weightControlKg,
    required this.fatControlKg,
    required this.muscleControlKg,
  });

  Map<String, String> toExtrasMap() => {
    '脂肪量': '${fatMassKg.toStringAsFixed(1)} kg',
    '肌肉率': '${musclePercent.toStringAsFixed(1)} %',
    '肌肉量': '${muscleMassKg.toStringAsFixed(1)} kg',
    '骨骼肌率': '${skeletalMusclePercent.toStringAsFixed(1)} %',
    '骨量': '${boneMassKg.toStringAsFixed(1)} kg',
    '蛋白质': '${proteinPercent.toStringAsFixed(1)} %',
    '蛋白量': '${proteinMassKg.toStringAsFixed(1)} kg',
    '体水分': '${waterPercent.toStringAsFixed(1)} %',
    '含水量': '${waterMassKg.toStringAsFixed(1)} kg',
    '皮下脂肪': '${subcutaneousFatPercent.toStringAsFixed(1)} %',
    '内脏脂肪': visceralFat.toStringAsFixed(1),
    if (bodyAge != null) '身体年龄': '$bodyAge',
    '基础代谢率': '$bmrKcal kcal',
    '去脂体重': '${fatFreeMassKg.toStringAsFixed(1)} kg',
    '标准体重': '${standardWeightKg.toStringAsFixed(1)} kg',
    '肥胖等级': obesityLevel,
    '体型': bodyType,
  };

  List<({String key, String value})> toPreviewPills({
    required bool jin,
    required bool english,
  }) {
    final useJin = jin && !english;
    final unit = useJin ? '斤' : 'kg';
    final muscleDisplay = useJin ? muscleMassKg * 2 : muscleMassKg;
    return [
      (key: '肌肉量', value: '${muscleDisplay.toStringAsFixed(1)} $unit'),
      (key: '体水分', value: '${waterPercent.toStringAsFixed(1)}%'),
      (key: '蛋白质', value: '${proteinPercent.toStringAsFixed(1)}%'),
      (key: '骨骼肌率', value: '${skeletalMusclePercent.toStringAsFixed(1)}%'),
      (key: '内脏脂肪', value: visceralFat.toStringAsFixed(1)),
      (key: '基础代谢率', value: '$bmrKcal kcal'),
    ];
  }
}

double _r1(double v) => double.parse(v.toStringAsFixed(1));

BiaBodyComposition _composeFromFat({
  required double weightKg,
  required double heightCm,
  required double fatPercent,
  required int? age,
  required bool isMale,
}) {
  final fatPct = _r1(fatPercent.clamp(4.0, 65.0));
  final fatMassKg = _r1(weightKg * (fatPct / 100.0));
  final fatFreeMassKg = _r1(math.max(1.0, weightKg - fatMassKg));

  final boneMassKg = _r1(
    (fatFreeMassKg * (isMale ? 0.046 : 0.043)).clamp(1.2, 5.2),
  );
  final muscleMassKg = _r1(math.max(1.0, fatFreeMassKg - boneMassKg));
  final musclePercent = _r1(((muscleMassKg / weightKg) * 100.0).clamp(25.0, 92.0));

  final waterPercent = _r1(
    ((fatFreeMassKg * 0.700 / weightKg) * 100.0).clamp(35.0, 75.0),
  );
  final waterMassKg = _r1(weightKg * (waterPercent / 100.0));
  final proteinMassKg = _r1(math.max(1.0, muscleMassKg - waterMassKg));
  final proteinPercent = _r1((musclePercent - waterPercent).clamp(5.0, 32.0));

  final ffmPercent = (fatFreeMassKg / weightKg) * 100.0;
  final skeletalMusclePercent = _r1(
    (ffmPercent * (isMale ? 0.54 : 0.50)).clamp(15.0, 65.0),
  );
  final subcutaneousFatPercent = _r1(
    (fatPct * (isMale ? 0.72 : 0.78)).clamp(2.0, 55.0),
  );

  final hm = heightCm / 100.0;
  final bmi = weightKg / (hm * hm);
  final ageForModel = age ?? 30;
  final rawVisceral =
      (bmi - 18.5) * 0.65 +
      (fatPct - (isMale ? 12.0 : 20.0)) * 0.22 +
      (ageForModel - 20) * 0.05;
  final visceralFat = _r1((rawVisceral.clamp(1.0, 30.0) * 2.0).round() / 2.0);

  final bmrKcal = (370.0 + 21.6 * fatFreeMassKg).round().clamp(800, 4500);
  final bodyAge =
      age == null
          ? null
          : (age + ((fatPct - (isMale ? 16.0 : 24.0)) * 0.55).round()).clamp(
            16,
            80,
          );

  final standardWeightKg = _r1((isMale ? 22.0 : 21.0) * hm * hm);

  final obesityLevel =
      bmi < 18.5
          ? '偏瘦'
          : bmi < 24.0
          ? '标准'
          : bmi < 28.0
          ? '偏胖'
          : '肥胖';

  final fatLow = isMale ? 14.0 : 21.0;
  final fatHigh = isMale ? 21.0 : 28.0;
  final fatLevel = fatPct < fatLow ? -1 : fatPct <= fatHigh ? 0 : 1;
  final bmiLevel = bmi < 18.5 ? -1 : bmi < 24.0 ? 0 : 1;
  final bodyType = switch ((fatLevel, bmiLevel)) {
    (-1, -1) => '偏瘦型',
    (-1, 0) => '健美型',
    (-1, 1) => '肌肉型',
    (0, -1) => '运动不足型',
    (0, 0) => '匀称型',
    (0, 1) => '健壮型',
    (1, -1) => '隐性肥胖',
    (1, 0) => '隐性肥胖',
    _ => bmi >= 28.0 ? '肥胖型' : '偏胖型',
  };

  final idealFatPct = isMale ? 15.0 : 22.0;
  final targetFatKg = fatFreeMassKg * (idealFatPct / (100.0 - idealFatPct));
  final fatControlKg =
      fatMassKg > targetFatKg ? _r1(targetFatKg - fatMassKg) : 0.0;
  final stdMuscleKg = standardWeightKg * (isMale ? 0.78 : 0.70);
  final muscleControlKg =
      muscleMassKg < stdMuscleKg ? _r1(stdMuscleKg - muscleMassKg) : 0.0;
  final weightControlKg = _r1(fatControlKg + muscleControlKg);
  final recommendedWeightKg = _r1(weightKg + weightControlKg);

  return BiaBodyComposition(
    fatPercent: fatPct,
    fatMassKg: fatMassKg,
    musclePercent: musclePercent,
    muscleMassKg: muscleMassKg,
    skeletalMusclePercent: skeletalMusclePercent,
    boneMassKg: boneMassKg,
    proteinPercent: proteinPercent,
    proteinMassKg: proteinMassKg,
    waterPercent: waterPercent,
    waterMassKg: waterMassKg,
    subcutaneousFatPercent: subcutaneousFatPercent,
    visceralFat: visceralFat,
    bodyAge: bodyAge,
    bmrKcal: bmrKcal,
    fatFreeMassKg: fatFreeMassKg,
    standardWeightKg: standardWeightKg,
    obesityLevel: obesityLevel,
    bodyType: bodyType,
    recommendedWeightKg: recommendedWeightKg,
    weightControlKg: weightControlKg,
    fatControlKg: fatControlKg,
    muscleControlKg: muscleControlKg,
  );
}

/// Single-frequency consumer BIA body composition model using the MiScale2 /
/// OpenScale linear LBM regression (height^2, weight, impedance, age, sex) and
/// Katch-McArdle resting metabolic rate.
BiaBodyComposition? estimateBodyComposition({
  required double weightKg,
  required double heightCm,
  required int impedanceOhm,
  required int age,
  required bool isMale,
}) {
  if (!weightKg.isFinite ||
      !heightCm.isFinite ||
      weightKg < 15 ||
      weightKg > 300 ||
      heightCm < 90 ||
      heightCm > 230 ||
      impedanceOhm < 120 ||
      impedanceOhm > 1800 ||
      age < 10 ||
      age > 99) {
    return null;
  }

  final heightM = heightCm / 100.0;
  var lbm = (heightM * 9.058) * heightM;
  lbm += weightKg * 0.32 + 12.226;
  lbm -= impedanceOhm * 0.0068;
  lbm -= age * 0.0542;

  final double sexConst;
  if (!isMale && age <= 49) {
    sexConst = 9.25;
  } else if (!isMale && age > 49) {
    sexConst = 7.25;
  } else {
    sexConst = 0.8;
  }

  double coeff = 1.0;
  if (isMale && weightKg < 61.0) {
    coeff = 0.98;
  } else if (!isMale && weightKg > 60.0) {
    coeff = 0.96;
    if (heightCm > 160.0) coeff *= 1.03;
  } else if (!isMale && weightKg < 50.0) {
    coeff = 1.02;
    if (heightCm > 160.0) coeff *= 1.03;
  }

  final fatFreeMassKg = ((lbm - sexConst) * coeff).clamp(
    weightKg * 0.35,
    weightKg * 0.96,
  );
  final fatPercent = ((weightKg - fatFreeMassKg) / weightKg) * 100.0;

  return _composeFromFat(
    weightKg: weightKg,
    heightCm: heightCm,
    fatPercent: fatPercent,
    age: age,
    isMale: isMale,
  );
}

/// Derives the full 20-item clean-room composition breakdown from a measured
/// weight and body fat percentage (e.g. manual entry, Keep, Health Connect).
BiaBodyComposition? estimateBodyCompositionFromFat({
  required double weightKg,
  required double heightCm,
  required double fatPercent,
  int? age,
  bool? isMale,
}) {
  if (!weightKg.isFinite ||
      !heightCm.isFinite ||
      !fatPercent.isFinite ||
      weightKg < 15 ||
      weightKg > 300 ||
      heightCm < 90 ||
      heightCm > 230 ||
      fatPercent <= 0 ||
      fatPercent >= 90) {
    return null;
  }
  return _composeFromFat(
    weightKg: weightKg,
    heightCm: heightCm,
    fatPercent: fatPercent,
    age: age,
    isMale: isMale ?? true,
  );
}

/// Clean-room status badge evaluator for body composition detail cards.
MetricBadgeLevel? evaluateMetricBadge(
  String key,
  double? value, {
  required double weightKg,
  required double heightCm,
  int? age,
  bool? isMale,
}) {
  if (value == null || !value.isFinite) return null;
  final male = isMale ?? true;
  final hm = heightCm / 100.0;
  final stdWeight = (male ? 22.0 : 21.0) * hm * hm;

  switch (key) {
    case '体重':
      final ratio = stdWeight > 0 ? value / stdWeight : 1.0;
      if (ratio < 0.90) return MetricBadgeLevel.low;
      if (ratio <= 1.10) return MetricBadgeLevel.normal;
      if (ratio <= 1.25) return MetricBadgeLevel.high;
      return MetricBadgeLevel.veryHigh;
    case 'BMI':
      if (value < 18.5) return MetricBadgeLevel.low;
      if (value < 24.0) return MetricBadgeLevel.normal;
      if (value < 28.0) return MetricBadgeLevel.high;
      return MetricBadgeLevel.veryHigh;
    case '体脂率':
      final low = male ? 11.0 : 20.0;
      final high = male ? 21.0 : 30.0;
      final vHigh = male ? 26.0 : 35.0;
      if (value < low) return MetricBadgeLevel.low;
      if (value <= high) return MetricBadgeLevel.normal;
      if (value <= vHigh) return MetricBadgeLevel.high;
      return MetricBadgeLevel.veryHigh;
    case '脂肪量':
      final pct = weightKg > 0 ? (value / weightKg) * 100.0 : 0.0;
      return evaluateMetricBadge(
        '体脂率',
        pct,
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: isMale,
      );
    case '肌肉率':
      final low = male ? 70.0 : 62.0;
      final high = male ? 85.0 : 78.0;
      if (value < low) return MetricBadgeLevel.low;
      if (value <= high) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.optimal;
    case '肌肉量':
      final pct = weightKg > 0 ? (value / weightKg) * 100.0 : 0.0;
      return evaluateMetricBadge(
        '肌肉率',
        pct,
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: isMale,
      );
    case '骨骼肌率':
      final low = male ? 40.0 : 34.0;
      final opt = male ? 50.0 : 44.0;
      if (value < low) return MetricBadgeLevel.low;
      if (value < opt) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.optimal;
    case '骨量':
      final low =
          male
              ? (weightKg < 60 ? 2.4 : weightKg <= 75 ? 2.8 : 3.2)
              : (weightKg < 45 ? 1.7 : weightKg <= 60 ? 2.1 : 2.5);
      if (value < low) return MetricBadgeLevel.low;
      return MetricBadgeLevel.normal;
    case '蛋白质':
      final low = male ? 16.0 : 14.0;
      final opt = male ? 20.0 : 18.0;
      if (value < low) return MetricBadgeLevel.low;
      if (value < opt) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.optimal;
    case '蛋白量':
      final pct = weightKg > 0 ? (value / weightKg) * 100.0 : 0.0;
      return evaluateMetricBadge(
        '蛋白质',
        pct,
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: isMale,
      );
    case '体水分':
      final low = male ? 55.0 : 45.0;
      final high = male ? 65.0 : 60.0;
      if (value < low) return MetricBadgeLevel.low;
      if (value <= high) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.optimal;
    case '含水量':
      final pct = weightKg > 0 ? (value / weightKg) * 100.0 : 0.0;
      return evaluateMetricBadge(
        '体水分',
        pct,
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        isMale: isMale,
      );
    case '皮下脂肪':
      final low = male ? 8.6 : 18.5;
      final high = male ? 16.7 : 26.7;
      if (value < low) return MetricBadgeLevel.low;
      if (value <= high) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.high;
    case '内脏脂肪':
      if (value <= 9.0) return MetricBadgeLevel.normal;
      if (value <= 14.0) return MetricBadgeLevel.high;
      return MetricBadgeLevel.veryHigh;
    case '身体年龄':
      if (age == null) return null;
      if (value <= age - 2) return MetricBadgeLevel.optimal;
      if (value <= age) return MetricBadgeLevel.normal;
      return MetricBadgeLevel.high;
    default:
      return null;
  }
}
