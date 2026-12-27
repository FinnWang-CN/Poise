import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';

enum PoiseChartPaletteMode { dark, light }

class PoiseChartPalette {
  final bool dark;
  final Color bgTop;
  final Color bgBottom;
  final Color glow;
  final Color cardSurface;
  final Color border;
  final Color primary;
  final Color secondary;
  final Color goal;
  final Color text;
  final Color muted;
  final Color grid;
  final Color tooltipBg;

  const PoiseChartPalette({
    required this.dark,
    required this.bgTop,
    required this.bgBottom,
    required this.glow,
    required this.cardSurface,
    required this.border,
    required this.primary,
    required this.secondary,
    required this.goal,
    required this.text,
    required this.muted,
    required this.grid,
    required this.tooltipBg,
  });

  factory PoiseChartPalette.fromBrightness(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    if (isDark) {
      return PoiseChartPalette(
        dark: true,
        bgTop: const Color(0xFF1B1E23),
        bgBottom: const Color(0xFF1B1E23),
        glow: const Color(0xFF1FD192).withValues(alpha: .10),
        cardSurface: Colors.white.withValues(alpha: .04),
        border: Colors.transparent,
        primary: const Color(0xFF1FD192),
        secondary: const Color(0xFF4DB5E8),
        goal: const Color(0xFFFFA052),
        text: const Color(0xFFF2F4F7),
        muted: const Color(0xFF8A929D),
        grid: Colors.white.withValues(alpha: .06),
        tooltipBg: const Color(0xFF252930),
      );
    }
    return PoiseChartPalette(
      dark: false,
      bgTop: const Color(0xFFFFFFFF),
      bgBottom: const Color(0xFFFFFFFF),
      glow: const Color(0xFF00B578).withValues(alpha: .07),
      cardSurface: const Color(0xFF00B578).withValues(alpha: .04),
      border: Colors.transparent,
      primary: const Color(0xFF00B578),
      secondary: const Color(0xFF2D9CDB),
      goal: const Color(0xFFFF7D29),
      text: const Color(0xFF14191F),
      muted: const Color(0xFF838B95),
      grid: const Color(0xFF14191F).withValues(alpha: .06),
      tooltipBg: const Color(0xFF14191F),
    );
  }
}

class PoiseBarDatum {
  final String shortLabel;
  final String fullLabel;
  final double value;
  final int count;

  const PoiseBarDatum({
    required this.shortLabel,
    required this.fullLabel,
    required this.value,
    required this.count,
  });
}

String formatPoiseValue(double v, {String unit = '', bool compact = false}) {
  final abs = v.abs();
  final numStr =
      compact && abs >= 100
          ? v.round().toString()
          : v.toStringAsFixed(1);
  return unit.isEmpty ? numStr : '$numStr $unit';
}

String formatPoiseDelta(double d, {String unit = ''}) {
  final sign = d > 0 ? '+' : '';
  final numStr = '$sign${d.toStringAsFixed(1)}';
  return unit.isEmpty ? numStr : '$numStr $unit';
}

List<double> _computeMovingAverage(List<double> values, int window) {
  if (values.length < 3) return List<double>.from(values);
  final result = List<double>.filled(values.length, 0);
  final half = window ~/ 2;
  for (var i = 0; i < values.length; i++) {
    // Taper window cleanly near ends and pin the last point close to latest reading.
    if (i == values.length - 1) {
      final tailStart = math.max(0, values.length - 3);
      var sum = 0.0;
      var weightSum = 0.0;
      for (var j = tailStart; j < values.length; j++) {
        final w = (j - tailStart + 1).toDouble();
        sum += values[j] * w;
        weightSum += w;
      }
      result[i] = sum / weightSum;
      continue;
    }
    if (i == 0) {
      result[i] = values[0];
      continue;
    }
    final start = math.max(0, i - half);
    final end = math.min(values.length - 1, i + half);
    var sum = 0.0;
    for (var j = start; j <= end; j++) {
      sum += values[j];
    }
    result[i] = sum / (end - start + 1);
  }
  return result;
}

Path _buildSmoothPath(List<Offset> pts) {
  final path = Path();
  if (pts.isEmpty) return path;
  if (pts.length == 1) {
    path.moveTo(pts.first.dx, pts.first.dy);
    return path;
  }
  path.moveTo(pts.first.dx, pts.first.dy);
  if (pts.length == 2) {
    path.lineTo(pts[1].dx, pts[1].dy);
    return path;
  }
  // Monotone-friendly Catmull-Rom to cubic Bezier with tension 0.45.
  const tension = 0.45;
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = i == 0 ? pts[0] : pts[i - 1];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = i + 2 < pts.length ? pts[i + 2] : pts.last;

    var cp1 = Offset(
      p1.dx + (p2.dx - p0.dx) * (tension / 3),
      p1.dy + (p2.dy - p0.dy) * (tension / 3),
    );
    var cp2 = Offset(
      p2.dx - (p3.dx - p1.dx) * (tension / 3),
      p2.dy - (p3.dy - p1.dy) * (tension / 3),
    );

    final minY = math.min(p1.dy, p2.dy);
    final maxY = math.max(p1.dy, p2.dy);
    cp1 = Offset(cp1.dx.clamp(p1.dx, p2.dx), cp1.dy.clamp(minY - 8, maxY + 8));
    cp2 = Offset(cp2.dx.clamp(p1.dx, p2.dx), cp2.dy.clamp(minY - 8, maxY + 8));

    path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
  }
  return path;
}

