import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'nutrition_core.dart';
import 'scale_bia.dart';

class RecordDetailPage extends StatefulWidget {
  final Measurement record;
  final BodyData data;
  final Future<Measurement?> Function(Measurement current)? onEdit;
  final Future<bool> Function(Measurement current)? onDelete;
  final VoidCallback? onCompare;

  const RecordDetailPage({
    super.key,
    required this.record,
    required this.data,
    this.onEdit,
    this.onDelete,
    this.onCompare,
  });

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

const _standardMetricOrder = <String>[
  '体重',
  'BMI',
  '体脂率',
  '脂肪量',
  '肌肉率',
  '肌肉量',
  '骨骼肌率',
  '骨量',
  '蛋白质',
  '蛋白量',
  '体水分',
  '含水量',
  '皮下脂肪',
  '内脏脂肪',
  '身体年龄',
  '基础代谢率',
  '去脂体重',
  '标准体重',
  '肥胖等级',
  '体型',
];

const _legacyAliases = <String, String>{
  '水分': '体水分',
  '水分率': '体水分',
  '体水分率': '体水分',
  '基础代谢': '基础代谢率',
  '内脏脂肪等级': '内脏脂肪',
  '皮下脂肪率': '皮下脂肪',
  '蛋白率': '蛋白质',
  '骨骼肌': '骨骼肌率',
};

const _massMetricKeys = <String>{
  '体重',
  '脂肪量',
  '肌肉量',
  '骨量',
  '蛋白量',
  '含水量',
  '去脂体重',
  '标准体重',
};

const _percentMetricKeys = <String>{
  '体脂率',
  '肌肉率',
  '骨骼肌率',
  '蛋白质',
  '体水分',
  '皮下脂肪',
};

class _ResolvedMetric {
  final String key;
  final String valueText;
  final String unitText;
  final double? evalValueKgOrRaw;
  final MetricBadgeLevel? badge;
  final bool isTextValue;

  const _ResolvedMetric({
    required this.key,
    required this.valueText,
    this.unitText = '',
    this.evalValueKgOrRaw,
    this.badge,
    this.isTextValue = false,
  });
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  late Measurement _record = widget.record;
  late BodyData _data = widget.data;
  bool _busy = false;

  bool get _editable =>
      _record.keepKey == null &&
      _record.healthKey == null &&
      widget.onEdit != null;

  bool get _deletable =>
      _record.keepKey == null &&
      _record.healthKey == null &&
      widget.onDelete != null;

  BiaBodyComposition? _deriveComposition() {
    final age = _data.ageAt(_record.time);
    final isMale = _data.isMale;
    final rawImp = _record.extras['电阻抗'];
    if (rawImp != null && age != null && isMale != null) {
      final m = RegExp(r'(\d+)').firstMatch(rawImp);
      final imp = m == null ? null : int.tryParse(m.group(1)!);
      if (imp != null && imp >= 120 && imp <= 1800) {
        final byImp = estimateBodyComposition(
          weightKg: _record.kg,
          heightCm: _data.height,
          impedanceOhm: imp,
          age: age,
          isMale: isMale,
        );
        if (byImp != null) return byImp;
      }
    }
    final fat = _record.fat;
    if (fat != null) {
      return estimateBodyCompositionFromFat(
        weightKg: _record.kg,
        heightCm: _data.height,
        fatPercent: fat,
        age: age,
        isMale: isMale,
      );
    }
    return null;
  }

  Map<String, String> _canonicalExtras() {
    final out = <String, String>{};
    for (final entry in _record.extras.entries) {
      final rawKey = entry.key.trim();
      final val = entry.value.trim();
      if (rawKey.isEmpty || val.isEmpty) continue;
      if (rawKey == '时间' ||
          rawKey == '体重' ||
          rawKey == 'BMI' ||
          rawKey == '体脂率' ||
          rawKey == kWeighStateExtraKey) {
        continue;
      }
      final canonical = _legacyAliases[rawKey] ?? rawKey;
      out.putIfAbsent(canonical, () => val);
    }
    return out;
  }

