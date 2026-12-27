import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'ai_service.dart';
import 'annual_report.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'poise_charts.dart';

enum AiChartType { line, dualLine, monthlyBar, annualSummary }

class AiChartSpec {
  final String id;
  final AiChartType type;
  final String title;
  final String subtitle;
  final String metric;
  final String? secondaryMetric;
  final int? rangeDays; // 0 => all history, null => fallback to chat range
  final String? startDate;
  final String? endDate;
  final bool showGoal;
  final int? year;
  final String reflection;

  const AiChartSpec({
    required this.id,
    required this.type,
    required this.title,
    this.subtitle = '',
    required this.metric,
    this.secondaryMetric,
    this.rangeDays,
    this.startDate,
    this.endDate,
    this.showGoal = true,
    this.year,
    this.reflection = '',
  });
}

class MonthlyBarPoint {
  final int year;
  final int month;
  final double avg;
  final int count;

  const MonthlyBarPoint({
    required this.year,
    required this.month,
    required this.avg,
    required this.count,
  });

  String get shortLabel => '${month.toString()}月';
  String get enShortLabel {
    const m = [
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
    return m[(month - 1).clamp(0, 11)];
  }

  String get fullLabel => '$year-${month.toString().padLeft(2, '0')}';
}

class ResolvedChartSeries {
  final String canonicalKey;
  final String label;
  final String unit;
  final List<TrendEntry> points;
  final List<MonthlyBarPoint> monthlyAverages;
  final DateTime windowStart;
  final DateTime windowEnd;

  const ResolvedChartSeries({
    required this.canonicalKey,
    required this.label,
    required this.unit,
    required this.points,
    required this.monthlyAverages,
    required this.windowStart,
    required this.windowEnd,
  });

  bool get isEmpty => points.isEmpty;
  double? get first => points.isEmpty ? null : points.first.value;
  double? get latest => points.isEmpty ? null : points.last.value;
  double? get delta =>
      points.length > 1 ? points.last.value - points.first.value : null;
  double? get minVal =>
      points.isEmpty ? null : points.map((p) => p.value).reduce(math.min);
  double? get maxVal =>
      points.isEmpty ? null : points.map((p) => p.value).reduce(math.max);
}

List<AiChartSpec> parseChartsJson(String raw, {int startIndex = 0}) {
  if (raw.trim().isEmpty) return const [];
  dynamic decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    final objStart = raw.indexOf('{');
    final objEnd = raw.lastIndexOf('}');
    final arrStart = raw.indexOf('[');
    final arrEnd = raw.lastIndexOf(']');
    if (objStart != -1 && objEnd > objStart) {
      try {
        decoded = jsonDecode(raw.substring(objStart, objEnd + 1));
      } catch (_) {}
    }
    if (decoded == null && arrStart != -1 && arrEnd > arrStart) {
      try {
        decoded = jsonDecode(raw.substring(arrStart, arrEnd + 1));
      } catch (_) {}
    }
  }

  List<dynamic>? rawList;
  if (decoded is List) {
    rawList = decoded;
  } else if (decoded is Map<String, dynamic>) {
    if (decoded['charts'] is List) {
      rawList = decoded['charts'] as List;
    } else if (decoded['items'] is List) {
      rawList = decoded['items'] as List;
    } else if (decoded['type'] != null || decoded['metric'] != null) {
      rawList = [decoded];
    }
  }
  if (rawList == null) return const [];

  final results = <AiChartSpec>[];
  for (final item in rawList) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final spec = _parseSingleChart(map, startIndex + results.length);
    if (spec != null) {
      results.add(spec);
      if (results.length >= 3) break;
    }
  }
  return results;
}

