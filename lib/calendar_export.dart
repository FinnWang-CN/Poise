import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'poise_charts.dart';

class MonthlyCalendarStats {
  final DateTime month;
  final Period period;
  final int totalDaysInMonth;
  final int loggedDays;
  final int recordCount;
  final int longestStreak;
  final Map<DateTime, double> dailyWeights;
  final double? firstWeight;
  final double? latestWeight;
  final double? monthDelta;
  final double? lowestWeight;
  final DateTime? lowestDay;
  final double? avgWeight;
  final String weightUnit;

  const MonthlyCalendarStats({
    required this.month,
    required this.period,
    required this.totalDaysInMonth,
    required this.loggedDays,
    required this.recordCount,
    required this.longestStreak,
    required this.dailyWeights,
    required this.firstWeight,
    required this.latestWeight,
    required this.monthDelta,
    required this.lowestWeight,
    required this.lowestDay,
    required this.avgWeight,
    required this.weightUnit,
  });
}

MonthlyCalendarStats computeMonthlyCalendarStats({
  required BodyData data,
  required DateTime month,
  Period period = Period.all,
  bool english = false,
}) {
  final viewData = data.forLanguage(english: english);
  final normalizedMonth = DateTime(month.year, month.month);
  final daysInMonth = DateTime(normalizedMonth.year, normalizedMonth.month + 1, 0).day;
  final dailyWeights = <DateTime, double>{};
  final loggedDates = <DateTime>[];
  var recordCount = 0;

  for (var d = 1; d <= daysInMonth; d++) {
    final day = DateTime(normalizedMonth.year, normalizedMonth.month, d);
    final entries = viewData.onDay(day, period);
    if (entries.isEmpty) continue;
    recordCount += entries.length;
    final val = viewData.displayWeight(entries.last.kg);
    dailyWeights[day] = val;
    loggedDates.add(day);
  }

  var longestStreak = 0;
  var curStreak = 0;
  DateTime? prevDay;
  for (final d in loggedDates) {
    if (prevDay != null && d.difference(prevDay).inDays == 1) {
      curStreak++;
    } else {
      curStreak = 1;
    }
    if (curStreak > longestStreak) longestStreak = curStreak;
    prevDay = d;
  }

  double? firstWeight;
  double? latestWeight;
  double? monthDelta;
  double? lowestWeight;
  DateTime? lowestDay;
  double? avgWeight;

  if (loggedDates.isNotEmpty) {
    firstWeight = dailyWeights[loggedDates.first];
    latestWeight = dailyWeights[loggedDates.last];
    if (loggedDates.length >= 2) {
      monthDelta = latestWeight! - firstWeight!;
    }
    var sum = 0.0;
    for (final d in loggedDates) {
      final v = dailyWeights[d]!;
      sum += v;
      if (lowestWeight == null || v < lowestWeight) {
        lowestWeight = v;
        lowestDay = d;
      }
    }
    avgWeight = sum / loggedDates.length;
  }

  return MonthlyCalendarStats(
    month: normalizedMonth,
    period: period,
    totalDaysInMonth: daysInMonth,
    loggedDays: loggedDates.length,
    recordCount: recordCount,
    longestStreak: longestStreak,
    dailyWeights: dailyWeights,
    firstWeight: firstWeight,
    latestWeight: latestWeight,
    monthDelta: monthDelta,
    lowestWeight: lowestWeight,
    lowestDay: lowestDay,
    avgWeight: avgWeight,
    weightUnit: viewData.unit,
  );
}

List<Measurement> filterRecordsForCsv({
  required BodyData data,
  DateTime? month,
  Period period = Period.all,
}) {
  final List<Measurement> out;
  if (month == null) {
    out = data.allRecords.toList();
  } else {
    final targetYear = month.year;
    final targetMonth = month.month;
    out =
        data.allRecords
            .where(
              (r) =>
                  r.time.year == targetYear &&
                  r.time.month == targetMonth &&
                  (r.dateOnly ? period == Period.all : period.includes(r.time)),
            )
            .toList();
  }
  out.sort(compareMeasurements);
  return out;
}

