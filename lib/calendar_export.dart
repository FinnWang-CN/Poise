import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'food_charts.dart';
import 'language.dart';
import 'model.dart';
import 'nutrition_core.dart';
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
  final double? avgFat;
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
    this.avgFat,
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
  final daysInMonth =
      DateTime(normalizedMonth.year, normalizedMonth.month + 1, 0).day;
  final dailyWeights = <DateTime, double>{};
  final loggedDates = <DateTime>[];
  var recordCount = 0;
  var fatSum = 0.0;
  var fatCount = 0;

  for (var d = 1; d <= daysInMonth; d++) {
    final day = DateTime(normalizedMonth.year, normalizedMonth.month, d);
    final entries = viewData.onDay(day, period);
    if (entries.isEmpty) continue;
    recordCount += entries.length;
    final last = entries.last;
    final val = viewData.displayWeight(last.kg);
    dailyWeights[day] = val;
    loggedDates.add(day);
    if (last.fat != null && last.fat!.isFinite && last.fat! > 0) {
      fatSum += last.fat!;
      fatCount++;
    }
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
    avgFat: fatCount == 0 ? null : fatSum / fatCount,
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

class _MonthlyPosterPalette {
  final bool dark;
  final Color bgTop;
  final Color bgBottom;
  final Color glow;
  final Color heroTop;
  final Color heroBottom;
  final Color card;
  final Color cardBorder;
  final Color divider;
  final Color shadow;
  final Color primary;
  final Color onPrimary;
  final Color warm;
  final Color red;
  final Color cyan;
  final Color text;
  final Color muted;

  const _MonthlyPosterPalette({
    required this.dark,
    required this.bgTop,
    required this.bgBottom,
    required this.glow,
    required this.heroTop,
    required this.heroBottom,
    required this.card,
    required this.cardBorder,
    required this.divider,
    required this.shadow,
    required this.primary,
    required this.onPrimary,
    required this.warm,
    required this.red,
    required this.cyan,
    required this.text,
    required this.muted,
  });

  factory _MonthlyPosterPalette.of(bool dark) {
    if (dark) {
      return _MonthlyPosterPalette(
        dark: true,
        bgTop: const Color(0xFF101317),
        bgBottom: const Color(0xFF13191D),
        glow: const Color(0xFF1FD192).withValues(alpha: .12),
        heroTop: const Color(0xFF162621),
        heroBottom: const Color(0xFF1B1F26),
        card: const Color(0xFF1B1F26),
        cardBorder: Colors.white.withValues(alpha: .07),
        divider: Colors.white.withValues(alpha: .08),
        shadow: Colors.black.withValues(alpha: .28),
        primary: const Color(0xFF1FD192),
        onPrimary: const Color(0xFF0B1A14),
        warm: const Color(0xFFFFA052),
        red: const Color(0xFFFF6B6B),
        cyan: const Color(0xFF4DB5E8),
        text: const Color(0xFFF2F4F7),
        muted: const Color(0xFF8A929D),
      );
    }
    return _MonthlyPosterPalette(
      dark: false,
      bgTop: const Color(0xFFF2F5F7),
      bgBottom: const Color(0xFFEBF3F0),
      glow: const Color(0xFF00B578).withValues(alpha: .10),
      heroTop: const Color(0xFFEFFAF5),
      heroBottom: const Color(0xFFFFFFFF),
      card: const Color(0xFFFFFFFF),
      cardBorder: const Color(0xFFE4ECE9),
      divider: const Color(0xFFE5ECE9),
      shadow: const Color(0x0A14191F),
      primary: const Color(0xFF00B578),
      onPrimary: const Color(0xFFFFFFFF),
      warm: const Color(0xFFFF7D29),
      red: const Color(0xFFF04E4E),
      cyan: const Color(0xFF2D9CDB),
      text: const Color(0xFF14191F),
      muted: const Color(0xFF7F8892),
    );
  }

  Color statusColor(NutrientStatus? status) => switch (status) {
    NutrientStatus.ideal => primary,
    NutrientStatus.low || NutrientStatus.high => warm,
    NutrientStatus.severeLow || NutrientStatus.severeHigh => red,
    null => primary,
  };
}

class _MonthlyPosterSparkline extends StatelessWidget {
  final Map<DateTime, double> dailyWeights;
  final int totalDaysInMonth;
  final DateTime? lowestDay;
  final double? goalWeight;
  final bool english;
  final String enShortMonth;
  final _MonthlyPosterPalette palette;

  const _MonthlyPosterSparkline({
    required this.dailyWeights,
    required this.totalDaysInMonth,
    required this.lowestDay,
    required this.goalWeight,
    required this.english,
    required this.enShortMonth,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: CustomPaint(
        painter: _MonthlyPosterSparklinePainter(
          dailyWeights: dailyWeights,
          totalDaysInMonth: totalDaysInMonth,
          lowestDay: lowestDay,
          goalWeight: goalWeight,
          english: english,
          enShortMonth: enShortMonth,
          palette: palette,
          fontFamily: fontFamily,
        ),
      ),
    );
  }
}

class _MonthlyPosterSparklinePainter extends CustomPainter {
  final Map<DateTime, double> dailyWeights;
  final int totalDaysInMonth;
  final DateTime? lowestDay;
  final double? goalWeight;
  final bool english;
  final String enShortMonth;
  final _MonthlyPosterPalette palette;
  final String fontFamily;

  _MonthlyPosterSparklinePainter({
    required this.dailyWeights,
    required this.totalDaysInMonth,
    required this.lowestDay,
    required this.goalWeight,
    required this.english,
    required this.enShortMonth,
    required this.palette,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dailyWeights.length < 2 || size.width <= 20 || size.height <= 24) return;
    final entries =
        dailyWeights.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final vals = entries.map((e) => e.value).toList();
    final minData = vals.reduce(math.min);
    final maxData = vals.reduce(math.max);
    final span = maxData - minData;

    final includeGoal =
        goalWeight != null &&
        goalWeight!.isFinite &&
        goalWeight! >= minData - span * 0.5 - 3 &&
        goalWeight! <= maxData + span * 0.5 + 3;

    var minY = includeGoal ? math.min(minData, goalWeight!) : minData;
    var maxY = includeGoal ? math.max(maxData, goalWeight!) : maxData;
    final ySpan = maxY - minY;
    final padY = ySpan < 0.3 ? 1.0 : ySpan * 0.18;
    minY -= padY;
    maxY += padY;
    final yRange = math.max(0.1, maxY - minY);

    const padL = 6.0;
    const padR = 6.0;
    const padT = 8.0;
    const padB = 16.0;
    final plot = Rect.fromLTRB(padL, padT, size.width - padR, size.height - padB);
    final denomX = math.max(1, totalDaysInMonth - 1);

    Offset ptFor(MapEntry<DateTime, double> e) {
      final tx = ((e.key.day - 1) / denomX).clamp(0.0, 1.0);
      final ty = ((e.value - minY) / yRange).clamp(0.0, 1.0);
      return Offset(plot.left + tx * plot.width, plot.bottom - ty * plot.height);
    }

    final pts = entries.map(ptFor).toList();

    // Subtle warm-amber dashed goal hairline if within visual band.
    if (includeGoal) {
      final gy =
          plot.bottom -
          (((goalWeight! - minY) / yRange).clamp(0.0, 1.0)) * plot.height;
      final dashPaint =
          Paint()
            ..color = palette.warm.withValues(alpha: .65)
            ..strokeWidth = 1.0;
      var x = plot.left;
      while (x < plot.right) {
        final nx = math.min(x + 4.0, plot.right);
        canvas.drawLine(Offset(x, gy), Offset(nx, gy), dashPaint);
        x += 7.0;
      }
    }

    // Build smooth cubic Bezier path.
    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      linePath.lineTo(pts.last.dx, pts.last.dy);
    } else {
      for (var i = 0; i < pts.length - 1; i++) {
        final p1 = pts[i];
        final p2 = pts[i + 1];
        final midX = (p1.dx + p2.dx) / 2;
        linePath.cubicTo(midX, p1.dy, midX, p2.dy, p2.dx, p2.dy);
      }
    }

    final fillPath =
        Path.from(linePath)
          ..lineTo(pts.last.dx, plot.bottom)
          ..lineTo(pts.first.dx, plot.bottom)
          ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, plot.top),
          Offset(0, plot.bottom),
          [
            palette.primary.withValues(alpha: palette.dark ? .26 : .20),
            palette.primary.withValues(alpha: 0.0),
          ],
        ),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = palette.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Highlight lowest day dot if distinct from latest day.
    if (lowestDay != null) {
      final lowIdx = entries.indexWhere((e) => e.key == lowestDay);
      if (lowIdx >= 0 && lowIdx < entries.length - 1) {
        final lp = pts[lowIdx];
        canvas.drawCircle(lp, 4.0, Paint()..color = palette.heroBottom);
        canvas.drawCircle(
          lp,
          3.2,
          Paint()
            ..color = palette.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
    }

    // Glowing ringed latest dot.
    final lastPt = pts.last;
    canvas.drawCircle(
      lastPt,
      6.5,
      Paint()..color = palette.primary.withValues(alpha: .20),
    );
    canvas.drawCircle(lastPt, 3.6, Paint()..color = palette.primary);
    canvas.drawCircle(
      lastPt,
      3.6,
      Paint()
        ..color = palette.card
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Subtle start/end captions without clipping or overlapping.
    final capStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 8.5,
      fontWeight: FontWeight.w600,
      color: palette.muted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    final first = entries.first;
    final last = entries.last;
    final startLabel =
        english
            ? '$enShortMonth ${first.key.day} · ${first.value.toStringAsFixed(1)}'
            : '${first.key.day}日 ${first.value.toStringAsFixed(1)}';
    final endLabel =
        english
            ? '$enShortMonth ${last.key.day} · ${last.value.toStringAsFixed(1)}'
            : '${last.key.day}日 ${last.value.toStringAsFixed(1)}';

    final tpStart = TextPainter(
      text: TextSpan(text: startLabel, style: capStyle),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final tpEnd = TextPainter(
      text: TextSpan(
        text: endLabel,
        style: capStyle.copyWith(color: palette.text.withValues(alpha: .78)),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();

    final capY = size.height - tpStart.height;
    tpStart.paint(canvas, Offset(plot.left, capY));
    final endX = math.max(
      plot.left + tpStart.width + 8,
      plot.right - tpEnd.width,
    );
    if (endX + tpEnd.width <= size.width) {
      tpEnd.paint(canvas, Offset(endX, capY));
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyPosterSparklinePainter old) =>
      old.dailyWeights != dailyWeights ||
      old.totalDaysInMonth != totalDaysInMonth ||
      old.lowestDay != lowestDay ||
      old.goalWeight != goalWeight ||
      old.palette.dark != palette.dark ||
      old.english != english;
}

class PoiseCalendarPoster extends StatelessWidget {
  final BodyData data;
  final MonthlyCalendarStats stats;
  final bool dark;
  final FoodPeriodStats? foodStats;
  final NutrientBand? calorieTarget;
  final bool calorieMode;

  const PoiseCalendarPoster({
    super.key,
    required this.data,
    required this.stats,
    this.dark = true,
    this.foodStats,
    this.calorieTarget,
    this.calorieMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final english = isEnglish(context);
    final viewData = data.forLanguage(english: english);
    final p = _MonthlyPosterPalette.of(dark);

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
    final enShortMonth = enMonths[(stats.month.month - 1).clamp(0, 11)];
    final monthTitle =
        english
            ? '$enShortMonth ${stats.month.year}'
            : '${stats.month.year}年${stats.month.month}月';
    final cleanPeriodLabel =
        (!calorieMode && stats.period != Period.all)
            ? tr(context, stats.period.label)
            : '';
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

    final goalWeight =
        viewData.goal > 0 ? viewData.displayWeight(viewData.goal) : null;

    final weekdays =
        english
            ? const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
            : const ['日', '一', '二', '三', '四', '五', '六'];

    // Food lookup map by calendar day.
    final foodMap = <DateTime, FoodDailyPoint>{};
    if (foodStats != null) {
      for (final pt in foodStats!.daily) {
        foodMap[DateTime(pt.date.year, pt.date.month, pt.date.day)] = pt;
      }
    }
    final targetMid =
        calorieTarget == null
            ? null
            : (calorieTarget!.low + calorieTarget!.high) / 2.0;

    final activeLoggedDays =
        calorieMode ? (foodStats?.loggedDays ?? 0) : stats.loggedDays;
    final activeTotalDays =
        calorieMode
            ? (foodStats?.totalDays ?? stats.totalDaysInMonth)
            : stats.totalDaysInMonth;
    final attendanceFrac =
        activeTotalDays <= 0
            ? 0.0
            : (activeLoggedDays / activeTotalDays).clamp(0.0, 1.0);
    final attendancePct = (attendanceFrac * 100).round();

    String? headlinePillText;
    Color headlinePillColor = p.primary;
    if (calorieMode) {
      if (foodStats?.targetHitPercent != null) {
        headlinePillText = tr(context, '达标 ${foodStats!.targetHitPercent!}%');
        headlinePillColor =
            foodStats!.targetHitPercent! >= 60 ? p.primary : p.warm;
      } else if (foodStats?.avgKcal != null) {
        headlinePillText = '${foodStats!.avgKcal!.round()} kcal';
        headlinePillColor = p.primary;
      }
    } else {
      if (stats.monthDelta != null) {
        headlinePillText = deltaStr;
        headlinePillColor = stats.monthDelta! <= 0 ? p.primary : p.warm;
      } else if (stats.latestWeight != null) {
        headlinePillText = formatPoiseValue(
          stats.latestWeight!,
          unit: displayUnit,
        );
        headlinePillColor = p.primary;
      }
    }

    final checkInSubline =
        calorieMode
            ? () {
              final base =
                  english
                      ? '$activeLoggedDays/$activeTotalDays days'
                      : '记录 $activeLoggedDays/$activeTotalDays 天';
              if (calorieTarget != null && (foodStats?.idealDays ?? 0) > 0) {
                return '$base · ${tr(context, '达标 ${foodStats!.idealDays} 天')}';
              }
              return base;
            }()
            : (english
                ? '${stats.loggedDays}/${stats.totalDaysInMonth} days · Best ${stats.longestStreak}d'
                : '打卡 ${stats.loggedDays}/${stats.totalDaysInMonth} 天 · 最长连续 ${stats.longestStreak} 天');

    final lowestSub =
        stats.lowestDay != null
            ? '${stats.lowestDay!.month.toString().padLeft(2, '0')}/${stats.lowestDay!.day.toString().padLeft(2, '0')}'
            : null;
    final avgFatSub =
        stats.avgFat != null
            ? tr(context, '均体脂 ${stats.avgFat!.toStringAsFixed(1)}%')
            : null;

    BoxDecoration cardBox({
      double radius = 20,
      bool tinted = false,
    }) => BoxDecoration(
      color: tinted ? null : p.card,
      gradient:
          tinted
              ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.heroTop, p.heroBottom],
              )
              : null,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: p.cardBorder, width: 0.7),
      boxShadow: [
        BoxShadow(
          color: p.shadow,
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );

    return Container(
      width: 360,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.bgTop, p.bgBottom],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -80,
            right: -65,
            child: IgnorePointer(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [p.glow, Colors.transparent]),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Masthead
                Row(
                  children: [
                    PoisePosterLogo(
                      size: 24,
                      borderColor: p.primary.withValues(alpha: .38),
                      dark: p.dark,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Poise',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                        letterSpacing: .2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: p.dark ? .14 : .10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tr(context, calorieMode ? '月度热量' : '月度打卡'),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: p.primary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(width: 8),
                    if (cleanPeriodLabel.isEmpty)
                      Text(
                        'BODY JOURNAL',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: p.muted.withValues(alpha: .7),
                          letterSpacing: 1.4,
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: p.dark ? .16 : .10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          cleanPeriodLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: p.primary,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // 2. Tinted Hero Card
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  decoration: cardBox(radius: 20, tinted: true),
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
                                  monthTitle,
                                  style: TextStyle(
                                    fontSize: 23,
                                    height: 1.1,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                    color: p.text,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  checkInSubline,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.muted,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          if (headlinePillText != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4.5,
                              ),
                              decoration: BoxDecoration(
                                color: headlinePillColor.withValues(
                                  alpha: p.dark ? .18 : .12,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                headlinePillText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: headlinePillColor,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      // Attendance progress bar
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: SizedBox(
                                height: 4.5,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: p.primary.withValues(
                                        alpha: p.dark ? .14 : .12,
                                      ),
                                    ),
                                    FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: attendanceFrac,
                                      child: ColoredBox(color: p.primary),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$attendancePct%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: p.primary,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!calorieMode && stats.dailyWeights.length >= 2) ...[
                        const SizedBox(height: 10),
                        _MonthlyPosterSparkline(
                          dailyWeights: stats.dailyWeights,
                          totalDaysInMonth: stats.totalDaysInMonth,
                          lowestDay: stats.lowestDay,
                          goalWeight: goalWeight,
                          english: english,
                          enShortMonth: enShortMonth,
                          palette: p,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Divider(height: 0.7, thickness: 0.7, color: p.divider),
                      const SizedBox(height: 10),
                      // 3-Column KPI Strip
                      Row(
                        children:
                            calorieMode
                                ? [
                                  _posterKpi(
                                    p,
                                    tr(context, '日均摄入'),
                                    foodStats?.avgKcal != null
                                        ? '${foodStats!.avgKcal!.round()} kcal'
                                        : '—',
                                  ),
                                  _kpiSep(p),
                                  _posterKpi(
                                    p,
                                    tr(context, '日均蛋白'),
                                    foodStats?.avgProtein != null
                                        ? '${foodStats!.avgProtein!.round()} g'
                                        : '—',
                                  ),
                                  _kpiSep(p),
                                  _posterKpi(
                                    p,
                                    tr(context, '达标天数'),
                                    (calorieTarget != null &&
                                            activeLoggedDays > 0)
                                        ? (english
                                            ? '${foodStats!.idealDays}/$activeLoggedDays d'
                                            : '${foodStats!.idealDays}/$activeLoggedDays 天')
                                        : '—',
                                  ),
                                ]
                                : [
                                  _posterKpi(
                                    p,
                                    tr(context, '本月变化'),
                                    deltaStr,
                                    valueColor:
                                        stats.monthDelta == null
                                            ? p.text
                                            : (stats.monthDelta! <= 0
                                                ? p.primary
                                                : p.warm),
                                  ),
                                  _kpiSep(p),
                                  _posterKpi(
                                    p,
                                    tr(context, '本月最低'),
                                    lowStr,
                                    sublabel: lowestSub,
                                  ),
                                  _kpiSep(p),
                                  _posterKpi(
                                    p,
                                    tr(context, '本月均重'),
                                    avgStr,
                                    sublabel: avgFatSub,
                                  ),
                                ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 3. Monthly Calendar Grid Card
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
                  decoration: cardBox(radius: 20),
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
                      const SizedBox(height: 5),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: cells,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisExtent: calorieMode ? 48 : 42,
                        ),
                        itemBuilder: (c, i) {
                          final day = first.add(Duration(days: i - offset));
                          final inMonth = day.month == stats.month.month;
                          if (!inMonth) return const SizedBox.shrink();

                          if (calorieMode) {
                            final key = DateTime(day.year, day.month, day.day);
                            final pt = foodMap[key];
                            final hasFood = pt != null && pt.kcal > 0;
                            final ringColor =
                                hasFood ? p.statusColor(pt.status) : p.muted;
                            final progress =
                                !hasFood
                                    ? 0.0
                                    : targetMid == null || targetMid <= 0
                                    ? 1.0
                                    : (pt.kcal / targetMid).clamp(0.08, 1.0);
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 1.5,
                                vertical: 2,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AppleRing(
                                    size: 24,
                                    strokeWidth: 2.3,
                                    progress: progress,
                                    color: ringColor,
                                    trackColor:
                                        hasFood
                                            ? ringColor.withValues(alpha: .20)
                                            : p.divider,
                                    child: Text(
                                      '${day.day}',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight:
                                            hasFood
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                        color:
                                            hasFood
                                                ? p.text
                                                : p.muted.withValues(alpha: .55),
                                        fontFeatures: const [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    hasFood ? '${pt.kcal.round()}' : '',
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w700,
                                      color: ringColor,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.visible,
                                  ),
                                ],
                              ),
                            );
                          }

                          final weight = stats.dailyWeights[day];
                          final isLowest =
                              stats.lowestDay != null && day == stats.lowestDay;
                          final hasRecord = weight != null;

                          return Padding(
                            padding: const EdgeInsets.all(2),
                            child: Container(
                              decoration: BoxDecoration(
                                color:
                                    isLowest
                                        ? p.primary
                                        : hasRecord
                                        ? p.primary.withValues(
                                          alpha: p.dark ? .14 : .10,
                                        )
                                        : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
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
                                      '${day.day}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight:
                                            isLowest || hasRecord
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                        color:
                                            isLowest
                                                ? p.onPrimary
                                                : hasRecord
                                                ? p.text
                                                : p.muted.withValues(alpha: .48),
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
                                                : FontWeight.w700,
                                        color:
                                            isLowest ? p.onPrimary : p.primary,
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
                      const SizedBox(height: 6),
                      Divider(height: 0.6, thickness: 0.6, color: p.divider),
                      const SizedBox(height: 7),
                      // Legend strip inside grid card
                      Row(
                        children: [
                          if (calorieMode) ...[
                            _legendDot(p, p.primary, tr(context, '达标')),
                            const SizedBox(width: 8),
                            _legendDot(p, p.warm, tr(context, '偏离')),
                            const SizedBox(width: 8),
                            _legendDot(p, p.red, tr(context, '明显偏离')),
                            const Spacer(),
                            if (calorieTarget != null)
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    '${calorieTarget!.low.round()}–${calorieTarget!.high.round()} kcal',
                                    style: TextStyle(
                                      fontSize: 8.8,
                                      fontWeight: FontWeight.w600,
                                      color: p.muted,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ] else ...[
                            _legendDot(
                              p,
                              p.primary.withValues(alpha: p.dark ? .38 : .28),
                              tr(context, '已打卡'),
                            ),
                            const SizedBox(width: 10),
                            _legendSwatch(p, p.primary, tr(context, '本月最低')),
                            const Spacer(),
                            Text(
                              '${tr(context, '单位')} $displayUnit',
                              style: TextStyle(
                                fontSize: 8.8,
                                fontWeight: FontWeight.w600,
                                color: p.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                // 4. Optional Diet Summary Card (Weight mode only)
                if (!calorieMode &&
                    foodStats != null &&
                    foodStats!.loggedDays > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: cardBox(radius: 16),
                    child: Row(
                      children: [
                        Icon(
                          Icons.restaurant_rounded,
                          size: 14,
                          color: p.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tr(context, '本月饮食'),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              [
                                if (foodStats!.avgKcal != null)
                                  tr(
                                    context,
                                    '月日均 ${foodStats!.avgKcal!.round()} kcal',
                                  ),
                                calorieTarget != null
                                    ? tr(
                                      context,
                                      '达标 ${foodStats!.idealDays}/${foodStats!.loggedDays} 天',
                                    )
                                    : tr(
                                      context,
                                      '记录 ${foodStats!.loggedDays} 天',
                                    ),
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: p.muted,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),

                // 5. Branded QR Footer Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: cardBox(radius: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PoisePosterLogo(
                                  size: 20,
                                  borderColor: p.primary.withValues(alpha: .35),
                                  dark: p.dark,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Poise',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: p.text,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr(context, '记录每一次轻盈的变化'),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: p.muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'poise.onepeak.cn',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: p.primary,
                                letterSpacing: .2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      PoiseWebsiteQrBadge(
                        key: const ValueKey('calendar-poster-website-qr'),
                        size: 48,
                        quietZone: 4,
                        dark: p.dark,
                        borderColor: p.cardBorder,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(_MonthlyPosterPalette p, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 6.5,
        height: 6.5,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(
        label,
        style: TextStyle(fontSize: 8.8, color: p.muted, fontWeight: FontWeight.w500),
      ),
    ],
  );

  Widget _legendSwatch(_MonthlyPosterPalette p, Color color, String label) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 8.8,
              color: p.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );

  Widget _kpiSep(_MonthlyPosterPalette p) => Container(
    width: 0.7,
    height: 28,
    margin: const EdgeInsets.symmetric(horizontal: 6),
    color: p.divider,
  );

  Widget _posterKpi(
    _MonthlyPosterPalette p,
    String label,
    String value, {
    Color? valueColor,
    String? sublabel,
  }) => Expanded(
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
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: valueColor ?? p.text,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (sublabel != null && sublabel.isNotEmpty) ...[
          const SizedBox(height: 1),
          Text(
            sublabel,
            style: TextStyle(
              fontSize: 8.5,
              color: p.muted.withValues(alpha: .88),
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    ),
  );
}

Future<void> showCalendarPosterSheet({
  required BuildContext context,
  required BodyData data,
  required DateTime month,
  Period period = Period.all,
  FoodData? foodData,
  bool initialCalorieMode = false,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSavePng,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSharePng,
}) async {
  final repaintKey = GlobalKey();
  final english = isEnglish(context);
  var posterDark = Theme.of(context).brightness == Brightness.dark;
  String? activeAction;
  final stats = computeMonthlyCalendarStats(
    data: data,
    month: month,
    period: period,
    english: english,
  );

  final firstDay = DateTime(month.year, month.month, 1);
  final lastDay = DateTime(month.year, month.month + 1, 0);
  final targets =
      foodData != null
          ? calculateNutritionTargets(data: data.forLanguage(english: english))
          : null;
  final foodStats =
      foodData != null
          ? collectFoodSeries(
            foodData: foodData,
            start: firstDay,
            end: lastDay,
            calorieTarget: targets?.calorie,
          )
          : null;
  final hasMonthFood = foodStats != null && foodStats.loggedDays > 0;
  var calorieMode = initialCalorieMode && hasMonthFood;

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
                  final prefix =
                      calorieMode ? 'poise_calorie_' : 'poise_calendar_';
                  final fileName = '$prefix${ym}_$stamp.png';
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
                      if (hasMonthFood) ...[
                        const SizedBox(height: 10),
                        AppleSegments<bool>(
                          key: const ValueKey('calendar-poster-mode-toggle'),
                          value: calorieMode,
                          items: const {false: '体重', true: '热量'},
                          onChanged:
                              exporting
                                  ? (_) {}
                                  : (v) =>
                                      setModalState(() => calorieMode = v),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RepaintBoundary(
                          key: repaintKey,
                          child: PoiseCalendarPoster(
                            data: data,
                            stats: stats,
                            dark: posterDark,
                            foodStats: foodStats,
                            calorieTarget: targets?.calorie,
                            calorieMode: calorieMode,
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
    final cleanPreview =
        csvContent.startsWith('\uFEFF')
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
  FoodData? foodData,
  bool initialCalorieMode = false,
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
      foodData: foodData,
      initialCalorieMode: initialCalorieMode,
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
}) => Container(
  decoration: poiseCardDecoration(context, radius: 18),
  clipBehavior: Clip.antiAlias,
  child: Material(
    color: Colors.transparent,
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
  ),
);