AiChartSpec? _parseSingleChart(Map<String, dynamic> map, int index) {
  final rawType = (map['type']?.toString() ?? 'line').trim().toLowerCase();
  final AiChartType type;
  if (rawType == 'annual_summary' ||
      rawType == 'annual' ||
      rawType == 'year_in_review' ||
      rawType == 'annual_poster') {
    type = AiChartType.annualSummary;
  } else if (rawType == 'dual_line' ||
      rawType == 'dualline' ||
      rawType == 'dual' ||
      rawType == 'compare') {
    type = AiChartType.dualLine;
  } else if (rawType == 'monthly_bar' ||
      rawType == 'monthlybar' ||
      rawType == 'bar' ||
      rawType == 'monthly') {
    type = AiChartType.monthlyBar;
  } else if (rawType == 'line' || rawType == 'trend' || rawType.isEmpty) {
    type = AiChartType.line;
  } else {
    return null;
  }

  final rawMetric = (map['metric'] ?? map['primaryMetric'] ?? 'weight')
      .toString()
      .trim();
  if (rawMetric.isEmpty) return null;
  final metric = canonicalMetricKey(rawMetric);

  final rawSecondary = (map['secondaryMetric'] ?? map['compareMetric'])
      ?.toString()
      .trim();
  final secondary =
      rawSecondary != null && rawSecondary.isNotEmpty
          ? canonicalMetricKey(rawSecondary)
          : (type == AiChartType.dualLine && metric != 'fat' ? 'fat' : null);

  final rawTitle = (map['title'] ?? '').toString().trim();
  final title =
      rawTitle.isNotEmpty
          ? (rawTitle.length > 60 ? rawTitle.substring(0, 60) : rawTitle)
          : metric;

  final rawSub = (map['subtitle'] ?? '').toString().trim();
  final subtitle = rawSub.length > 80 ? rawSub.substring(0, 80) : rawSub;

  int? rangeDays;
  final rawRange = map['rangeDays'] ?? map['days'] ?? map['range'];
  if (rawRange is num) {
    final r = rawRange.round();
    rangeDays = r <= 0 ? 0 : r.clamp(3, 3650);
  } else if (rawRange is String) {
    final lower = rawRange.trim().toLowerCase();
    if (lower == 'all' || lower == 'all_time' || lower == '全部') {
      rangeDays = 0;
    } else {
      final parsed = int.tryParse(lower);
      if (parsed != null) {
        rangeDays = parsed <= 0 ? 0 : parsed.clamp(3, 3650);
      }
    }
  }

  final rawStart = _validIsoDate(map['startDate']?.toString());
  final rawEnd = _validIsoDate(map['endDate']?.toString());

  final showGoal =
      map['showGoal'] is bool ? map['showGoal'] as bool : metric == 'weight';

  int? year;
  final rawYear = map['year'];
  if (rawYear is num) {
    final y = rawYear.round();
    if (y >= 1900 && y <= 2200) year = y;
  } else if (rawYear is String) {
    final y = int.tryParse(rawYear.trim());
    if (y != null && y >= 1900 && y <= 2200) year = y;
  }
  final rawRef = (map['reflection'] ?? map['summary'] ?? '').toString().trim();
  final reflection = rawRef.length > 220 ? rawRef.substring(0, 220) : rawRef;

  return AiChartSpec(
    id: 'chart-$index',
    type: type == AiChartType.dualLine && secondary == null
        ? AiChartType.line
        : type,
    title: title,
    subtitle: subtitle,
    metric: metric,
    secondaryMetric: secondary,
    rangeDays: rangeDays,
    startDate: rawStart,
    endDate: rawEnd,
    showGoal: showGoal,
    year: year,
    reflection: reflection,
  );
}

String canonicalMetricKey(String raw) {
  final t = raw.trim();
  final lower = t.toLowerCase();
  if (lower == 'weight' || lower == '体重' || lower == 'body_weight') {
    return 'weight';
  }
  if (lower == 'fat' ||
      lower == 'body_fat' ||
      lower == 'bodyfat' ||
      lower == '体脂' ||
      lower == '体脂率') {
    return 'fat';
  }
  if (lower == 'bmi') {
    return 'bmi';
  }
  return t;
}

String? _validIsoDate(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(trimmed);
  if (m == null) return null;
  final y = int.tryParse(m.group(1)!);
  final mo = int.tryParse(m.group(2)!);
  final d = int.tryParse(m.group(3)!);
  if (y == null || mo == null || d == null) return null;
  final dt = DateTime(y, mo, d);
  if (dt.year != y || dt.month != mo || dt.day != d) return null;
  return dateLabel(dt);
}