String _csvCell(String raw, {bool guardFormula = false}) {
  var value = raw;
  if (guardFormula &&
      value.isNotEmpty &&
      (value.startsWith('=') ||
          value.startsWith('+') ||
          value.startsWith('@') ||
          value.startsWith('\t') ||
          value.startsWith('\r'))) {
    value = "'$value";
  }
  final needsQuotes =
      value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r');
  if (!needsQuotes) return value;
  return '"${value.replaceAll('"', '""')}"';
}

String _recordPeriodLabel(Measurement r, {required bool english}) {
  if (r.dateOnly) return english ? 'Date only' : '仅日期';
  if (r.time.hour < 12) return english ? 'Morning' : '早上';
  if (r.time.hour < 18) return english ? 'Afternoon' : '下午';
  return english ? 'Evening' : '晚上';
}

String _recordSourceLabel(Measurement r, {required bool english}) {
  if (r.keepKey != null) return 'Keep';
  if (r.healthKey != null) return english ? 'System Health' : '系统健康';
  if (r.extras.isNotEmpty) return english ? 'Imported / Manual' : '导入/手动';
  return english ? 'Manual' : '手动';
}

String buildBodyRecordsCsv({
  required BodyData data,
  DateTime? month,
  Period period = Period.all,
  required bool english,
}) {
  final viewData = data.forLanguage(english: english);
  final list = filterRecordsForCsv(data: viewData, month: month, period: period);
  final extraCols = <String>[];
  final seenExtras = <String>{};
  for (final r in list) {
    for (final k in r.extras.keys) {
      if (seenExtras.add(k)) extraCols.add(k);
    }
  }

  final weightHeader =
      english ? 'Weight (${viewData.unit})' : '体重 (${viewData.unit})';
  final headers = <String>[
    english ? 'Date' : '日期',
    english ? 'Time' : '时间',
    english ? 'Period' : '时段',
    weightHeader,
    'BMI',
    english ? 'Body Fat (%)' : '体脂率 (%)',
    english ? 'Source' : '来源',
    english ? 'Note' : '备注',
    for (final k in extraCols) localizedMetricLabel(k, english: english),
  ];

  final sb = StringBuffer('\uFEFF');
  sb.writeln(headers.map(_csvCell).join(','));

  for (final r in list) {
    final dateStr = dateLabel(r.time);
    final timeStr =
        r.dateOnly
            ? ''
            : '${r.time.hour.toString().padLeft(2, '0')}:${r.time.minute.toString().padLeft(2, '0')}';
    final weightStr = viewData.displayWeight(r.kg).toStringAsFixed(2);
    final bmiStr = r.bmi(viewData.height).toStringAsFixed(1);
    final fatStr = r.fat != null ? r.fat!.toStringAsFixed(1) : '';
    final sourceStr = _recordSourceLabel(r, english: english);
    final noteStr = r.note;

    final row = <String>[
      _csvCell(dateStr),
      _csvCell(timeStr),
      _csvCell(_recordPeriodLabel(r, english: english)),
      _csvCell(weightStr),
      _csvCell(bmiStr),
      _csvCell(fatStr),
      _csvCell(sourceStr, guardFormula: true),
      _csvCell(noteStr, guardFormula: true),
      for (final k in extraCols)
        _csvCell(
          localizedExtraValue(r.extras[k] ?? '', english: english),
          guardFormula: true,
        ),
    ];
    sb.writeln(row.join(','));
  }

  return sb.toString();
}

class PoiseCalendarPoster extends StatelessWidget {
  final BodyData data;
  final MonthlyCalendarStats stats;
  final bool dark;

  const PoiseCalendarPoster({
    super.key,
    required this.data,
    required this.stats,
    this.dark = true,
  });

