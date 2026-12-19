import 'dart:math' as math;

class BiaUserProfile {
  final double heightCm;
  final int? birthYear;
  final bool? isMale;

  const BiaUserProfile({
    required this.heightCm,
    this.birthYear,
    this.isMale,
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

class BiaBodyComposition {
  final double fatPercent;
  final double fatMassKg;
  final double muscleMassKg;
  final double musclePercent;
  final double waterPercent;
  final double boneMassKg;
  final int bmrKcal;
  final int bodyAge;

  const BiaBodyComposition({
    required this.fatPercent,
    required this.fatMassKg,
    required this.muscleMassKg,
    required this.musclePercent,
    required this.waterPercent,
    required this.boneMassKg,
    required this.bmrKcal,
    required this.bodyAge,
  });

  Map<String, String> toExtrasMap() => {
    '脂肪量': '${fatMassKg.toStringAsFixed(1)} kg',
    '肌肉量': '${muscleMassKg.toStringAsFixed(1)} kg',
    '肌肉率': '${musclePercent.toStringAsFixed(1)} %',
    '水分': '${waterPercent.toStringAsFixed(1)} %',
    '骨量': '${boneMassKg.toStringAsFixed(1)} kg',
    '基础代谢': '$bmrKcal kcal',
    '身体年龄': '$bodyAge 岁',
  };
}

/// Clean-room single-frequency BIA body composition estimate based on
/// published resistance-index (H^2 / R) fat-free mass regression and
/// Mifflin-St Jeor resting metabolic rate.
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
      impedanceOhm < 150 ||
      impedanceOhm > 1800 ||
      age < 10 ||
      age > 99) {
    return null;
  }

  final resistanceIndex = (heightCm * heightCm) / impedanceOhm;
  final sexOffset = isMale ? 3.88 : 3.00;
  final rawFfm =
      0.734 * resistanceIndex +
      0.116 * weightKg +
      sexOffset -
      0.06 * (age - 25);
  final minFfm = weightKg * 0.35;
  final maxFfm = weightKg * 0.96;
  final ffmKg = rawFfm.clamp(minFfm, maxFfm);

  final rawFatPct = ((weightKg - ffmKg) / weightKg) * 100.0;
  final fatPercent = rawFatPct.clamp(4.0, 65.0);
  final fatMassKg = weightKg * (fatPercent / 100.0);
  final adjustedFfm = weightKg - fatMassKg;

  final boneMassKg = (adjustedFfm * (isMale ? 0.056 : 0.052)).clamp(1.2, 5.2);
  final muscleMassKg = math.max(1.0, adjustedFfm - boneMassKg);
  final musclePercent = ((muscleMassKg / weightKg) * 100.0).clamp(25.0, 92.0);
  final waterPercent = ((adjustedFfm * 0.732 / weightKg) * 100.0).clamp(
    35.0,
    75.0,
  );

  final bmrDouble =
      10.0 * weightKg + 6.25 * heightCm - 5.0 * age + (isMale ? 5.0 : -161.0);
  final bmrKcal = bmrDouble.round().clamp(800, 4500);

  final idealFat = isMale ? 16.0 : 24.0;
  final ageDelta = ((fatPercent - idealFat) * 0.55).round();
  final bodyAge = (age + ageDelta).clamp(16, 80);

  return BiaBodyComposition(
    fatPercent: double.parse(fatPercent.toStringAsFixed(1)),
    fatMassKg: double.parse(fatMassKg.toStringAsFixed(1)),
    muscleMassKg: double.parse(muscleMassKg.toStringAsFixed(1)),
    musclePercent: double.parse(musclePercent.toStringAsFixed(1)),
    waterPercent: double.parse(waterPercent.toStringAsFixed(1)),
    boneMassKg: double.parse(boneMassKg.toStringAsFixed(1)),
    bmrKcal: bmrKcal,
    bodyAge: bodyAge,
  );
}