DateTime? _parseIsoDate(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

(DateTime start, DateTime end) resolveChartWindow({
  required BodyData data,
  required AiChartSpec spec,
  required int fallbackRangeDays,
  DateTime? now,
}) {
  final anchor = dayOf(now ?? DateTime.now());
  final explicitStart = _parseIsoDate(spec.startDate);
  final explicitEnd = _parseIsoDate(spec.endDate);
  if (explicitStart != null &&
      explicitEnd != null &&
      !explicitStart.isAfter(explicitEnd)) {
    return (explicitStart, explicitEnd);
  }
  final end = explicitEnd ?? anchor;
  final effRange = spec.rangeDays ?? fallbackRangeDays;
  if (effRange == 0) {
    final all = data.allRecords;
    if (all.isNotEmpty) {
      var earliest = dayOf(all.first.time);
      for (final r in all) {
        final d = dayOf(r.time);
        if (d.isBefore(earliest)) earliest = d;
      }
      if (!earliest.isAfter(end)) {
        return (earliest, end);
      }
    }
    return (DateTime(end.year, end.month, end.day - 364), end);
  }
  final start =
      explicitStart ??
      DateTime(end.year, end.month, end.day - math.max(1, effRange - 1));
  return (start, end);
}

ResolvedChartSeries resolveChartSeries({
  required BodyData data,
  required AiChartSpec spec,
  required String metricKey,
  required int fallbackRangeDays,
  required bool english,
  DateTime? now,
}) {
  final viewData = data.forLanguage(english: english);
  final (start, end) = resolveChartWindow(
    data: viewData,
    spec: spec,
    fallbackRangeDays: fallbackRangeDays,
    now: now,
  );
  final canonical = canonicalMetricKey(metricKey);

  List<TrendEntry> points;
  String label;
  String unit;

  if (canonical == 'weight') {
    points = viewData.trend(0, start, end);
    label = english ? 'Weight' : '体重';
    unit = viewData.unit;
  } else if (canonical == 'fat') {
    points = viewData.trend(1, start, end);
    label = english ? 'Body fat' : '体脂率';
    unit = '%';
  } else if (canonical == 'bmi') {
    points = viewData.trend(2, start, end);
    label = 'BMI';
    unit = '';
  } else {
    final matchedKey = _matchExtraKey(viewData.extraMetricKeys, canonical);
    if (matchedKey != null) {
      points = viewData.extraTrend(matchedKey, start, end);
      label = localizedMetricLabel(matchedKey, english: english);
      unit = localizedUnit(viewData.extraUnit(matchedKey), english: english);
    } else {
      points = const [];
      label = localizedMetricLabel(canonical, english: english);
      unit = '';
    }
  }

  final monthly = _computeMonthlyAverages(points);
  return ResolvedChartSeries(
    canonicalKey: canonical,
    label: label,
    unit: unit,
    points: points,
    monthlyAverages: monthly,
    windowStart: start,
    windowEnd: end,
  );
}

String? _matchExtraKey(List<String> keys, String candidate) {
  if (keys.contains(candidate)) return candidate;
  final lower = candidate.toLowerCase();
  for (final k in keys) {
    if (k.toLowerCase() == lower) return k;
  }
  for (final k in keys) {
    final kl = k.toLowerCase();
    if (kl.contains(lower) || lower.contains(kl)) return k;
  }
  return null;
}

List<MonthlyBarPoint> _computeMonthlyAverages(List<TrendEntry> points) {
  if (points.isEmpty) return const [];
  final grouped = <String, List<double>>{};
  final ymMap = <String, (int year, int month)>{};
  for (final p in points) {
    final key = '${p.time.year}-${p.time.month.toString().padLeft(2, '0')}';
    grouped.putIfAbsent(key, () => <double>[]).add(p.value);
    ymMap[key] = (p.time.year, p.time.month);
  }
  final sortedKeys = grouped.keys.toList()..sort();
  final clipped =
      sortedKeys.length > 12
          ? sortedKeys.sublist(sortedKeys.length - 12)
          : sortedKeys;
  return [
    for (final k in clipped)
      MonthlyBarPoint(
        year: ymMap[k]!.$1,
        month: ymMap[k]!.$2,
        avg: grouped[k]!.reduce((a, b) => a + b) / grouped[k]!.length,
        count: grouped[k]!.length,
      ),
  ];
}

List<PoiseBarDatum> _toBarData(
  List<MonthlyBarPoint> monthly, {
  required bool english,
}) => [
  for (final m in monthly)
    PoiseBarDatum(
      shortLabel: english ? m.enShortLabel : m.shortLabel,
      fullLabel: m.fullLabel,
      value: m.avg,
      count: m.count,
    ),
];

String _actualSpanLabel(ResolvedChartSeries primary) {
  if (primary.points.isEmpty) {
    return '${dateLabel(primary.windowStart)} – ${dateLabel(primary.windowEnd)}';
  }
  final s = dateLabel(primary.points.first.time).replaceAll('-', '.');
  final e = dateLabel(primary.points.last.time).replaceAll('-', '.');
  return s == e ? s : '$s – $e';
}

PoiseSharePoster buildPoiseSharePoster({
  required BuildContext context,
  required AiChartSpec spec,
  required BodyData data,
  required int fallbackRangeDays,
  required bool dark,
  bool interactive = false,
  DateTime? now,
}) {
  final english = isEnglish(context);
  final viewData = data.forLanguage(english: english);
  final cp = PoiseChartPalette.fromBrightness(
    dark ? Brightness.dark : Brightness.light,
  );
  final primary = resolveChartSeries(
    data: viewData,
    spec: spec,
    metricKey: spec.metric,
    fallbackRangeDays: fallbackRangeDays,
    english: english,
    now: now,
  );
  final secondary =
      spec.type == AiChartType.dualLine && spec.secondaryMetric != null
          ? resolveChartSeries(
            data: viewData,
            spec: spec,
            metricKey: spec.secondaryMetric!,
            fallbackRangeDays: fallbackRangeDays,
            english: english,
            now: now,
          )
          : null;

  final displayTitle =
      spec.title == spec.metric || spec.title == primary.canonicalKey
          ? (spec.type == AiChartType.monthlyBar
              ? '${primary.label} · ${tr(context, '按月均值')}'
              : primary.label)
          : (english
              ? localizedMetricLabel(spec.title, english: true)
              : spec.title);

  final goalVal = viewData.displayWeight(viewData.goal);
  final delta = primary.delta;
  final heroValue =
      delta != null && delta.abs() >= 0.05
          ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}'
          : (primary.latest?.toStringAsFixed(1) ?? '—');
  final heroUnit = primary.unit;

  final spanLabel = _actualSpanLabel(primary);
  final startText =
      primary.first != null
          ? formatPoiseValue(primary.first!, unit: primary.unit)
          : '—';
  final latestText =
      primary.latest != null
          ? formatPoiseValue(primary.latest!, unit: primary.unit)
          : '—';
  final subtitleText =
      primary.points.length >= 2
          ? '$startText → $latestText · ${tr(context, '${primary.points.length} 天记录')}'
              .replaceAll('→', english ? 'to' : '至')
          : tr(context, '${primary.points.length} 天记录');

  final stats = <({String label, String value})>[
    (
      label:
          primary.canonicalKey == 'weight'
              ? tr(context, '当前体重')
              : tr(context, '最新'),
      value: latestText,
    ),
    if (secondary != null && !secondary.isEmpty)
      (
        label: secondary.label,
        value: formatPoiseValue(secondary.latest!, unit: secondary.unit),
      )
    else
      (
        label: tr(context, '最低'),
        value:
            primary.minVal != null
                ? formatPoiseValue(primary.minVal!, unit: primary.unit)
                : '—',
      ),
    if (primary.canonicalKey == 'weight' && primary.latest != null)
      (
        label: tr(context, '距目标'),
        value:
            (primary.latest! - goalVal).abs() < 0.05
                ? tr(context, '已达标')
                : formatPoiseValue(
                  (primary.latest! - goalVal).abs(),
                  unit: primary.unit,
                ),
      )
    else
      (
        label: tr(context, '记录天数'),
        value: '${primary.points.length}',
      ),
  ];

  final Widget chartWidget;
  if (spec.type == AiChartType.monthlyBar &&
      primary.monthlyAverages.isNotEmpty) {
    chartWidget = PoiseMonthlyBarCanvas(
      bars: _toBarData(primary.monthlyAverages, english: english),
      unit: primary.unit,
      english: english,
      palette: cp,
      interactive: interactive,
    );
  } else if (secondary != null && !secondary.isEmpty) {
    chartWidget = PoiseDualTrackCanvas(
      primaryPoints: primary.points,
      primaryLabel: primary.label,
      primaryUnit: primary.unit,
      secondaryPoints: secondary.points,
      secondaryLabel: secondary.label,
      secondaryUnit: secondary.unit,
      palette: cp,
      interactive: interactive,
    );
  } else {
    chartWidget = PoiseTrendCanvas(
      points: primary.points,
      unit: primary.unit,
      goalValue:
          spec.showGoal && primary.canonicalKey == 'weight' ? goalVal : null,
      english: english,
      palette: cp,
      interactive: interactive,
      showCallouts: true,
    );
  }

  return PoiseSharePoster(
    title: displayTitle,
    dateRangeLabel: spanLabel,
    heroValue: heroValue,
    heroUnit: heroUnit,
    subtitleText: subtitleText,
    stats: stats,
    chart: chartWidget,
    dark: dark,
  );
}