  List<_ResolvedMetric> _buildMetrics({
    required BodyData view,
    required bool english,
    required BiaBodyComposition? comp,
  }) {
    final stored = _canonicalExtras();
    final compExtras = comp?.toExtrasMap() ?? const <String, String>{};
    final age = _data.ageAt(_record.time);
    final isMale = _data.isMale;
    final hasAnyComposition =
        comp != null || stored.keys.any((k) => _standardMetricOrder.contains(k));

    final result = <_ResolvedMetric>[];

    String displayMass(double kg, {int decimals = 1}) =>
        view.displayWeight(kg).toStringAsFixed(decimals);

    for (final key in _standardMetricOrder) {
      if (key == '体重') {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: displayMass(_record.kg, decimals: 2),
            unitText: view.unit,
            evalValueKgOrRaw: _record.kg,
            badge: evaluateMetricBadge(
              key,
              _record.kg,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
        continue;
      }

      if (key == 'BMI') {
        final bmi = _record.bmi(_data.height);
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: bmi.toStringAsFixed(1),
            evalValueKgOrRaw: bmi,
            badge: evaluateMetricBadge(
              key,
              bmi,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
        continue;
      }

      if (key == '体脂率') {
        final fat = _record.fat ?? comp?.fatPercent;
        if (fat != null) {
          result.add(
            _ResolvedMetric(
              key: key,
              valueText: fat.toStringAsFixed(1),
              unitText: '%',
              evalValueKgOrRaw: fat,
              badge: evaluateMetricBadge(
                key,
                fat,
                weightKg: _record.kg,
                heightCm: _data.height,
                age: age,
                isMale: isMale,
              ),
            ),
          );
        } else {
          result.add(
            const _ResolvedMetric(key: '体脂率', valueText: '—'),
          );
        }
        continue;
      }

      if (key == '标准体重') {
        final raw = stored[key] ?? compExtras[key];
        final nr = raw == null ? null : numericReading(raw);
        final kg =
            nr?.value ??
            ((_data.isMale == false ? 21.0 : 22.0) *
                (_data.height / 100.0) *
                (_data.height / 100.0));
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: displayMass(kg),
            unitText: view.unit,
          ),
        );
        continue;
      }

      if (key == '肥胖等级') {
        final raw = stored[key] ?? compExtras[key];
        final bmi = _record.bmi(_data.height);
        final level =
            raw ??
            (bmi < 18.5
                ? '偏瘦'
                : bmi < 24.0
                ? '标准'
                : bmi < 28.0
                ? '偏胖'
                : '肥胖');
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: tr(context, level),
            isTextValue: true,
          ),
        );
        continue;
      }

      if (!hasAnyComposition) continue;

      final raw = stored[key] ?? compExtras[key];
      if (raw == null || raw.isEmpty) continue;

