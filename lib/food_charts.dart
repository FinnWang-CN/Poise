import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'nutrition_core.dart';
import 'poise_charts.dart';

Color foodStatusColor(NutrientStatus? status, AppPalette p) => switch (status) {
  NutrientStatus.ideal => p.greenAccent,
  NutrientStatus.low || NutrientStatus.high => p.warmAccent,
  NutrientStatus.severeLow || NutrientStatus.severeHigh => p.redAccent,
  null => p.accentColor,
};

Color foodStatusBgColor(
  NutrientStatus? status,
  AppPalette p, {
  required bool isDark,
}) {
  final base = foodStatusColor(status, p);
  return base.withValues(alpha: isDark ? .16 : .12);
}

class AppleRing extends StatelessWidget {
  final double size;
  final double progress;
  final double strokeWidth;
  final Color color;
  final Color? trackColor;
  final Widget? child;

  const AppleRing({
    super.key,
    required this.size,
    required this.progress,
    this.strokeWidth = 3.2,
    required this.color,
    this.trackColor,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final track = trackColor ?? color.withValues(alpha: 0.22);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _AppleRingPainter(
              progress: progress,
              strokeWidth: strokeWidth,
              color: color,
              trackColor: track,
            ),
          ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

class _AppleRingPainter extends CustomPainter {
  final double progress;
  final double strokeWidth;
  final Color color;
  final Color trackColor;

  _AppleRingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(1.0, (math.min(size.width, size.height) - strokeWidth) / 2);
    final trackPaint =
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.005) return;
    final arcPaint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * clamped,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _AppleRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

/// Clean 3-segment proportional macro bar with neutral-ink dot labels.
class MacroRatioBar extends StatelessWidget {
  final double? protein;
  final double? carbs;
  final double? fat;
  final double height;
  final bool showLabels;

  const MacroRatioBar({
    super.key,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.height = 7,
    this.showLabels = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pVal = protein != null && protein! > 0 ? protein! : 0.0;
    final cVal = carbs != null && carbs! > 0 ? carbs! : 0.0;
    final fVal = fat != null && fat! > 0 ? fat! : 0.0;
    // Use caloric weight (4/4/9) so segment proportions match actual energy share.
    final pKcal = pVal * 4;
    final cKcal = cVal * 4;
    final fKcal = fVal * 9;
    final total = pKcal + cKcal + fKcal;

    final pColor = p.greenAccent;
    final cColor = p.warmAccent;
    final fColor = p.cyanAccent;
    final emptyBg =
        isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child:
                total <= 0
                    ? ColoredBox(color: emptyBg)
                    : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (pKcal > 0)
                          Expanded(
                            flex: math.max(1, (pKcal * 10).round()),
                            child: ColoredBox(color: pColor),
                          ),
                        if (pKcal > 0 && (cKcal > 0 || fKcal > 0))
                          const SizedBox(width: 2),
                        if (cKcal > 0)
                          Expanded(
                            flex: math.max(1, (cKcal * 10).round()),
                            child: ColoredBox(color: cColor),
                          ),
                        if (cKcal > 0 && fKcal > 0) const SizedBox(width: 2),
                        if (fKcal > 0)
                          Expanded(
                            flex: math.max(1, (fKcal * 10).round()),
                            child: ColoredBox(color: fColor),
                          ),
                      ],
                    ),
          ),
        ),
        if (showLabels) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _dotStat(
                  context,
                  p,
                  pColor,
                  isEnglish(context) ? 'Protein' : '蛋白质',
                  protein,
                ),
              ),
              Expanded(child: _dotStat(context, p, cColor, '碳水', carbs)),
              Expanded(child: _dotStat(context, p, fColor, '脂肪', fat)),
            ],
          ),
        ],
      ],
    );
  }

  Widget _dotStat(
    BuildContext context,
    AppPalette p,
    Color dot,
    String label,
    double? value,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(context, label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: p.secondary),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value == null ? '—' : '${value.round()} g',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Smooth miniature sparkline with soft gradient fill and highlighted latest dot.
class HeroMiniSparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double width;
  final double height;

  const HeroMiniSparkline({
    super.key,
    required this.values,
    required this.color,
    this.width = 112,
    this.height = 46,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _HeroSparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _HeroSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _HeroSparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final pts =
        values.length == 1
            ? [Offset(4, size.height / 2), Offset(size.width - 5, size.height / 2)]
            : () {
              final minV = values.reduce(math.min);
              final maxV = values.reduce(math.max);
              final span = math.max(0.2, maxV - minV);
              const padX = 5.0;
              const padY = 6.0;
              final w = math.max(1.0, size.width - padX * 2);
              final h = math.max(1.0, size.height - padY * 2);
              return [
                for (var i = 0; i < values.length; i++)
                  Offset(
                    padX + w * i / (values.length - 1),
                    padY + h * (1.0 - (values[i] - minV) / span),
                  ),
              ];
            }();

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final cur = pts[i];
      final midX = (prev.dx + cur.dx) / 2;
      linePath.cubicTo(midX, prev.dy, midX, cur.dy, cur.dx, cur.dy);
    }

    final fillPath =
        Path.from(linePath)
          ..lineTo(pts.last.dx, size.height)
          ..lineTo(pts.first.dx, size.height)
          ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.24),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final last = pts.last;
    canvas.drawCircle(last, 5.2, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(last, 2.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _HeroSparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

class FoodCalorieBarChart extends StatefulWidget {
  final List<FoodBucketPoint> buckets;
  final NutrientBand? targetBand;
  final PoiseChartPalette palette;
  final bool english;
  final bool isDaily;

  const FoodCalorieBarChart({
    super.key,
    required this.buckets,
    required this.targetBand,
    required this.palette,
    required this.english,
    required this.isDaily,
  });

  @override
  State<FoodCalorieBarChart> createState() => _FoodCalorieBarChartState();
}

class _FoodCalorieBarChartState extends State<FoodCalorieBarChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant FoodCalorieBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex != null && _selectedIndex! >= widget.buckets.length) {
      _selectedIndex = null;
    }
  }

  void _handleTouch(Offset localPos, double width) {
    final count = widget.buckets.length;
    if (count == 0) return;
    const leftPad = 42.0;
    const rightPad = 8.0;
    final chartW = math.max(1.0, width - leftPad - rightPad);
    final dx = (localPos.dx - leftPad).clamp(0.0, chartW - 0.01);
    final idx = (dx / chartW * count).floor().clamp(0, count - 1);
    if (_selectedIndex != idx) {
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final selected =
        (_selectedIndex != null && _selectedIndex! < widget.buckets.length)
            ? widget.buckets[_selectedIndex!]
            : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (selected != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: widget.palette.tooltipBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              selected.loggedDays == 0
                  ? '${selected.fullLabel} · ${tr(context, '未记')}'
                  : widget.isDaily
                  ? '${selected.fullLabel} · ${selected.avgKcal.round()} kcal'
                  : '${selected.fullLabel} · ${selected.avgKcal.round()} kcal · ${selected.loggedDays}${widget.english ? 'd' : '天'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          )
        else
          const SizedBox(height: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _handleTouch(d.localPosition, w),
                onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, w),
                child: CustomPaint(
                  size: Size(w, constraints.maxHeight),
                  painter: _FoodBarPainter(
                    buckets: widget.buckets,
                    targetBand: widget.targetBand,
                    chartPalette: widget.palette,
                    appPalette: p,
                    selectedIndex: _selectedIndex,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FoodBarPainter extends CustomPainter {
  final List<FoodBucketPoint> buckets;
  final NutrientBand? targetBand;
  final PoiseChartPalette chartPalette;
  final AppPalette appPalette;
  final int? selectedIndex;

  _FoodBarPainter({
    required this.buckets,
    required this.targetBand,
    required this.chartPalette,
    required this.appPalette,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;
    const leftPad = 42.0;
    const rightPad = 8.0;
    const topPad = 10.0;
    const bottomPad = 24.0;
    final chartW = math.max(1.0, size.width - leftPad - rightPad);
    final chartH = math.max(1.0, size.height - topPad - bottomPad);

    var maxVal = 0.0;
    for (final b in buckets) {
      if (b.loggedDays > 0 && b.avgKcal > maxVal) maxVal = b.avgKcal;
    }
    if (targetBand != null && targetBand!.high > maxVal) {
      maxVal = targetBand!.high;
    }
    if (maxVal <= 0) maxVal = 2000;
    final niceMax = ((maxVal * 1.15) / 500).ceil() * 500.0;

    double yFor(double val) =>
        topPad + chartH - (val.clamp(0.0, niceMax) / niceMax) * chartH;

    // Horizontal grid lines & Y-axis labels.
    final gridPaint =
        Paint()
          ..color = chartPalette.grid
          ..strokeWidth = 0.8;
    const steps = 4;
    for (var i = 0; i <= steps; i++) {
      final val = niceMax * i / steps;
      final y = yFor(val);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + chartW, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: val.round().toString(),
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 9.5,
            color: chartPalette.muted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // Translucent target calorie band.
    if (targetBand != null) {
      final topY = yFor(targetBand!.high);
      final botY = yFor(targetBand!.low);
      final bandRect = Rect.fromLTRB(leftPad, topY, leftPad + chartW, botY);
      canvas.drawRect(
        bandRect,
        Paint()
          ..color = appPalette.accentColor.withValues(
            alpha: chartPalette.dark ? 0.14 : 0.10,
          ),
      );
      _drawDashedLine(
        canvas,
        Offset(leftPad, topY),
        Offset(leftPad + chartW, topY),
        appPalette.accentColor.withValues(alpha: 0.45),
      );
      _drawDashedLine(
        canvas,
        Offset(leftPad, botY),
        Offset(leftPad + chartW, botY),
        appPalette.accentColor.withValues(alpha: 0.45),
      );
    }

    // Bars.
    final slotW = chartW / buckets.length;
    final barW = math.max(3.0, math.min(22.0, slotW * 0.62));
    final radius = Radius.circular(math.min(6.0, barW / 2));

    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      if (b.loggedDays == 0 || b.avgKcal <= 0) continue;
      final cx = leftPad + slotW * i + slotW / 2;
      final topY = yFor(b.avgKcal);
      final rect = Rect.fromLTRB(
        cx - barW / 2,
        topY,
        cx + barW / 2,
        topPad + chartH,
      );
      final isSel = selectedIndex == i;
      final color = foodStatusColor(b.status, appPalette);
      canvas.drawRRect(
        RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius),
        Paint()..color = isSel ? color : color.withValues(alpha: 0.85),
      );
      if (isSel) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius),
          Paint()
            ..color = chartPalette.text.withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }

    // Evenly spaced X-axis labels (at most 5–6).
    final maxLabels = math.min(buckets.length, math.max(2, (chartW / 54).floor()));
    final labelStep =
        buckets.length <= maxLabels
            ? 1
            : (buckets.length - 1) / (maxLabels - 1);
    final drawn = <int>{};
    for (var i = 0; i < maxLabels; i++) {
      final idx = (i * labelStep).round().clamp(0, buckets.length - 1);
      if (!drawn.add(idx)) continue;
      final b = buckets[idx];
      final cx = leftPad + slotW * idx + slotW / 2;
      final tp = TextPainter(
        text: TextSpan(
          text: b.shortLabel,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 9.5,
            color: chartPalette.muted,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final x = (cx - tp.width / 2).clamp(leftPad - 4, size.width - tp.width);
      tp.paint(canvas, Offset(x, topPad + chartH + 6));
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Color color) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 0.9;
    const dash = 4.0;
    const gap = 3.0;
    var x = a.dx;
    while (x < b.dx) {
      final endX = math.min(x + dash, b.dx);
      canvas.drawLine(Offset(x, a.dy), Offset(endX, a.dy), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _FoodBarPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.targetBand != targetBand ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.chartPalette.dark != chartPalette.dark;
}

class FoodYearHeatmap extends StatelessWidget {
  final FoodData foodData;
  final DateTime start;
  final DateTime end;
  final NutrientBand? targetBand;
  final bool english;

  const FoodYearHeatmap({
    super.key,
    required this.foodData,
    required this.start,
    required this.end,
    required this.targetBand,
    required this.english,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final s = dayOf(start);
    final e = dayOf(end);
    // Align first column to Sunday so rows correspond to Sun..Sat.
    final gridStart = DateTime(s.year, s.month, s.day - (s.weekday % 7));
    final totalGridDays = e.difference(gridStart).inDays + 1;
    final weeks = (totalGridDays / 7).ceil();
    final emptyColor =
        isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.055);
    const cellSize = 11.0;
    const gap = 3.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var w = 0; w < weeks; w++)
                Padding(
                  padding: EdgeInsets.only(right: w == weeks - 1 ? 0 : gap),
                  child: Column(
                    children: [
                      for (var dow = 0; dow < 7; dow++) ...[
                        () {
                          final d = DateTime(
                            gridStart.year,
                            gridStart.month,
                            gridStart.day + w * 7 + dow,
                          );
                          final inRange = !d.isBefore(s) && !d.isAfter(e);
                          if (!inRange) {
                            return const SizedBox(
                              width: cellSize,
                              height: cellSize,
                            );
                          }
                          final summary = foodData.summaryForDate(dateLabel(d));
                          final kcal = summary.totalKcal;
                          Color color = emptyColor;
                          if (kcal != null && kcal > 0) {
                            final status =
                                targetBand == null
                                    ? null
                                    : evaluateNutrientStatus(kcal, targetBand!);
                            color = foodStatusColor(status, p).withValues(
                              alpha: status == NutrientStatus.ideal ? 0.85 : 0.88,
                            );
                          }
                          return Container(
                            width: cellSize,
                            height: cellSize,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          );
                        }(),
                        if (dow < 6) const SizedBox(height: gap),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            _legendItem(context, p.greenAccent, '达标'),
            _legendItem(context, p.warmAccent, '偏离'),
            _legendItem(context, p.redAccent, '明显偏离'),
            _legendItem(context, emptyColor, '未记'),
          ],
        ),
      ],
    );
  }

  Widget _legendItem(BuildContext context, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 4),
      Text(
        tr(context, label),
        style: TextStyle(fontSize: 10.5, color: paletteOf(context).secondary),
      ),
    ],
  );
}