Future<void> presentChartSaveResult({
  required BuildContext context,
  required bool savedToGallery,
  required bool unsupportedPlatform,
  required Uint8List pngBytes,
}) async {
  if (!context.mounted) return;
  if (savedToGallery) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr(context, '已保存高清图表到系统相册（Pictures/Poise）'))),
      );
    return;
  }
  if (unsupportedPlatform) {
    await showDialog<void>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(tr(c, '图表预览')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 420,
                    maxHeight: 420,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(pngBytes, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr(c, '右键或长按图片可保存到本地'),
                  style: TextStyle(
                    fontSize: 12,
                    color: paletteOf(c).secondary,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(c, '关闭')),
              ),
            ],
          ),
    );
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(context, '保存图表失败，请重试'))));
}

Future<void> presentChartShareResult({
  required BuildContext context,
  required bool openedShareSheet,
  required bool unsupportedPlatform,
  required Uint8List pngBytes,
}) async {
  if (!context.mounted) return;
  if (openedShareSheet) return;
  if (unsupportedPlatform) {
    await presentChartSaveResult(
      context: context,
      savedToGallery: false,
      unsupportedPlatform: true,
      pngBytes: pngBytes,
    );
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(tr(context, '分享失败，请先保存到相册后再分享'))),
    );
}

