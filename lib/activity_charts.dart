import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'activity_core.dart';
import 'design.dart';
import 'poise_charts.dart';

class ActivityStepsBarChart extends StatelessWidget {
  final List<ActivityTrendBucket> buckets;
  final int stepGoal;
  final PoiseChartPalette palette;
  final bool english;
  final bool isDaily;

  const ActivityStepsBarChart({
    super.key,
    required this.buckets,
    required this.stepGoal,
    required this.palette,
    required this.english,
    required this.isDaily,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    if (buckets.isEmpty) return const SizedBox.shrink();

    double maxVal = stepGoal.toDouble();
    for (final b in buckets) {
      if (b.steps != null && b.steps! > maxVal) {
        maxVal = b.steps!;
      }
    }
    final niceMax = ((maxVal * 1.18) / 2000).ceil() * 2000.0;
    final safeMax = math.max(4000.0, niceMax);
    final labelStep = math.max(1, (buckets.length / 5).ceil());

    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = math.max(120.0, constraints.maxWidth - 44);
        final slotWidth = chartWidth / buckets.length;
        final barWidth = (slotWidth * 0.58).clamp(3.0, 20.0);
        final radius = BorderRadius.vertical(
          top: Radius.circular(math.min(6.0, barWidth / 2)),
        );

        final hitColor = p.greenAccent;
        final belowColor =
            palette.dark
                ? const Color(0xFF4A6B62)
                : const Color(0xFF9AC5B6);

        return BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: safeMax,
            minY: 0,
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: safeMax / 4,
              getDrawingHorizontalLine:
                  (_) => FlLine(color: palette.grid, strokeWidth: 0.8),
            ),
            borderData: FlBorderData(show: false),
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                HorizontalLine(
                  y: stepGoal.toDouble(),
                  color: p.accentColor.withValues(alpha: 0.65),
                  strokeWidth: 1.2,
                  dashArray: const [5, 4],
                ),
              ],
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 40,
                  interval: safeMax / 4,
                  getTitlesWidget: (value, meta) {
                    if (value < 0) return const SizedBox.shrink();
                    final label =
                        value == 0
                            ? '0'
                            : value >= 1000
                            ? '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}k'
                            : value.round().toString();
                    return SideTitleWidget(
                      meta: meta,
                      space: 6,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 9.5,
                          color: palette.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  getTitlesWidget: (value, meta) {
                    final i = value.toInt();
                    if (i < 0 || i >= buckets.length) {
                      return const SizedBox.shrink();
                    }
                    final show =
                        i == 0 ||
                        i == buckets.length - 1 ||
                        (i % labelStep == 0 && buckets.length - 1 - i >= labelStep / 2);
                    if (!show) return const SizedBox.shrink();
                    return SideTitleWidget(
                      meta: meta,
                      space: 5,
                      child: Text(
                        buckets[i].label,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 9.5,
                          color: palette.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              enabled: true,
              touchTooltipData: BarTouchTooltipData(
                tooltipRoundedRadius: 10,
                getTooltipColor:
                    (_) =>
                        palette.dark
                            ? const Color(0xFF1F262D)
                            : const Color(0xFF14211D),
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final idx = group.x;
                  if (idx < 0 || idx >= buckets.length) return null;
                  final b = buckets[idx];
                  if (b.steps == null || b.steps! <= 0) return null;
                  final stepsStr = formatSteps(b.steps!.round());
                  final unitLabel = english ? 'steps' : '步';
                  final avgTag =
                      isDaily ? '' : (english ? ' avg' : ' 日均');
                  final kcalLine =
                      (b.activeKcal != null && b.activeKcal! > 0)
                          ? '\n${b.activeKcal!.round()} kcal'
                          : '';
                  return BarTooltipItem(
                    '${b.label}\n$stepsStr $unitLabel$avgTag$kcalLine',
                    const TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < buckets.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: buckets[i].steps ?? 0,
                      width: barWidth,
                      borderRadius: radius,
                      color:
                          buckets[i].steps == null || buckets[i].steps! <= 0
                              ? Colors.transparent
                              : (buckets[i].steps! >= stepGoal
                                  ? hitColor
                                  : belowColor),
                    ),
                  ],
                ),
            ],
          ),
          duration: const Duration(milliseconds: 180),
        );
      },
    );
  }
}