      if (key == '体型') {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: tr(context, raw),
            isTextValue: true,
          ),
        );
        continue;
      }

      final nr = numericReading(raw);
      if (nr == null) {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: tr(context, raw),
            isTextValue: true,
          ),
        );
        continue;
      }

      if (_massMetricKeys.contains(key)) {
        final kg = nr.value;
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: displayMass(kg),
            unitText: view.unit,
            evalValueKgOrRaw: kg,
            badge: evaluateMetricBadge(
              key,
              kg,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
      } else if (_percentMetricKeys.contains(key)) {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: nr.value.toStringAsFixed(1),
            unitText: '%',
            evalValueKgOrRaw: nr.value,
            badge: evaluateMetricBadge(
              key,
              nr.value,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
      } else if (key == '基础代谢率') {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: nr.value.round().toString(),
            unitText: 'kcal',
          ),
        );
      } else if (key == '身体年龄') {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: nr.value.round().toString(),
            badge: evaluateMetricBadge(
              key,
              nr.value,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
      } else if (key == '内脏脂肪') {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: nr.value.toStringAsFixed(1),
            badge: evaluateMetricBadge(
              key,
              nr.value,
              weightKg: _record.kg,
              heightCm: _data.height,
              age: age,
              isMale: isMale,
            ),
          ),
        );
      } else {
        result.add(
          _ResolvedMetric(
            key: key,
            valueText: nr.value.toStringAsFixed(nr.value % 1 == 0 ? 0 : 1),
            unitText: nr.unit,
          ),
        );
      }
    }

    // Include any extra vendor/spreadsheet keys not covered above (e.g. 电阻抗, 心率).
    final covered = _standardMetricOrder.toSet();
    for (final entry in stored.entries) {
      if (covered.contains(entry.key)) continue;
      if (entry.value == '--' || entry.value == '—') continue;
      if (entry.key == '电阻抗') {
        final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(entry.value);
        result.add(
          _ResolvedMetric(
            key: entry.key,
            valueText: m?.group(1) ?? entry.value,
            unitText: 'Ω',
          ),
        );
        continue;
      }
      if (entry.key == '心率') {
        final m = RegExp(r'(\d+)').firstMatch(entry.value);
        result.add(
          _ResolvedMetric(
            key: entry.key,
            valueText: m?.group(1) ?? entry.value,
            unitText: 'bpm',
          ),
        );
        continue;
      }
      final nr = numericReading(entry.value);
      if (nr != null && nr.unit == 'kg') {
        result.add(
          _ResolvedMetric(
            key: entry.key,
            valueText: displayMass(nr.value),
            unitText: view.unit,
          ),
        );
      } else {
        result.add(
          _ResolvedMetric(
            key: entry.key,
            valueText: localizedExtraValue(entry.value, english: english),
            isTextValue: nr == null,
          ),
        );
      }
    }

    return result;
  }

  List<Measurement> _recentTrendPoints() {
    final sorted =
        _data.allRecords.toList()..sort((a, b) => compareMeasurements(a, b));
    if (sorted.isEmpty) return [_record];
    final currentIdx = sorted.indexWhere((r) => r.id == _record.id);
    if (currentIdx < 0) {
      final tail = sorted.length > 6 ? sorted.sublist(sorted.length - 6) : sorted;
      return [...tail, _record]..sort((a, b) => compareMeasurements(a, b));
    }
    final end = math.min(sorted.length, currentIdx + 1);
    final start = math.max(0, end - 7);
    return sorted.sublist(start, end);
  }

  Measurement? _previousRecord() {
    final sorted =
        _data.allRecords.toList()..sort((a, b) => compareMeasurements(a, b));
    final idx = sorted.indexWhere((r) => r.id == _record.id);
    if (idx > 0) return sorted[idx - 1];
    final before =
        sorted.where((r) => r.id != _record.id && r.time.isBefore(_record.time));
    return before.isEmpty ? null : before.last;
  }

  IconData _iconForMetric(String key) => switch (key) {
    '体重' => CupertinoIcons.gauge,
    'BMI' => CupertinoIcons.chart_bar_alt_fill,
    '体脂率' => CupertinoIcons.percent,
    '脂肪量' => CupertinoIcons.drop,
    '肌肉率' => CupertinoIcons.flame,
    '肌肉量' => CupertinoIcons.sportscourt,
    '骨骼肌率' => CupertinoIcons.bolt,
    '骨量' => CupertinoIcons.hexagon,
    '蛋白质' => CupertinoIcons.circle_grid_hex,
    '蛋白量' => CupertinoIcons.cube_box,
    '体水分' => CupertinoIcons.drop_fill,
    '含水量' => CupertinoIcons.cloud_rain,
    '皮下脂肪' => CupertinoIcons.layers,
    '内脏脂肪' => CupertinoIcons.heart,
    '身体年龄' => CupertinoIcons.person,
    '基础代谢率' => CupertinoIcons.flame_fill,
    '去脂体重' => CupertinoIcons.person_crop_circle,
    '标准体重' => CupertinoIcons.checkmark_seal,
    '肥胖等级' => CupertinoIcons.smiley,
    '体型' => CupertinoIcons.person_2,
    '电阻抗' => CupertinoIcons.waveform_path,
    '心率' => CupertinoIcons.waveform_path_ecg,
    _ => CupertinoIcons.square_grid_2x2,
  };

  Color _iconColorForMetric(String key, AppPalette p) => switch (key) {
    '体重' || 'BMI' || '标准体重' => p.accentColor,
    '体脂率' || '脂肪量' || '皮下脂肪' => const Color(0xFF1E9BB5),
    '肌肉率' || '肌肉量' || '骨骼肌率' => const Color(0xFF22A06B),
    '体水分' || '含水量' => const Color(0xFF3B82F6),
    '蛋白质' || '蛋白量' => const Color(0xFF10B981),
    '基础代谢率' => const Color(0xFFF59E0B),
    '心率' => const Color(0xFFEF4444),
    _ => p.accentColor,
  };

  (String label, Color color) _badgeStyle(
    BuildContext context,
    MetricBadgeLevel level,
    AppPalette p,
  ) => switch (level) {
    MetricBadgeLevel.low => (tr(context, '偏低'), const Color(0xFF3B82F6)),
    MetricBadgeLevel.normal => (tr(context, '标准'), const Color(0xFF16A34A)),
    MetricBadgeLevel.optimal => (tr(context, '优'), const Color(0xFF0EA5E9)),
    MetricBadgeLevel.high => (tr(context, '偏高'), const Color(0xFFF59E0B)),
    MetricBadgeLevel.veryHigh => (
      tr(context, '严重偏高'),
      const Color(0xFFEF4444),
    ),
  };

  Future<void> _handleEdit() async {
    if (_busy || widget.onEdit == null) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.onEdit!(_record);
      if (updated != null && mounted) {
        setState(() {
          _record = updated;
          _data = _data.copyWith(
            records: [
              ..._data.records.where((r) => r.id != updated.id),
              updated,
            ],
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDelete() async {
    if (_busy || widget.onDelete == null) return;
    setState(() => _busy = true);
    try {
      final deleted = await widget.onDelete!(_record);
      if (deleted && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final english = isEnglish(context);
    final view = _data.forLanguage(english: english);
    final comp = _deriveComposition();
    final metrics = _buildMetrics(view: view, english: english, comp: comp);
    final prev = _previousRecord();
    final delta =
        prev == null
            ? null
            : view.displayWeight(_record.kg) - view.displayWeight(prev.kg);
    final points = _recentTrendPoints();

    final timeStr =
        _record.dateOnly
            ? tr(context, '仅日期')
            : '${_record.time.hour.toString().padLeft(2, '0')}:${_record.time.minute.toString().padLeft(2, '0')}';

    final sourceLabel =
        _record.keepKey != null
            ? tr(context, 'Keep 记录')
            : _record.healthKey != null
            ? tr(context, '系统记录')
            : _record.note.isNotEmpty
            ? ((_record.note == 'Fitdays 文件导入' ||
                    _record.note.startsWith('演示数据 ·') ||
                    _record.note.startsWith('蓝牙体脂秤 · '))
                ? tr(context, _record.note)
                : _record.note)
            : null;

    final weighStateLabel = _record.extras[kWeighStateExtraKey]?.trim();
    final hasWeighState =
        weighStateLabel != null && weighStateLabel.isNotEmpty;
    final goalWeightText =
        '${view.displayWeight(view.goal).toStringAsFixed(1)} ${view.unit}';
    final goalDiff =
        view.displayWeight(_record.kg) - view.displayWeight(view.goal);
    final goalReached = goalDiff.abs() < 0.05;

    final hasFullComposition =
        comp != null ||
        _record.extras.keys.any(
          (k) => k != '电阻抗' && k != '心率' && _standardMetricOrder.contains(k),
        );

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: Text(tr(context, '身体数据')),
        actions: [
          if (widget.onCompare != null)
            IconButton(
              key: const ValueKey('record-detail-compare'),
              tooltip: tr(context, '数据对比'),
              onPressed: _busy ? null : widget.onCompare,
              icon: const Icon(CupertinoIcons.arrow_right_arrow_left, size: 19),
            ),
          if (_editable)
            TextButton(
              key: const ValueKey('record-detail-edit'),
              onPressed: _busy ? null : _handleEdit,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(tr(context, '编辑')),
            ),
          if (_deletable)
            IconButton(
              key: const ValueKey('record-detail-delete'),
              tooltip: tr(context, '删除'),
              onPressed: _busy ? null : _handleDelete,
              icon: const Icon(
                CupertinoIcons.trash,
                size: 18,
                color: Colors.redAccent,
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          // Hero card: date, large weight, delta, goal banner, 7-point mini chart.
          Container(
            padding: const EdgeInsets.all(16),
            decoration: poiseCardDecoration(context, radius: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      dateLabel(_record.time),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.secondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      timeStr,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.secondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                if (sourceLabel != null || hasWeighState) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (sourceLabel != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.raised,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            sourceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: p.secondary),
                          ),
                        ),
                      if (hasWeighState)
                        Container(
                          key: const ValueKey('record-detail-weigh-state'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.accentColor.withValues(
                              alpha: isDark ? .18 : .12,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tr(context, weighStateLabel),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.accentColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              view.displayWeight(_record.kg).toStringAsFixed(2),
                              key: const ValueKey('record-detail-weight'),
                              style: TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.0,
                                color: p.text,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              view.unit,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (delta != null) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (delta < -0.05
                                  ? const Color(0xFF16A34A)
                                  : delta > 0.05
                                  ? const Color(0xFFF59E0B)
                                  : p.secondary)
                              .withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (delta.abs() >= 0.05)
                              Icon(
                                delta < 0
                                    ? CupertinoIcons.arrow_down
                                    : CupertinoIcons.arrow_up,
                                size: 11,
                                color:
                                    delta < 0
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFFF59E0B),
                              ),
                            if (delta.abs() >= 0.05) const SizedBox(width: 3),
                            Text(
                              '${delta.abs().toStringAsFixed(2)} ${view.unit}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    delta < -0.05
                                        ? const Color(0xFF16A34A)
                                        : delta > 0.05
                                        ? const Color(0xFFF59E0B)
                                        : p.secondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentColor.withValues(alpha: isDark ? .14 : .08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.scope,
                        size: 16,
                        color: p.accentColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(context, '体重目标：$goalWeightText'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          goalReached
                              ? tr(context, '已达标')
                              : tr(
                                context,
                                '距目标 ${goalDiff.abs().toStringAsFixed(1)} ${view.unit}',
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: p.accentColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 118,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _MiniTrendPainter(
                      points:
                          points
                              .map(
                                (r) => (
                                  label:
                                      '${r.time.month.toString().padLeft(2, '0')}/${r.time.day.toString().padLeft(2, '0')}',
                                  value: view.displayWeight(r.kg),
                                  active: r.id == _record.id,
                                ),
                              )
                              .toList(),
                      goal: view.displayWeight(view.goal),
                      accentColor: p.accentColor,
                      lineColor: p.line,
                      labelColor: p.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Section title: 测量详情
          Row(
            children: [
              Icon(CupertinoIcons.square_grid_2x2, size: 17, color: p.text),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(context, '测量详情'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              if (_record.keepKey != null || _record.healthKey != null)
                Icon(CupertinoIcons.lock, size: 14, color: p.secondary),
            ],
          ),
          const SizedBox(height: 10),
          // 3-column metrics grid
          LayoutBuilder(
            builder: (context, constraints) {
              const cols = 3;
              const spacing = 8.0;
              final cardWidth =
                  (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final m in metrics)
                    SizedBox(
                      width: cardWidth,
                      child: _metricTile(context, p, m, isDark: isDark),
                    ),
                ],
              );
            },
          ),
          if (!hasFullComposition) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: poiseCardDecoration(context, radius: 14),
              child: Row(
                children: [
                  Icon(CupertinoIcons.info, size: 16, color: p.accentColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(context, '补充体脂率或赤脚使用蓝牙体脂秤可查看全部 20 项体成分指标'),
                      style: TextStyle(fontSize: 12, color: p.secondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (comp != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: poiseCardDecoration(context, radius: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        CupertinoIcons.scope,
                        size: 16,
                        color: p.accentColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr(context, '推荐目标体重'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                      ),
                      Text(
                        '${view.displayWeight(comp.recommendedWeightKg).toStringAsFixed(1)} ${view.unit}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, thickness: .6, color: p.line),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _controlColumn(
                          context,
                          p,
                          '体重控制',
                          comp.weightControlKg,
                          view,
                        ),
                      ),
                      Expanded(
                        child: _controlColumn(
                          context,
                          p,
                          '脂肪控制',
                          comp.fatControlKg,
                          view,
                        ),
                      ),
                      Expanded(
                        child: _controlColumn(
                          context,
                          p,
                          '肌肉控制',
                          comp.muscleControlKg,
                          view,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (_record.keepKey != null) ...[
            const SizedBox(height: 12),
            Text(
              tr(context, 'Keep 仅提供日期，未提供测量时间。在 Keep 中修改后，可重新读取并更新此处记录。'),
              style: TextStyle(fontSize: 11.5, color: p.secondary),
            ),
          ] else if (_record.healthKey != null) ...[
            const SizedBox(height: 12),
            Text(
              tr(context, '系统记录请在来源 App 中修改，再到健康数据页重新同步。'),
              style: TextStyle(fontSize: 11.5, color: p.secondary),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            tr(context, '声明：体成分数据基于身高、体重及生物阻抗模型估算，仅供个人健康趋势参考，不作为医疗诊断依据。'),
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              color: p.secondary.withValues(alpha: .85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricTile(
    BuildContext context,
    AppPalette p,
    _ResolvedMetric m, {
    required bool isDark,
  }) {
    final iconColor = _iconColorForMetric(m.key, p);
    final badge = m.badge == null ? null : _badgeStyle(context, m.badge!, p);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: poiseCardDecoration(context, radius: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_iconForMetric(m.key), size: 17, color: iconColor),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              tr(context, m.key),
              maxLines: 1,
              style: TextStyle(fontSize: 11.5, color: p.secondary),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  m.valueText,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: m.isTextValue ? 15 : 17.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (m.unitText.isNotEmpty) ...[
                  const SizedBox(width: 1.5),
                  Text(
                    m.unitText,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: p.secondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (badge != null) ...[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: badge.$2.withValues(alpha: isDark ? .18 : .10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: badge.$2,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      badge.$1,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: badge.$2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _controlColumn(
    BuildContext context,
    AppPalette p,
    String label,
    double kgDelta,
    BodyData view,
  ) {
    final display = view.displayWeight(kgDelta);
    final text =
        display.abs() < 0.05
            ? '--'
            : '${display > 0 ? '+' : ''}${display.toStringAsFixed(1)} ${view.unit}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            tr(context, label),
            maxLines: 1,
            style: TextStyle(fontSize: 11.5, color: p.secondary),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniTrendPainter extends CustomPainter {
  final List<({String label, double value, bool active})> points;
  final double goal;
  final Color accentColor;
  final Color lineColor;
  final Color labelColor;

  const _MiniTrendPainter({
    required this.points,
    required this.goal,
    required this.accentColor,
    required this.lineColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const leftPad = 6.0;
    const rightPad = 36.0;
    const topPad = 8.0;
    const bottomPad = 20.0;
    final chartW = math.max(1.0, size.width - leftPad - rightPad);
    final chartH = math.max(1.0, size.height - topPad - bottomPad);

    var minV = goal;
    var maxV = goal;
    for (final pt in points) {
      minV = math.min(minV, pt.value);
      maxV = math.max(maxV, pt.value);
    }
    final spread = math.max(1.2, (maxV - minV) * 0.35);
    minV -= spread;
    maxV += spread;
    final range = math.max(0.5, maxV - minV);

    double yFor(double v) => topPad + ((maxV - v) / range) * chartH;
    double xFor(int i) =>
        points.length == 1
            ? leftPad + chartW * 0.5
            : leftPad + (i / (points.length - 1)) * chartW;

    // Horizontal grid & right Y-axis labels
    final gridPaint =
        Paint()
          ..color = lineColor.withValues(alpha: .65)
          ..strokeWidth = 0.6;
    for (var i = 0; i <= 2; i++) {
      final v = minV + (range * i / 2);
      final y = yFor(v);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: v.toStringAsFixed(0),
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 9.5,
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad + chartW + 5, y - tp.height / 2));
    }

    // Dashed goal line
    final goalY = yFor(goal);
    final dashPaint =
        Paint()
          ..color = accentColor.withValues(alpha: .75)
          ..strokeWidth = 1.2;
    for (var x = leftPad; x < leftPad + chartW; x += 7) {
      canvas.drawLine(
        Offset(x, goalY),
        Offset(math.min(x + 4, leftPad + chartW), goalY),
        dashPaint,
      );
    }

    // Trend line
    final linePaint =
        Paint()
          ..color = accentColor
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = Offset(xFor(i), yFor(points[i].value));
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    if (points.length > 1) canvas.drawPath(path, linePaint);

    // Points & X-axis labels
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final center = Offset(xFor(i), yFor(pt.value));
      if (pt.active) {
        canvas.drawCircle(
          center,
          7.0,
          Paint()..color = accentColor.withValues(alpha: .20),
        );
        canvas.drawCircle(center, 3.6, Paint()..color = accentColor);
      } else {
        canvas.drawCircle(center, 3.2, Paint()..color = Colors.white);
        canvas.drawCircle(
          center,
          3.2,
          Paint()
            ..color = accentColor
            ..strokeWidth = 1.6
            ..style = PaintingStyle.stroke,
        );
      }

      if (i == 0 || i == points.length - 1 || pt.active || points.length <= 4) {
        final tp = TextPainter(
          text: TextSpan(
            text: pt.label,
            style: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: 9.5,
              fontWeight: pt.active ? FontWeight.w700 : FontWeight.w400,
              color: pt.active ? accentColor : labelColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final dx = (center.dx - tp.width / 2).clamp(
          0.0,
          math.max(0.0, size.width - rightPad - tp.width),
        ).toDouble();
        tp.paint(canvas, Offset(dx, size.height - tp.height - 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniTrendPainter oldDelegate) =>
      oldDelegate.goal != goal ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.points.length != points.length ||
      oldDelegate.points.lastOrNull?.value != points.lastOrNull?.value;
}