Path _buildLinearPath(List<Offset> pts) {
  final path = Path();
  if (pts.isEmpty) return path;
  path.moveTo(pts.first.dx, pts.first.dy);
  for (var i = 1; i < pts.length; i++) {
    path.lineTo(pts[i].dx, pts[i].dy);
  }
  return path;
}

void _drawDashedHorizontalLine(
  Canvas canvas, {
  required double startX,
  required double endX,
  required double y,
  required Paint paint,
  double dashWidth = 5,
  double gapWidth = 4,
}) {
  var x = startX;
  while (x < endX) {
    final nextX = math.min(x + dashWidth, endX);
    canvas.drawLine(Offset(x, y), Offset(nextX, y), paint);
    x += dashWidth + gapWidth;
  }
}

void _drawPillLabel(
  Canvas canvas, {
  required String text,
  required Offset anchor,
  required Rect bounds,
  required TextStyle style,
  required Color bgColor,
  required Color borderColor,
  bool alignRight = false,
  bool placeAbove = true,
}) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: ui.TextDirection.ltr,
  )..layout();

  const padH = 7.0;
  const padV = 3.0;
  final w = tp.width + padH * 2;
  final h = tp.height + padV * 2;

  var dx = alignRight ? anchor.dx - w : anchor.dx;
  dx = dx.clamp(bounds.left, math.max(bounds.left, bounds.right - w));

  var dy = placeAbove ? anchor.dy - h - 8 : anchor.dy + 8;
  dy = dy.clamp(bounds.top, math.max(bounds.top, bounds.bottom - h));

  final rrect = RRect.fromRectAndRadius(
    Rect.fromLTWH(dx, dy, w, h),
    const Radius.circular(6),
  );
  canvas.drawRRect(rrect, Paint()..color = bgColor);
  canvas.drawRRect(
    rrect,
    Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7,
  );
  tp.paint(canvas, Offset(dx + padH, dy + padV));
}

class PoiseTrendCanvas extends StatefulWidget {
  final List<TrendEntry> points;
  final String unit;
  final double? goalValue;
  final bool english;
  final PoiseChartPalette? palette;
  final bool interactive;
  final bool showCallouts;

  const PoiseTrendCanvas({
    super.key,
    required this.points,
    required this.unit,
    this.goalValue,
    this.english = false,
    this.palette,
    this.interactive = true,
    this.showCallouts = true,
  });

  @override
  State<PoiseTrendCanvas> createState() => _PoiseTrendCanvasState();
}

class _PoiseTrendCanvasState extends State<PoiseTrendCanvas> {
  int? _activeIndex;

  void _updateTouch(Offset localPos, double width) {
    if (!widget.interactive || widget.points.isEmpty) return;
    const leftPad = 10.0;
    const rightPad = 10.0;
    final plotW = math.max(1.0, width - leftPad - rightPad);
    final t = ((localPos.dx - leftPad) / plotW).clamp(0.0, 1.0);
    final idx =
        widget.points.length == 1
            ? 0
            : (t * (widget.points.length - 1)).round().clamp(
              0,
              widget.points.length - 1,
            );
    if (_activeIndex != idx) {
      setState(() => _activeIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p =
        widget.palette ??
        PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    final baseFont = DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final child = CustomPaint(
          size: Size(width, constraints.maxHeight),
          painter: _PoiseTrendPainter(
            points: widget.points,
            unit: widget.unit,
            goalValue: widget.goalValue,
            english: widget.english,
            palette: p,
            activeIndex: _activeIndex,
            showCallouts: widget.showCallouts,
            fontFamily: baseFont,
          ),
        );
        if (!widget.interactive) return child;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateTouch(d.localPosition, width),
          onHorizontalDragStart: (d) => _updateTouch(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _updateTouch(d.localPosition, width),
          onTapUp: (_) => setState(() => _activeIndex = null),
          onHorizontalDragEnd: (_) => setState(() => _activeIndex = null),
          onHorizontalDragCancel: () => setState(() => _activeIndex = null),
          child: child,
        );
      },
    );
  }
}

class _PoiseTrendPainter extends CustomPainter {
  final List<TrendEntry> points;
  final String unit;
  final double? goalValue;
  final bool english;
  final PoiseChartPalette palette;
  final int? activeIndex;
  final bool showCallouts;
  final String fontFamily;