Future<void> _showMultiImagePreviewDialog(
  BuildContext context,
  List<({Uint8List bytes, String fileName})> images,
) async {
  if (images.isEmpty) return;
  final controller = PageController();
  var index = 0;
  try {
    await showDialog<void>(
      context: context,
      builder:
          (c) => StatefulBuilder(
            builder: (c, setDialogState) {
              void jumpTo(int target) {
                final clamped = target.clamp(0, images.length - 1);
                setDialogState(() => index = clamped);
                if (controller.hasClients) {
                  controller.animateToPage(
                    clamped,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                  );
                }
              }

              return AlertDialog(
                title: Text(tr(c, '套图预览')),
                content: SizedBox(
                  width: 340,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 340,
                          maxHeight: 400,
                        ),
                        child: AspectRatio(
                          aspectRatio: 3 / 4,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: PageView.builder(
                              controller: controller,
                              itemCount: images.length,
                              onPageChanged:
                                  (v) => setDialogState(() => index = v),
                              itemBuilder:
                                  (_, i) => Image.memory(
                                    images[i].bytes,
                                    fit: BoxFit.contain,
                                  ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed:
                                index > 0 ? () => jumpTo(index - 1) : null,
                            icon: const Icon(CupertinoIcons.chevron_left),
                            visualDensity: VisualDensity.compact,
                          ),
                          Text(
                            tr(c, '第 ${index + 1} / ${images.length} 张'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: paletteOf(c).text,
                            ),
                          ),
                          IconButton(
                            onPressed:
                                index < images.length - 1
                                    ? () => jumpTo(index + 1)
                                    : null,
                            icon: const Icon(CupertinoIcons.chevron_right),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(c, '右键或长按图片可保存到本地'),
                        style: TextStyle(
                          fontSize: 12,
                          color: paletteOf(c).secondary,
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(tr(c, '关闭')),
                  ),
                ],
              );
            },
          ),
    );
  } finally {
    controller.dispose();
  }
}

Future<void> presentChartBatchSaveResult({
  required BuildContext context,
  required int savedCount,
  required bool unsupportedPlatform,
  required List<({Uint8List bytes, String fileName})> images,
}) async {
  if (!context.mounted) return;
  if (savedCount > 0) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr(context, '已保存 $savedCount 张年度套图到相册（Pictures/Poise）')),
        ),
      );
    return;
  }
  if (unsupportedPlatform && images.isNotEmpty) {
    await _showMultiImagePreviewDialog(context, images);
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(context, '保存图表失败，请重试'))));
}

Future<void> presentChartBatchShareResult({
  required BuildContext context,
  required bool openedShareSheet,
  required bool unsupportedPlatform,
  required List<({Uint8List bytes, String fileName})> images,
}) async {
  if (!context.mounted) return;
  if (openedShareSheet) return;
  if (unsupportedPlatform && images.isNotEmpty) {
    await _showMultiImagePreviewDialog(context, images);
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(tr(context, '分享失败，请先保存到相册后再分享'))),
    );
}

