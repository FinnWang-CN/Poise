import 'model.dart';
import 'scale_bia.dart';

class ComparisonMetric {
  final String name;
  final String left, right;
  final double? difference;
  final String unit;
  final int decimals;
  final String leftValue;
  final String rightValue;
  final String headerUnit;
  final bool derived;

  const ComparisonMetric(
    this.name,
    this.left,
    this.right,
    this.difference,
    this.unit,
    this.decimals, {
    String? leftValue,
    String? rightValue,
    String? headerUnit,
    this.derived = false,
  }) : leftValue = leftValue ?? left,
       rightValue = rightValue ?? right,
       headerUnit = headerUnit ?? unit;
}

const List<({String key, int decimals})> canonicalComparisonMetrics = [
  (key: '脂肪量', decimals: 1),
  (key: '肌肉率', decimals: 1),
  (key: '肌肉量', decimals: 1),
  (key: '骨骼肌率', decimals: 1),
  (key: '骨量', decimals: 1),
  (key: '蛋白质', decimals: 1),
  (key: '蛋白量', decimals: 1),
  (key: '体水分', decimals: 1),
  (key: '含水量', decimals: 1),
  (key: '皮下脂肪', decimals: 1),
  (key: '内脏脂肪', decimals: 1),
  (key: '身体年龄', decimals: 0),
  (key: '基础代谢率', decimals: 0),
  (key: '去脂体重', decimals: 1),
];

const Set<String> _hiddenComparisonExtraKeys = {
  '时间',
  '体重',
  '体脂率',
  'BMI',
  '称重状态',
};

Map<String, String> _deriveExtrasForComparison(BodyData data, Measurement r) {
  final age = data.ageAt(r.time);
  final isMale = data.isMale;
  final rawImp = r.extras['电阻抗'];
  if (rawImp != null && age != null && isMale != null) {
    final m = RegExp(r'(\d+)').firstMatch(rawImp);
    final imp = m == null ? null : int.tryParse(m.group(1)!);
    if (imp != null && imp >= 120 && imp <= 1800) {
      final byImp = estimateBodyComposition(
        weightKg: r.kg,
        heightCm: data.height,
        impedanceOhm: imp,
        age: age,
        isMale: isMale,
      );
      if (byImp != null) return byImp.toExtrasMap();
    }
  }
  final fat = r.fat;
  if (fat != null) {
    final byFat = estimateBodyCompositionFromFat(
      weightKg: r.kg,
      heightCm: data.height,
      fatPercent: fat,
      age: age,
      isMale: isMale,
    );
    if (byFat != null) return byFat.toExtrasMap();
  }
  return const {};
}

/// Never substitutes zero for missing values or subtracts incompatible units.
/// When [includeDerived] is true, missing canonical 17-item body composition
/// metrics are derived via BIA for records that have body fat or impedance,
/// without ever overriding explicitly stored values in `extras`.
List<ComparisonMetric> compareRecords(
  BodyData data,
  Measurement a,
  Measurement b, {
  bool includeDerived = false,
}) {
  final result = <ComparisonMetric>[];
  final derivedA =
      includeDerived ? _deriveExtrasForComparison(data, a) : const <String, String>{};
  final derivedB =
      includeDerived ? _deriveExtrasForComparison(data, b) : const <String, String>{};

  void add(
    String name,
    NumericReading? x,
    NumericReading? y, {
    int decimals = 1,
    String? rawLeft,
    String? rawRight,
    bool derived = false,
  }) {
    double display(NumericReading v) =>
        v.unit == 'kg' ? data.displayWeight(v.value) : v.value;
    String displayUnit(NumericReading v) => v.unit == 'kg' ? data.unit : v.unit;
    String textWithUnit(NumericReading? v, String? raw) =>
        v == null
            ? (raw == null || raw.trim().isEmpty ? '—' : raw)
            : '${display(v).toStringAsFixed(decimals)}${displayUnit(v).isEmpty ? '' : ' ${displayUnit(v)}'}';
    String valueOnly(NumericReading? v, String? raw) =>
        v == null
            ? (raw == null || raw.trim().isEmpty ? '—' : raw)
            : display(v).toStringAsFixed(decimals);

    final compatible = x != null && y != null && x.unit == y.unit;
    final sharedUnit =
        compatible
            ? displayUnit(x)
            : (x != null && y == null)
            ? displayUnit(x)
            : (y != null && x == null)
            ? displayUnit(y)
            : '';

    result.add(
      ComparisonMetric(
        name,
        textWithUnit(x, rawLeft),
        textWithUnit(y, rawRight),
        compatible ? display(y) - display(x) : null,
        compatible ? displayUnit(x) : '',
        decimals,
        leftValue:
            (x != null && y != null && !compatible)
                ? textWithUnit(x, rawLeft)
                : valueOnly(x, rawLeft),
        rightValue:
            (x != null && y != null && !compatible)
                ? textWithUnit(y, rawRight)
                : valueOnly(y, rawRight),
        headerUnit: sharedUnit,
        derived: derived,
      ),
    );
  }

  add(
    '体重',
    NumericReading(a.kg, 'kg'),
    NumericReading(b.kg, 'kg'),
    decimals: 2,
  );
  NumericReading bmi(Measurement r) =>
      numericReading(r.extras['BMI'] ?? '') ??
      NumericReading(r.bmi(data.height), '');
  add('BMI', bmi(a), bmi(b));
  add(
    '体脂率',
    a.fat == null ? null : NumericReading(a.fat!, '%'),
    b.fat == null ? null : NumericReading(b.fat!, '%'),
  );

  final seenKeys = <String>{..._hiddenComparisonExtraKeys};

  for (final spec in canonicalComparisonMetrics) {
    final key = spec.key;
    final explicitA = a.extras[key];
    final explicitB = b.extras[key];
    final x = explicitA ?? derivedA[key];
    final y = explicitB ?? derivedB[key];
    if (x == null && y == null) continue;
    seenKeys.add(key);
    final isDerived =
        (explicitA == null && derivedA.containsKey(key)) ||
        (explicitB == null && derivedB.containsKey(key));
    add(
      key,
      numericReading(x ?? ''),
      numericReading(y ?? ''),
      rawLeft: x,
      rawRight: y,
      decimals: spec.decimals,
      derived: isDerived,
    );
  }

  final remainingKeys = {...a.extras.keys, ...b.extras.keys}
    ..removeAll(seenKeys);
  for (final key in remainingKeys) {
    final x = a.extras[key], y = b.extras[key];
    add(
      key,
      numericReading(x ?? ''),
      numericReading(y ?? ''),
      rawLeft: x,
      rawRight: y,
      decimals: key == '腰臀比' ? 2 : (key == '身体年龄' || key == '基础代谢率' ? 0 : 1),
    );
  }
  return result;
}