  @override
  Widget build(BuildContext context) {
    final english = isEnglish(context);
    final p = PoiseChartPalette.fromBrightness(
      dark ? Brightness.dark : Brightness.light,
    );

    final first = DateTime(stats.month.year, stats.month.month, 1);
    final offset = first.weekday % 7;
    final weeks = ((offset + stats.totalDaysInMonth) / 7).ceil();
    final cells = weeks * 7;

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
    final monthTitle =
        english
            ? '${enMonths[(stats.month.month - 1).clamp(0, 11)]} ${stats.month.year}'
            : '${stats.month.year}年${stats.month.month}月';
    final ymTag =
        '${stats.month.year}.${stats.month.month.toString().padLeft(2, '0')}';
    final periodTag =
        stats.period == Period.all ? '' : ' · ${tr(context, stats.period.label)}';
    final displayUnit = localizedUnit(stats.weightUnit, english: english);

    final deltaStr =
        stats.monthDelta != null
            ? formatPoiseDelta(stats.monthDelta!, unit: displayUnit)
            : '—';
    final lowStr =
        stats.lowestWeight != null
            ? formatPoiseValue(stats.lowestWeight!, unit: displayUnit)
            : '—';
    final avgStr =
        stats.avgWeight != null
            ? formatPoiseValue(stats.avgWeight!, unit: displayUnit)
            : '—';

    final weekdays =
        english
            ? const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
            : const ['日', '一', '二', '三', '四', '五', '六'];

    return Container(
      width: 360,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.bgTop, p.bgBottom],
        ),
        border: Border.all(color: p.border, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -75,
            right: -65,
            child: IgnorePointer(
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [p.glow, Colors.transparent]),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Masthead
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PoisePosterLogo(
                            size: 26,
                            borderColor: p.primary.withValues(alpha: .42),
                            dark: p.dark,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              tr(context, '轻衡 · Poise'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.text,
                                letterSpacing: .3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border, width: .6),
                      ),
                      child: Text(
                        '$ymTag$periodTag',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: p.primary,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Hero Month & Streak Summary
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        monthTitle,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: p.text,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      english
                          ? '${stats.loggedDays}/${stats.totalDaysInMonth} days'
                          : '打卡 ${stats.loggedDays}/${stats.totalDaysInMonth} 天',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  english
                      ? '${stats.recordCount} entries · Best streak ${stats.longestStreak} days'
                      : '共 ${stats.recordCount} 条测量 · 最长连续 ${stats.longestStreak} 天',
                  style: TextStyle(
                    fontSize: 11,
                    color: p.muted,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 12),

                // 3-Column KPI Strip
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border, width: .7),
                  ),
                  child: Row(
                    children: [
                      _posterKpi(p, tr(context, '本月变化'), deltaStr),
                      _kpiSep(p),
                      _posterKpi(p, tr(context, '本月最低'), lowStr),
                      _kpiSep(p),
                      _posterKpi(p, tr(context, '本月均重'), avgStr),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Monthly Calendar Grid
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.border, width: .7),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          for (final wd in weekdays)
                            Expanded(
                              child: Center(
                                child: Text(
                                  wd,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: p.muted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cells,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              mainAxisExtent: 38,
                            ),
                        itemBuilder: (c, i) {
                          final day = first.add(Duration(days: i - offset));
                          final inMonth = day.month == stats.month.month;
                          final weight =
                              inMonth ? stats.dailyWeights[day] : null;
                          final isLowest =
                              inMonth &&
                              stats.lowestDay != null &&
                              day == stats.lowestDay;
                          final hasRecord = weight != null;

                          return Padding(
                            padding: const EdgeInsets.all(2),
                            child: Container(
                              decoration: BoxDecoration(
                                color:
                                    isLowest
                                        ? p.primary.withValues(
                                          alpha: p.dark ? .24 : .16,
                                        )
                                        : hasRecord
                                        ? p.primary.withValues(
                                          alpha: p.dark ? .10 : .08,
                                        )
                                        : Colors.transparent,
                                borderRadius: BorderRadius.circular(9),
                                border:
                                    isLowest
                                        ? Border.all(
                                          color: p.primary,
                                          width: 1.1,
                                        )
                                        : null,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 2,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      inMonth ? '${day.day}' : '',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight:
                                            isLowest || hasRecord
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                        color:
                                            !inMonth
                                                ? Colors.transparent
                                                : isLowest
                                                ? p.text
                                                : hasRecord
                                                ? p.text
                                                : p.muted.withValues(alpha: .45),
                                        fontFeatures: const [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      hasRecord
                                          ? weight.toStringAsFixed(1)
                                          : '',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight:
                                            isLowest
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                        color: p.primary,
                                        fontFeatures: const [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Branded Footer with poise.onepeak.cn
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PoisePosterLogo(
                            size: 16,
                            borderColor: p.primary.withValues(alpha: .35),
                            dark: p.dark,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              tr(context, '轻衡 · 记录每一次轻盈的变化'),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: p.muted.withValues(alpha: .78),
                                letterSpacing: .3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'poise.onepeak.cn',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: p.primary.withValues(alpha: .9),
                        letterSpacing: .3,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiSep(PoiseChartPalette p) => Container(
    width: 0.7,
    height: 24,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: p.border,
  );

  Widget _posterKpi(PoiseChartPalette p, String label, String value) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 9.5, color: p.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
}

Future<void> showCalendarPosterSheet({
  required BuildContext context,
  required BodyData data,
  required DateTime month,
  Period period = Period.all,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSavePng,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSharePng,
}) async {
  final repaintKey = GlobalKey();
  var posterDark = Theme.of(context).brightness == Brightness.dark;
  String? activeAction;
  final stats = computeMonthlyCalendarStats(
    data: data,
    month: month,
    period: period,
    english: isEnglish(context),
  );

  await showDialog<void>(
    context: context,
    useSafeArea: true,
    builder:
        (dialogCtx) => StatefulBuilder(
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
                  final ym =
                      '${month.year}_${month.month.toString().padLeft(2, '0')}';
                  final stamp = DateTime.now().millisecondsSinceEpoch;
                  final fileName = 'poise_calendar_${ym}_$stamp.png';
                  if (share) {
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
                horizontal: 14,
                vertical: 18,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: p.line, width: .7),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(c, '月度日历海报'),
                              style: const TextStyle(
                                fontSize: 15.5,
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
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
                      ),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RepaintBoundary(
                          key: repaintKey,
                          child: PoiseCalendarPoster(
                            data: data,
                            stats: stats,
                            dark: posterDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const ValueKey('calendar-poster-save-btn'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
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
                                    activeAction == 'save' ? '保存中…' : '保存相册',
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey('calendar-poster-share-btn'),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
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
                                    activeAction == 'share' ? '准备中…' : '直接分享',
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
        ),
  );
}

Future<void> presentCsvExportResult({
  required BuildContext context,
  required bool openedShareSheet,
  required bool unsupportedPlatform,
  required String csvContent,
  required String fileName,
}) async {
  if (!context.mounted) return;
  if (openedShareSheet) return;
  if (unsupportedPlatform) {
    final cleanPreview = csvContent.startsWith('\uFEFF')
        ? csvContent.substring(1)
        : csvContent;
    final lines = cleanPreview.trimRight().split('\n');
    final preview =
        lines.length > 24
            ? '${lines.take(24).join('\n')}\n… (+${lines.length - 24})'
            : cleanPreview;
    await showDialog<void>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(tr(c, '表格导出 (CSV)')),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: paletteOf(c).accentColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: paletteOf(c).segment,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SelectableText(
                          preview,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.45,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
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
              FilledButton.icon(
                key: const ValueKey('calendar-csv-copy-btn'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: cleanPreview));
                  if (c.mounted) Navigator.pop(c);
                  if (context.mounted) {
                    ScaffoldMessenger.maybeOf(context)
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(tr(context, '已复制 CSV 表格内容'))),
                      );
                  }
                },
                icon: const Icon(Icons.copy, size: 15),
                label: Text(tr(c, '复制 CSV')),
              ),
            ],
          ),
    );
    return;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(context, '导出表格失败，请重试'))));
}

Future<void> showCalendarExportMenu({
  required BuildContext context,
  required BodyData data,
  required DateTime month,
  Period period = Period.all,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSavePng,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSharePng,
  required Future<void> Function(String csvContent, String fileName) onExportCsv,
}) async {
  final monthRecords = filterRecordsForCsv(
    data: data,
    month: month,
    period: period,
  );
  final allCount = data.allRecords.length;
  final ym = '${month.year}-${month.month.toString().padLeft(2, '0')}';

  final choice = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (c) {
      final p = paletteOf(c);
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(c, '日历导出'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _exportOptionTile(
                context: c,
                p: p,
                tileKey: const ValueKey('calendar-export-poster'),
                icon: CupertinoIcons.calendar,
                title: tr(c, '月度日历海报'),
                subtitle: tr(c, '高清日历打卡图，支持保存相册与直接分享'),
                onTap: () => Navigator.pop(c, 'poster'),
              ),
              const SizedBox(height: 10),
              _exportOptionTile(
                context: c,
                p: p,
                tileKey: const ValueKey('calendar-export-month-csv'),
                icon: CupertinoIcons.doc_text,
                title: tr(c, '导出本月表格 (CSV)'),
                subtitle:
                    monthRecords.isEmpty
                        ? tr(c, '本月暂无记录可导出')
                        : '$ym · ${tr(c, '共 ${monthRecords.length} 条')} · ${tr(c, 'Excel / WPS 可直接打开（UTF-8）')}',
                onTap: () => Navigator.pop(c, 'month_csv'),
              ),
              const SizedBox(height: 10),
              _exportOptionTile(
                context: c,
                p: p,
                tileKey: const ValueKey('calendar-export-all-csv'),
                icon: CupertinoIcons.table,
                title: tr(c, '导出全部表格 (CSV)'),
                subtitle:
                    allCount == 0
                        ? tr(c, '暂无记录可导出')
                        : '${tr(c, '共 $allCount 条')} · ${tr(c, 'Excel / WPS 可直接打开（UTF-8）')}',
                onTap: () => Navigator.pop(c, 'all_csv'),
              ),
            ],
          ),
        ),
      );
    },
  );

  if (choice == null || !context.mounted) return;
  final english = isEnglish(context);

  if (choice == 'poster') {
    await showCalendarPosterSheet(
      context: context,
      data: data,
      month: month,
      period: period,
      onSavePng: onSavePng,
      onSharePng: onSharePng,
    );
    return;
  }

  if (choice == 'month_csv') {
    if (monthRecords.isEmpty) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr(context, '本月暂无记录可导出'))));
      return;
    }
    final csv = buildBodyRecordsCsv(
      data: data,
      month: month,
      period: period,
      english: english,
    );
    final fileName =
        'poise_${month.year}_${month.month.toString().padLeft(2, '0')}.csv';
    await onExportCsv(csv, fileName);
    return;
  }

  if (choice == 'all_csv') {
    if (allCount == 0) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr(context, '暂无记录可导出'))));
      return;
    }
    final csv = buildBodyRecordsCsv(data: data, english: english);
    final stamp = dateLabel(DateTime.now()).replaceAll('-', '');
    final fileName = 'poise_all_records_$stamp.csv';
    await onExportCsv(csv, fileName);
  }
}

Widget _exportOptionTile({
  required BuildContext context,
  required AppPalette p,
  required Key tileKey,
  required IconData icon,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) => Material(
  color: p.surface,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
    side: BorderSide(color: p.line, width: .7),
  ),
  clipBehavior: Clip.antiAlias,
  child: InkWell(
    key: tileKey,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          settingIcon(icon, p.accentColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: p.secondary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(CupertinoIcons.chevron_right, size: 15, color: p.secondary),
        ],
      ),
    ),
  ),
);