Future<void> showPoisePosterSheet({
  required BuildContext context,
  required AiChartSpec spec,
  required BodyData data,
  required int fallbackRangeDays,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSavePng,
  Future<void> Function(Uint8List pngBytes, String fileName)? onSharePng,
}) async {
  final repaintKey = GlobalKey();
  var posterDark = Theme.of(context).brightness == Brightness.dark;
  String? activeAction;

  await showDialog<void>(
    context: context,
    useSafeArea: true,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (c, setModalState) {
          final p = paletteOf(c);
          final exporting = activeAction != null;
          Future<void> handleExport({required bool share}) async {
            if (exporting) return;
            final boundary =
                repaintKey.currentContext?.findRenderObject()
                    as RenderRepaintBoundary?;
            if (boundary == null) return;
            setModalState(() => activeAction = share ? 'share' : 'save');
            try {
              final image = await boundary.toImage(pixelRatio: 3.0);
              try {
                final byteData = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                if (byteData == null) return;
                final bytes = byteData.buffer.asUint8List();
                final stamp = DateTime.now().millisecondsSinceEpoch;
                final fileName = 'poise_poster_${spec.metric}_$stamp.png'
                    .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
                if (share && onSharePng != null) {
                  await onSharePng(bytes, fileName);
                } else {
                  if (c.mounted) Navigator.pop(c);
                  await onSavePng(bytes, fileName);
                }
              } finally {
                image.dispose();
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.maybeOf(context)
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          context,
                          share ? '分享失败，请先保存到相册后再分享' : '保存图表失败，请重试',
                        ),
                      ),
                    ),
                  );
              }
            } finally {
              if (c.mounted) {
                setModalState(() => activeAction = null);
              }
            }
          }

          return Dialog(
            backgroundColor: p.surface,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 20,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: p.line, width: .7),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(c, '导出海报'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            textStyle: const TextStyle(fontSize: 11.5),
                          ),
                          segments: [
                            ButtonSegment<bool>(
                              value: true,
                              label: Text(tr(c, '深色')),
                            ),
                            ButtonSegment<bool>(
                              value: false,
                              label: Text(tr(c, '浅色')),
                            ),
                          ],
                          selected: {posterDark},
                          onSelectionChanged:
                              exporting
                                  ? null
                                  : (v) => setModalState(
                                    () => posterDark = v.first,
                                  ),
                        ),
                        if (onSharePng != null) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                exporting ? null : () => Navigator.pop(c),
                            icon: const Icon(CupertinoIcons.xmark, size: 17),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: 360,
                        height: 480,
                        child: RepaintBoundary(
                          key: repaintKey,
                          child: buildPoiseSharePoster(
                            context: c,
                            spec: spec,
                            data: data,
                            fallbackRangeDays: fallbackRangeDays,
                            dark: posterDark,
                            interactive: false,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children:
                          onSharePng != null
                              ? [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    key: const ValueKey(
                                      'ai-poster-save-confirm',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                    ),
                                    onPressed:
                                        exporting
                                            ? null
                                            : () => handleExport(share: false),
                                    icon:
                                        activeAction == 'save'
                                            ? SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: p.accentColor,
                                              ),
                                            )
                                            : const Icon(
                                              CupertinoIcons.arrow_down_to_line,
                                              size: 16,
                                            ),
                                    label: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        tr(
                                          c,
                                          activeAction == 'save'
                                              ? '保存中…'
                                              : '保存相册',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton.icon(
                                    key: const ValueKey('ai-poster-share-btn'),
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                    ),
                                    onPressed:
                                        exporting
                                            ? null
                                            : () => handleExport(share: true),
                                    icon:
                                        activeAction == 'share'
                                            ? SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: p.onAccent,
                                              ),
                                            )
                                            : const Icon(
                                              CupertinoIcons.share,
                                              size: 16,
                                            ),
                                    label: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        tr(
                                          c,
                                          activeAction == 'share'
                                              ? '准备中…'
                                              : '直接分享',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ]
                              : [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed:
                                        exporting
                                            ? null
                                            : () => Navigator.pop(c),
                                    child: Text(tr(c, '关闭')),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: FilledButton.icon(
                                    key: const ValueKey(
                                      'ai-poster-save-confirm',
                                    ),
                                    onPressed:
                                        exporting
                                            ? null
                                            : () => handleExport(share: false),
                                    icon:
                                        activeAction == 'save'
                                            ? SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: p.onAccent,
                                              ),
                                            )
                                            : const Icon(
                                              CupertinoIcons.arrow_down_to_line,
                                              size: 16,
                                            ),
                                    label: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        tr(
                                          c,
                                          activeAction == 'save'
                                              ? '保存中…'
                                              : '保存到相册',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class AiChartCard extends StatelessWidget {
  final AiChartSpec spec;
  final BodyData data;
  final int fallbackRangeDays;
  final GeminiBodyService? aiService;
  final Future<void> Function(Uint8List pngBytes, String fileName) onSavePng;
  final Future<void> Function(Uint8List pngBytes, String fileName)? onSharePng;
  final Future<void> Function(
    List<({Uint8List bytes, String fileName})> images,
  )?
  onSavePngBatch;
  final Future<void> Function(
    List<({Uint8List bytes, String fileName})> images,
  )?
  onSharePngBatch;

  const AiChartCard({
    super.key,
    required this.spec,
    required this.data,
    required this.fallbackRangeDays,
    this.aiService,
    required this.onSavePng,
    this.onSharePng,
    this.onSavePngBatch,
    this.onSharePngBatch,
  });

  Widget _annualSummaryTeaser(BuildContext context) {
    final english = isEnglish(context);
    final cp = PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    final years = availableAnnualYears(data);
    final targetYear =
        spec.year != null && years.contains(spec.year)
            ? spec.year
            : (years.isNotEmpty ? years.first : null);
    final stats = computeAnnualReportStats(
      data: data,
      year: targetYear,
      english: english,
    );
    final heroText =
        stats.weightDelta != null && stats.weightDelta!.abs() >= 0.05
            ? '${stats.weightDelta! > 0 ? '+' : ''}${stats.weightDelta!.toStringAsFixed(1)} ${stats.weightUnit}'
            : stats.weightLatest != null
            ? formatPoiseValue(stats.weightLatest!, unit: stats.weightUnit)
            : '${stats.totalLoggedDays} ${tr(context, '天')}';

    return Container(
      key: ValueKey('ai-chart-card-${spec.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cp.bgTop, cp.bgBottom],
        ),
        border: Border.all(color: cp.border, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -50,
            right: -45,
            child: IgnorePointer(
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [cp.glow, Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        CupertinoIcons.rosette,
                        size: 15,
                        color: cp.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            spec.title == spec.metric || spec.title.isEmpty
                                ? tr(context, '年度身体总结')
                                : spec.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: cp.text,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cp.primary.withValues(
                                alpha: cp.dark ? .16 : .11,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              stats.personaTitle,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: cp.primary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  heroText,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: cp.text,
                    letterSpacing: -0.5,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${tr(context, '累计记录')} ${stats.totalLoggedDays} ${tr(context, '天')} · ${tr(context, '最长连续')} ${stats.longestStreak} ${tr(context, '天')}',
                  style: TextStyle(fontSize: 11.5, color: cp.muted),
                ),
                if (spec.reflection.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '“${spec.reflection}”',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: cp.text.withValues(alpha: .88),
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: ValueKey('ai-chart-save-${spec.id}'),
                    onPressed:
                        () => showAnnualReportSheet(
                          context: context,
                          data: data,
                          initialYear: targetYear,
                          initialReflection: spec.reflection,
                          aiService: aiService,
                          onSavePng: onSavePng,
                          onSharePng: onSharePng,
                          onSavePngBatch: onSavePngBatch,
                          onSharePngBatch: onSharePngBatch,
                        ),
                    icon: const Icon(CupertinoIcons.rosette, size: 15),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(tr(context, '查看并导出年度海报')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (spec.type == AiChartType.annualSummary) {
      return _annualSummaryTeaser(context);
    }
    final english = isEnglish(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cp = PoiseChartPalette.fromBrightness(Theme.of(context).brightness);

    final primary = resolveChartSeries(
      data: data,
      spec: spec,
      metricKey: spec.metric,
      fallbackRangeDays: fallbackRangeDays,
      english: english,
    );
    final secondary =
        spec.type == AiChartType.dualLine && spec.secondaryMetric != null
            ? resolveChartSeries(
              data: data,
              spec: spec,
              metricKey: spec.secondaryMetric!,
              fallbackRangeDays: fallbackRangeDays,
              english: english,
            )
            : null;

    final displayTitle =
        spec.title == spec.metric
            ? (spec.type == AiChartType.monthlyBar
                ? '${primary.label} · ${tr(context, '按月均值')}'
                : primary.label)
            : spec.title;

    final goalVal = data.displayWeight(data.goal);
    final spanText = _actualSpanLabel(primary);
    final delta = primary.delta;

    return Container(
      key: ValueKey('ai-chart-card-${spec.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cp.bgTop, cp.bgBottom],
        ),
        border: Border.all(color: cp.border, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -50,
            right: -45,
            child: IgnorePointer(
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [cp.glow, Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayTitle,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: cp.text,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            spec.subtitle.isNotEmpty
                                ? spec.subtitle
                                : '$spanText · ${tr(context, '${primary.points.length} 天记录')}',
                            style: TextStyle(
                              fontSize: 11,
                              color: cp.muted,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (!primary.isEmpty) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        key: ValueKey('ai-chart-save-${spec.id}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap:
                            () => showPoisePosterSheet(
                              context: context,
                              spec: spec,
                              data: data,
                              fallbackRangeDays: fallbackRangeDays,
                              onSavePng: onSavePng,
                              onSharePng: onSharePng,
                            ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: cp.cardSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: cp.border, width: .7),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.photo,
                                size: 12.5,
                                color: cp.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                tr(context, '导出海报'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: cp.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                if (primary.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Center(
                      child: Text(
                        tr(context, '当前范围暂无该指标数据'),
                        style: TextStyle(fontSize: 12, color: cp.muted),
                      ),
                    ),
                  )
                else ...[
                  // Hero metric + delta badge
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            primary.latest!.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 27,
                              height: 1.0,
                              fontWeight: FontWeight.w800,
                              color: cp.text,
                              letterSpacing: -0.6,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (primary.unit.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Text(
                              primary.unit,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: cp.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (delta != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: cp.primary.withValues(alpha: isDark ? .14 : .11),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                delta <= 0
                                    ? CupertinoIcons.arrow_down_right
                                    : CupertinoIcons.arrow_up_right,
                                size: 11,
                                color: cp.primary,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                formatPoiseDelta(delta, unit: primary.unit),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: cp.primary,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Borderless 3-column summary strip (Oura style)
                  Row(
                    children: [
                      Expanded(
                        child: _miniKpi(
                          cp,
                          tr(context, '起点'),
                          formatPoiseValue(primary.first!, unit: primary.unit),
                        ),
                      ),
                      Expanded(
                        child: _miniKpi(
                          cp,
                          secondary != null && !secondary.isEmpty
                              ? secondary.label
                              : tr(context, '最低'),
                          secondary != null && !secondary.isEmpty
                              ? formatPoiseValue(
                                secondary.latest!,
                                unit: secondary.unit,
                              )
                              : formatPoiseValue(
                                primary.minVal!,
                                unit: primary.unit,
                              ),
                        ),
                      ),
                      Expanded(
                        child: _miniKpi(
                          cp,
                          spec.metric == 'weight'
                              ? tr(context, '距目标')
                              : tr(context, '最高'),
                          spec.metric == 'weight'
                              ? ((primary.latest! - goalVal).abs() < 0.05
                                  ? tr(context, '已达标')
                                  : formatPoiseDelta(
                                    primary.latest! - goalVal,
                                    unit: primary.unit,
                                  ))
                              : formatPoiseValue(
                                primary.maxVal!,
                                unit: primary.unit,
                              ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (spec.type == AiChartType.monthlyBar &&
                      primary.monthlyAverages.isNotEmpty)
                    SizedBox(
                      height: 185,
                      child: PoiseMonthlyBarCanvas(
                        bars: _toBarData(
                          primary.monthlyAverages,
                          english: english,
                        ),
                        unit: primary.unit,
                        english: english,
                        palette: cp,
                      ),
                    )
                  else if (secondary != null && !secondary.isEmpty)
                    SizedBox(
                      height: 215,
                      child: PoiseDualTrackCanvas(
                        primaryPoints: primary.points,
                        primaryLabel: primary.label,
                        primaryUnit: primary.unit,
                        secondaryPoints: secondary.points,
                        secondaryLabel: secondary.label,
                        secondaryUnit: secondary.unit,
                        palette: cp,
                      ),
                    )
                  else
                    SizedBox(
                      height: 190,
                      child: PoiseTrendCanvas(
                        points: primary.points,
                        unit: primary.unit,
                        goalValue:
                            spec.showGoal && primary.canonicalKey == 'weight'
                                ? goalVal
                                : null,
                        english: english,
                        palette: cp,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniKpi(PoiseChartPalette cp, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 10, color: cp.muted),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: 1),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: cp.text,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}