  _PoiseTrendPainter({
    required this.points,
    required this.unit,
    required this.goalValue,
    required this.english,
    required this.palette,
    required this.activeIndex,
    required this.showCallouts,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 20 || size.height <= 40) return;

    const leftPad = 10.0;
    const rightPad = 10.0;
    const topPad = 12.0;
    const bottomPad = 22.0;
    final plot = Rect.fromLTRB(
      leftPad,
      topPad,
      size.width - rightPad,
      size.height - bottomPad,
    );

    final vals = points.map((e) => e.value).toList();
    final minData = vals.reduce(math.min);
    final maxData = vals.reduce(math.max);
    final includeGoal =
        goalValue != null &&
        goalValue!.isFinite &&
        (goalValue! >= minData - (maxData - minData) * 0.45 - 8) &&
        (goalValue! <= maxData + (maxData - minData) * 0.45 + 8);

    var minY = includeGoal ? math.min(minData, goalValue!) : minData;
    var maxY = includeGoal ? math.max(maxData, goalValue!) : maxData;
    final span = maxY - minY;
    final padY = span < 0.3 ? 1.2 : span * 0.08;
    minY -= padY * 1.1;
    maxY += padY * 0.65;
    final yRange = math.max(0.1, maxY - minY);

    double yFor(double v) =>
        plot.bottom - ((v - minY) / yRange) * plot.height;

    final startDay = dayOf(points.first.time);
    final endDay = dayOf(points.last.time);
    final totalDays = endDay.difference(startDay).inDays;

    double xForIndex(int i) {
      if (points.length == 1) return plot.center.dx;
      if (totalDays <= 0) {
        return plot.left + (i / (points.length - 1)) * plot.width;
      }
      final dayDiff = dayOf(points[i].time).difference(startDay).inDays;
      return plot.left + (dayDiff / totalDays) * plot.width;
    }

    // 1. Subtle 3-line inset horizontal hairlines with zero collisions.
    final gridPaint =
        Paint()
          ..color = palette.grid
          ..strokeWidth = 0.8;
    const fractions = [0.18, 0.5, 0.82];
    final tickStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 9.5,
      color: palette.muted.withValues(alpha: .72),
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    for (final f in fractions) {
      final v = minY + yRange * f;
      final y = yFor(v);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final nearStartY = (y - yFor(points.first.value)).abs() < 18;
      if (!nearStartY || !showCallouts) {
        final label = span >= 15 ? v.round().toString() : v.toStringAsFixed(1);
        final tp = TextPainter(
          text: TextSpan(text: label, style: tickStyle),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(plot.left, y - tp.height - 2));
      }
    }

    // 2. Goal line (warm amber dashed) + compact pill.
    if (includeGoal) {
      final gy = yFor(goalValue!).clamp(plot.top, plot.bottom);
      _drawDashedHorizontalLine(
        canvas,
        startX: plot.left,
        endX: plot.right,
        y: gy,
        paint:
            Paint()
              ..color = palette.goal.withValues(alpha: .75)
              ..strokeWidth = 1.1,
      );
      if (showCallouts) {
        final goalText =
            '${english ? 'Goal' : '目标'} ${goalValue!.toStringAsFixed(1)}';
        final tp = TextPainter(
          text: TextSpan(
            text: goalText,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: palette.goal,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        final placeAbove = gy > plot.center.dy;
        final labelY = placeAbove ? gy - tp.height - 4 : gy + 4;
        final labelX = plot.left + 44;
        if (labelX + tp.width < plot.right - 64) {
          tp.paint(canvas, Offset(labelX, labelY));
        }
      }
    }

    // 3. Build raw & smoothed curves.
    final rawOffsets = [
      for (var i = 0; i < points.length; i++)
        Offset(xForIndex(i), yFor(points[i].value)),
    ];
    final useSmoothing = points.length >= 12;
    final smoothedVals =
        useSmoothing ? _computeMovingAverage(vals, 7) : vals;
    final trendOffsets = [
      for (var i = 0; i < points.length; i++)
        Offset(xForIndex(i), yFor(smoothedVals[i])),
    ];

    if (useSmoothing) {
      final rawPath = _buildLinearPath(rawOffsets);
      canvas.drawPath(
        rawPath,
        Paint()
          ..color = palette.primary.withValues(alpha: .26)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final mainPath =
        points.length > 2
            ? _buildSmoothPath(trendOffsets)
            : _buildLinearPath(trendOffsets);

    // Area gradient fill under main curve.
    if (trendOffsets.length >= 2) {
      final fillPath =
          Path.from(mainPath)
            ..lineTo(trendOffsets.last.dx, plot.bottom)
            ..lineTo(trendOffsets.first.dx, plot.bottom)
            ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, plot.top),
            Offset(0, plot.bottom),
            [
              palette.primary.withValues(alpha: palette.dark ? .24 : .18),
              palette.primary.withValues(alpha: 0.0),
            ],
          ),
      );
    }

    // Luminous primary curve stroke.
    canvas.drawPath(
      mainPath,
      Paint()
        ..color = palette.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (!useSmoothing && points.length <= 10) {
      for (var i = 0; i < rawOffsets.length - 1; i++) {
        canvas.drawCircle(
          rawOffsets[i],
          2.8,
          Paint()..color = palette.primary.withValues(alpha: .75),
        );
      }
    }

    // Start & luminous endpoint beacons on actual values.
    final firstPt = rawOffsets.first;
    final lastPt = rawOffsets.last;
    if (rawOffsets.length >= 2) {
      canvas.drawCircle(
        firstPt,
        3.2,
        Paint()..color = palette.primary.withValues(alpha: .6),
      );
    }
    canvas.drawCircle(
      lastPt,
      9.0,
      Paint()..color = palette.primary.withValues(alpha: .22),
    );
    canvas.drawCircle(lastPt, 4.5, Paint()..color = palette.primary);
    canvas.drawCircle(
      lastPt,
      2.0,
      Paint()..color = palette.dark ? palette.bgBottom : Colors.white,
    );

    // 4. Clean start / latest callout pills (skipped during active scrubbing).
    if (showCallouts && activeIndex == null) {
      final pillStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: palette.text,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      );
      final pillBg =
          palette.dark
              ? const Color(0xFF182423).withValues(alpha: .92)
              : Colors.white.withValues(alpha: .94);

      final pillBounds = Rect.fromLTRB(
        plot.left,
        0,
        plot.right,
        plot.bottom,
      );
      if (points.length >= 2) {
        final risingAtStart =
            trendOffsets.length >= 2 && trendOffsets[1].dy < firstPt.dy;
        _drawPillLabel(
          canvas,
          text: points.first.value.toStringAsFixed(1),
          anchor: Offset(firstPt.dx + 4, firstPt.dy),
          bounds: pillBounds,
          style: pillStyle,
          bgColor: pillBg,
          borderColor: palette.border,
          alignRight: false,
          placeAbove: !risingAtStart,
        );
      }
      _drawPillLabel(
        canvas,
        text: formatPoiseValue(points.last.value, unit: unit),
        anchor: lastPt,
        bounds: pillBounds,
        style: pillStyle.copyWith(color: palette.primary),
        bgColor: pillBg,
        borderColor: palette.primary.withValues(alpha: .45),
        alignRight: true,
        placeAbove: lastPt.dy > plot.top + 28,
      );
    }

    // 5. Bottom X-axis date ticks (3 clean dates, never clipped).
    final dateStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 10,
      color: palette.muted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    final tickIndices =
        points.length == 1
            ? [0]
            : points.length == 2
            ? [0, 1]
            : [0, points.length ~/ 2, points.length - 1];
    for (var k = 0; k < tickIndices.length; k++) {
      final pt = points[tickIndices[k]];
      final label = '${pt.time.month}/${pt.time.day}';
      final tp = TextPainter(
        text: TextSpan(text: label, style: dateStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      var dx = xForIndex(tickIndices[k]) - tp.width / 2;
      dx = dx.clamp(plot.left, math.max(plot.left, plot.right - tp.width));
      tp.paint(canvas, Offset(dx, size.height - 17));
    }

    // 6. Active touch scrubbing crosshair + floating glass tooltip.
    if (activeIndex != null &&
        activeIndex! >= 0 &&
        activeIndex! < points.length) {
      final idx = activeIndex!;
      final pt = points[idx];
      final pos = rawOffsets[idx];
      canvas.drawLine(
        Offset(pos.dx, plot.top),
        Offset(pos.dx, plot.bottom),
        Paint()
          ..color = palette.primary.withValues(alpha: .45)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(
        pos,
        5.5,
        Paint()..color = palette.primary,
      );
      canvas.drawCircle(
        pos,
        2.5,
        Paint()..color = Colors.white,
      );
      _drawPillLabel(
        canvas,
        text:
            '${dateLabel(pt.time)} · ${formatPoiseValue(pt.value, unit: unit)}',
        anchor: Offset(pos.dx, plot.top + 22),
        bounds: Rect.fromLTRB(plot.left, 2, plot.right, plot.bottom),
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
        bgColor: palette.tooltipBg.withValues(alpha: .95),
        borderColor: palette.primary.withValues(alpha: .5),
        alignRight: pos.dx > plot.center.dx,
        placeAbove: true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PoiseTrendPainter old) =>
      old.points != points ||
      old.activeIndex != activeIndex ||
      old.goalValue != goalValue ||
      old.palette.dark != palette.dark;
}

class PoiseDualTrackCanvas extends StatefulWidget {
  final List<TrendEntry> primaryPoints;
  final String primaryLabel;
  final String primaryUnit;
  final List<TrendEntry> secondaryPoints;
  final String secondaryLabel;
  final String secondaryUnit;
  final PoiseChartPalette? palette;
  final bool interactive;

  const PoiseDualTrackCanvas({
    super.key,
    required this.primaryPoints,
    required this.primaryLabel,
    required this.primaryUnit,
    required this.secondaryPoints,
    required this.secondaryLabel,
    required this.secondaryUnit,
    this.palette,
    this.interactive = true,
  });

  @override
  State<PoiseDualTrackCanvas> createState() => _PoiseDualTrackCanvasState();
}

class _PoiseDualTrackCanvasState extends State<PoiseDualTrackCanvas> {
  double? _scrubRatio;

  void _updateScrub(Offset localPos, double width) {
    if (!widget.interactive || widget.primaryPoints.isEmpty) return;
    const pad = 10.0;
    final ratio = ((localPos.dx - pad) / math.max(1.0, width - pad * 2)).clamp(
      0.0,
      1.0,
    );
    setState(() => _scrubRatio = ratio);
  }

  @override
  Widget build(BuildContext context) {
    final p =
        widget.palette ??
        PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    final baseFont = DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final child = CustomPaint(
          size: Size(w, constraints.maxHeight),
          painter: _PoiseDualTrackPainter(
            primaryPoints: widget.primaryPoints,
            primaryLabel: widget.primaryLabel,
            primaryUnit: widget.primaryUnit,
            secondaryPoints: widget.secondaryPoints,
            secondaryLabel: widget.secondaryLabel,
            secondaryUnit: widget.secondaryUnit,
            palette: p,
            scrubRatio: _scrubRatio,
            fontFamily: baseFont,
          ),
        );
        if (!widget.interactive) return child;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateScrub(d.localPosition, w),
          onHorizontalDragStart: (d) => _updateScrub(d.localPosition, w),
          onHorizontalDragUpdate: (d) => _updateScrub(d.localPosition, w),
          onTapUp: (_) => setState(() => _scrubRatio = null),
          onHorizontalDragEnd: (_) => setState(() => _scrubRatio = null),
          onHorizontalDragCancel: () => setState(() => _scrubRatio = null),
          child: child,
        );
      },
    );
  }
}

class _PoiseDualTrackPainter extends CustomPainter {
  final List<TrendEntry> primaryPoints;
  final String primaryLabel;
  final String primaryUnit;
  final List<TrendEntry> secondaryPoints;
  final String secondaryLabel;
  final String secondaryUnit;
  final PoiseChartPalette palette;
  final double? scrubRatio;
  final String fontFamily;

  _PoiseDualTrackPainter({
    required this.primaryPoints,
    required this.primaryLabel,
    required this.primaryUnit,
    required this.secondaryPoints,
    required this.secondaryLabel,
    required this.secondaryUnit,
    required this.palette,
    required this.scrubRatio,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (primaryPoints.isEmpty || size.width <= 30 || size.height <= 90) return;

    const padH = 10.0;
    const bottomAxisH = 20.0;
    const gapH = 14.0;
    final usableH = size.height - bottomAxisH - gapH;
    final trackH = usableH / 2;

    final topTrackRect = Rect.fromLTWH(padH, 0, size.width - padH * 2, trackH);
    final bottomTrackRect = Rect.fromLTWH(
      padH,
      trackH + gapH,
      size.width - padH * 2,
      trackH,
    );

    final allTimes = [
      ...primaryPoints.map((e) => dayOf(e.time)),
      ...secondaryPoints.map((e) => dayOf(e.time)),
    ]..sort();
    final minDay = allTimes.first;
    final maxDay = allTimes.last;
    final totalDays = math.max(1, maxDay.difference(minDay).inDays);

    double xForDate(DateTime dt) =>
        topTrackRect.left +
        (dayOf(dt).difference(minDay).inDays / totalDays) * topTrackRect.width;

    void paintSingleTrack({
      required Rect bounds,
      required List<TrendEntry> pts,
      required String label,
      required String unit,
      required Color color,
    }) {
      // Inline track header label + right start->latest
      final headerStyle = TextStyle(
        fontFamily: fontFamily,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: color,
      );
      final tpLeft = TextPainter(
        text: TextSpan(text: label, style: headerStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tpLeft.paint(canvas, Offset(bounds.left, bounds.top + 2));

      if (pts.isNotEmpty) {
        final summary =
            pts.length > 1
                ? '${pts.first.value.toStringAsFixed(1)}  /  ${formatPoiseValue(pts.last.value, unit: unit)}'
                : formatPoiseValue(pts.last.value, unit: unit);
        final tpRight = TextPainter(
          text: TextSpan(
            text: summary,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 10,
              color: palette.muted,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tpRight.paint(
          canvas,
          Offset(bounds.right - tpRight.width, bounds.top + 2),
        );
      }

      if (pts.isEmpty) return;
      final plot = Rect.fromLTRB(
        bounds.left,
        bounds.top + 20,
        bounds.right,
        bounds.bottom - 6,
      );

      final vals = pts.map((e) => e.value).toList();
      var minY = vals.reduce(math.min);
      var maxY = vals.reduce(math.max);
      final span = maxY - minY;
      final pad = span < 0.2 ? 1.0 : span * 0.16;
      minY -= pad;
      maxY += pad;
      final rangeY = math.max(0.1, maxY - minY);

      final offsets = [
        for (final pt in pts)
          Offset(
            xForDate(pt.time),
            plot.bottom - ((pt.value - minY) / rangeY) * plot.height,
          ),
      ];

      final smoothVals =
          pts.length >= 12 ? _computeMovingAverage(vals, 7) : vals;
      final smoothOffsets = [
        for (var i = 0; i < pts.length; i++)
          Offset(
            xForDate(pts[i].time),
            plot.bottom - ((smoothVals[i] - minY) / rangeY) * plot.height,
          ),
      ];

      final path =
          smoothOffsets.length > 2
              ? _buildSmoothPath(smoothOffsets)
              : _buildLinearPath(smoothOffsets);

      if (smoothOffsets.length >= 2) {
        final area =
            Path.from(path)
              ..lineTo(smoothOffsets.last.dx, plot.bottom)
              ..lineTo(smoothOffsets.first.dx, plot.bottom)
              ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, plot.top),
              Offset(0, plot.bottom),
              [
                color.withValues(alpha: palette.dark ? .22 : .16),
                color.withValues(alpha: 0.0),
              ],
            ),
        );
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final endPt = offsets.last;
      canvas.drawCircle(endPt, 6.5, Paint()..color = color.withValues(alpha: .22));
      canvas.drawCircle(endPt, 3.6, Paint()..color = color);
      canvas.drawCircle(
        endPt,
        1.5,
        Paint()..color = palette.dark ? palette.bgBottom : Colors.white,
      );
    }

    paintSingleTrack(
      bounds: topTrackRect,
      pts: primaryPoints,
      label: primaryLabel,
      unit: primaryUnit,
      color: palette.primary,
    );

    final dividerY = trackH + gapH * 0.5;
    canvas.drawLine(
      Offset(padH, dividerY),
      Offset(size.width - padH, dividerY),
      Paint()
        ..color = palette.grid
        ..strokeWidth = 0.8,
    );

    paintSingleTrack(
      bounds: bottomTrackRect,
      pts: secondaryPoints,
      label: secondaryLabel,
      unit: secondaryUnit,
      color: palette.secondary,
    );

    // Unified date axis.
    final dateStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 9.5,
      color: palette.muted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    final midDay = DateTime(
      minDay.year,
      minDay.month,
      minDay.day + totalDays ~/ 2,
    );
    for (final d in [minDay, midDay, maxDay]) {
      final label = '${d.month}/${d.day}';
      final tp = TextPainter(
        text: TextSpan(text: label, style: dateStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final x = (topTrackRect.left +
              (d.difference(minDay).inDays / totalDays) * topTrackRect.width -
              tp.width / 2)
          .clamp(topTrackRect.left, topTrackRect.right - tp.width);
      tp.paint(canvas, Offset(x, size.height - 15));
    }

    // Active scrub crosshair across both tracks.
    if (scrubRatio != null) {
      final targetX = topTrackRect.left + scrubRatio! * topTrackRect.width;
      final targetDay = minDay.add(
        Duration(days: (scrubRatio! * totalDays).round()),
      );
      TrendEntry? nearest(List<TrendEntry> list) {
        if (list.isEmpty) return null;
        var best = list.first;
        var bestDist = (dayOf(best.time).difference(targetDay).inDays).abs();
        for (final item in list) {
          final d = (dayOf(item.time).difference(targetDay).inDays).abs();
          if (d < bestDist) {
            bestDist = d;
            best = item;
          }
        }
        return best;
      }

      canvas.drawLine(
        Offset(targetX, 18),
        Offset(targetX, size.height - bottomAxisH),
        Paint()
          ..color = palette.primary.withValues(alpha: .45)
          ..strokeWidth = 1.0,
      );

      final pMatch = nearest(primaryPoints);
      final sMatch = nearest(secondaryPoints);
      final tipParts = <String>[
        if (pMatch != null) dateLabel(pMatch.time),
        if (pMatch != null)
          formatPoiseValue(pMatch.value, unit: primaryUnit),
        if (sMatch != null)
          formatPoiseValue(sMatch.value, unit: secondaryUnit),
      ];
      _drawPillLabel(
        canvas,
        text: tipParts.join(' · '),
        anchor: Offset(targetX, dividerY),
        bounds: Rect.fromLTRB(padH, 16, size.width - padH, size.height - 20),
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
        bgColor: palette.tooltipBg.withValues(alpha: .95),
        borderColor: palette.primary.withValues(alpha: .5),
        alignRight: targetX > topTrackRect.center.dx,
        placeAbove: true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PoiseDualTrackPainter old) =>
      old.primaryPoints != primaryPoints ||
      old.secondaryPoints != secondaryPoints ||
      old.scrubRatio != scrubRatio ||
      old.palette.dark != palette.dark;
}

class PoiseMonthlyBarCanvas extends StatefulWidget {
  final List<PoiseBarDatum> bars;
  final String unit;
  final bool english;
  final PoiseChartPalette? palette;
  final bool interactive;

  const PoiseMonthlyBarCanvas({
    super.key,
    required this.bars,
    required this.unit,
    this.english = false,
    this.palette,
    this.interactive = true,
  });

  @override
  State<PoiseMonthlyBarCanvas> createState() => _PoiseMonthlyBarCanvasState();
}

class _PoiseMonthlyBarCanvasState extends State<PoiseMonthlyBarCanvas> {
  int? _activeBar;

  void _updateTouch(Offset localPos, double width) {
    if (!widget.interactive || widget.bars.isEmpty) return;
    const padH = 8.0;
    final slotW = math.max(1.0, (width - padH * 2) / widget.bars.length);
    final idx = ((localPos.dx - padH) / slotW).floor().clamp(
      0,
      widget.bars.length - 1,
    );
    if (_activeBar != idx) {
      setState(() => _activeBar = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p =
        widget.palette ??
        PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    final baseFont = DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final child = CustomPaint(
          size: Size(w, constraints.maxHeight),
          painter: _PoiseBarPainter(
            bars: widget.bars,
            unit: widget.unit,
            english: widget.english,
            palette: p,
            activeBar: _activeBar,
            fontFamily: baseFont,
          ),
        );
        if (!widget.interactive) return child;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateTouch(d.localPosition, w),
          onHorizontalDragStart: (d) => _updateTouch(d.localPosition, w),
          onHorizontalDragUpdate: (d) => _updateTouch(d.localPosition, w),
          onTapUp: (_) => setState(() => _activeBar = null),
          onHorizontalDragEnd: (_) => setState(() => _activeBar = null),
          onHorizontalDragCancel: () => setState(() => _activeBar = null),
          child: child,
        );
      },
    );
  }
}

class _PoiseBarPainter extends CustomPainter {
  final List<PoiseBarDatum> bars;
  final String unit;
  final bool english;
  final PoiseChartPalette palette;
  final int? activeBar;
  final String fontFamily;

  _PoiseBarPainter({
    required this.bars,
    required this.unit,
    required this.english,
    required this.palette,
    required this.activeBar,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty || size.width <= 30 || size.height <= 50) return;

    const padH = 8.0;
    const topPad = 24.0;
    const bottomPad = 24.0;
    final plot = Rect.fromLTRB(
      padH,
      topPad,
      size.width - padH,
      size.height - bottomPad,
    );

    final vals = bars.map((b) => b.value).toList();
    final minVal = vals.reduce(math.min);
    final maxVal = vals.reduce(math.max);
    final span = maxVal - minVal;
    final baseMin = math.max(0.0, minVal - (span < 1.0 ? 4.0 : span * 0.45));
    final baseMax = maxVal + (span < 1.0 ? 2.0 : span * 0.14);
    final yRange = math.max(0.1, baseMax - baseMin);

    // Subtle baseline hairline.
    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      Paint()
        ..color = palette.grid
        ..strokeWidth = 0.8,
    );

    final slotW = plot.width / bars.length;
    final barW = (slotW * 0.54).clamp(10.0, 26.0);
    final valFontSize = bars.length > 8 ? 9.0 : 10.0;
    final showEveryOtherMonth = bars.length > 9 && size.width < 310;

    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final cx = plot.left + slotW * (i + 0.5);
      final frac = ((b.value - baseMin) / yRange).clamp(0.08, 1.0);
      final barTop = plot.bottom - frac * plot.height;
      final rect = Rect.fromLTWH(
        cx - barW / 2,
        barTop,
        barW,
        plot.bottom - barTop,
      );

      final isHighlight = activeBar == i || (activeBar == null && i == bars.length - 1);
      final rrect = RRect.fromRectAndCorners(
        rect,
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(cx, rect.top),
            Offset(cx, rect.bottom),
            isHighlight
                ? [palette.primary, palette.primary.withValues(alpha: .42)]
                : [
                  palette.primary.withValues(alpha: palette.dark ? .46 : .48),
                  palette.primary.withValues(alpha: palette.dark ? .12 : .14),
                ],
          ),
      );

      // Value directly above bar top.
      final valLabel = formatPoiseValue(b.value, compact: true);
      final valTp = TextPainter(
        text: TextSpan(
          text: valLabel,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: valFontSize,
            fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w600,
            color: isHighlight ? palette.primary : palette.muted,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      valTp.paint(
        canvas,
        Offset(
          (cx - valTp.width / 2).clamp(
            plot.left,
            math.max(plot.left, plot.right - valTp.width),
          ),
          barTop - valTp.height - 4,
        ),
      );

      // Bottom month label.
      final showMonth =
          !showEveryOtherMonth || i % 2 == 0 || i == bars.length - 1;
      if (showMonth) {
        final mTp = TextPainter(
          text: TextSpan(
            text: b.shortLabel,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 9.5,
              fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
              color: isHighlight ? palette.text : palette.muted,
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        mTp.paint(
          canvas,
          Offset(
            (cx - mTp.width / 2).clamp(
              plot.left,
              math.max(plot.left, plot.right - mTp.width),
            ),
            size.height - 17,
          ),
        );
      }
    }

    if (activeBar != null && activeBar! >= 0 && activeBar! < bars.length) {
      final b = bars[activeBar!];
      final cx = plot.left + slotW * (activeBar! + 0.5);
      _drawPillLabel(
        canvas,
        text:
            '${b.fullLabel} · ${english ? 'Avg' : '月均'} ${formatPoiseValue(b.value, unit: unit)} (${b.count}d)',
        anchor: Offset(cx, plot.top + 18),
        bounds: Rect.fromLTRB(plot.left, 2, plot.right, plot.bottom),
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
        bgColor: palette.tooltipBg.withValues(alpha: .95),
        borderColor: palette.primary.withValues(alpha: .5),
        alignRight: cx > plot.center.dx,
        placeAbove: true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PoiseBarPainter old) =>
      old.bars != bars ||
      old.activeBar != activeBar ||
      old.palette.dark != palette.dark;
}

class PoisePosterLogo extends StatelessWidget {
  final double size;
  final Color borderColor;
  final bool dark;

  const PoisePosterLogo({
    super.key,
    required this.size,
    required this.borderColor,
    required this.dark,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * 0.27),
      border: Border.all(color: borderColor, width: 0.8),
      boxShadow: [
        BoxShadow(
          color: (dark ? Colors.black : borderColor).withValues(
            alpha: dark ? 0.35 : 0.16,
          ),
          blurRadius: size * 0.28,
          offset: Offset(0, size * 0.08),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular((size * 0.27) - 0.6),
      child: SizedBox(
        width: size,
        height: size,
        child: const CustomPaint(painter: PoiseVectorLogoPainter()),
      ),
    ),
  );
}

const String kPoiseWebsiteUrl = 'https://poise.onepeak.cn';

final QrImage poiseWebsiteQrImage = QrImage(
  QrCode.fromData(
    data: kPoiseWebsiteUrl,
    errorCorrectLevel: QrErrorCorrectLevel.M,
  ),
);

/// Crisp white-backed ISO/IEC 18004 QR code badge linking to the official Poise site.
class PoiseWebsiteQrBadge extends StatelessWidget {
  final double size;
  final double quietZone;
  final Color? borderColor;
  final Color moduleColor;
  final bool dark;

  const PoiseWebsiteQrBadge({
    super.key,
    this.size = 62,
    this.quietZone = 6,
    this.borderColor,
    this.moduleColor = const Color(0xFF0B1715),
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedBorder =
        borderColor ??
        (dark
            ? Colors.white.withValues(alpha: 0.16)
            : const Color(0xFFDCE7E5));
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(quietZone),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: resolvedBorder, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: (dark ? Colors.black : const Color(0xFF147A70)).withValues(
              alpha: dark ? 0.28 : 0.08,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _PoiseQrPainter(
          qrImage: poiseWebsiteQrImage,
          color: moduleColor,
        ),
        size: Size.square(size - quietZone * 2),
      ),
    );
  }
}

class _PoiseQrPainter extends CustomPainter {
  final QrImage qrImage;
  final Color color;

  const _PoiseQrPainter({required this.qrImage, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final n = qrImage.moduleCount;
    if (n <= 0) return;
    final cell = size.width / n;
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          // Avoid subpixel gaps between adjacent dark modules when rasterized.
          ..isAntiAlias = false;

    for (var row = 0; row < n; row++) {
      for (var col = 0; col < n; col++) {
        if (qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTRB(
              col * cell,
              row * cell,
              (col + 1) * cell,
              (row + 1) * cell,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PoiseQrPainter old) =>
      old.qrImage != qrImage || old.color != color;
}

class PoiseSharePoster extends StatelessWidget {
  final String title;
  final String dateRangeLabel;
  final String heroValue;
  final String heroUnit;
  final String subtitleText;
  final List<({String label, String value})> stats;
  final Widget chart;
  final bool dark;

  const PoiseSharePoster({
    super.key,
    required this.title,
    required this.dateRangeLabel,
    required this.heroValue,
    required this.heroUnit,
    required this.subtitleText,
    required this.stats,
    required this.chart,
    this.dark = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = PoiseChartPalette.fromBrightness(
      dark ? Brightness.dark : Brightness.light,
    );
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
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
            // Soft ambient glow in top-right corner.
            Positioned(
              top: -70,
              right: -70,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [p.glow, Colors.transparent],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                                tr(context, 'Poise'),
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
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: p.border, width: .6),
                          ),
                          child: Text(
                            dateRangeLabel,
                            style: TextStyle(
                              fontSize: 10,
                              color: p.muted,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.muted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            heroValue,
                            style: TextStyle(
                              fontSize: 38,
                              height: 1.05,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                              letterSpacing: -1.0,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (heroUnit.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Text(
                          heroUnit,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitleText,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.muted,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  Expanded(child: chart),
                  const SizedBox(height: 12),
                  if (stats.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border, width: .7),
                      ),
                      child: Row(
                        children: [
                          for (var i = 0; i < stats.length; i++) ...[
                            if (i > 0)
                              Container(
                                width: 0.7,
                                height: 24,
                                margin: const EdgeInsets.symmetric(horizontal: 6),
                                color: p.border,
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    stats[i].label,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.muted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      stats[i].value,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                        fontFeatures: const [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      PoisePosterLogo(
                        size: 22,
                        borderColor: p.primary.withValues(alpha: .35),
                        dark: p.dark,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tr(context, 'Poise · 记录每一次轻盈的变化'),
                              style: TextStyle(
                                fontSize: 9.5,
                                color: p.muted.withValues(alpha: .82),
                                letterSpacing: .2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'poise.onepeak.cn',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: p.primary.withValues(alpha: .95),
                                letterSpacing: .2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      PoiseWebsiteQrBadge(
                        size: 34,
                        quietZone: 3.5,
                        dark: p.dark,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
