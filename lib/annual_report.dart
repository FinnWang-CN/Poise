import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'ai_service.dart';
import 'language.dart';
import 'model.dart';
import 'poise_charts.dart';

enum AnnualPosterTheme { midnightTeal, obsidianGold, porcelainLight }

enum AnnualPosterFormat { longPoster, cardDeck }

enum AnnualDeckSlideKind {
  cover,
  weightJourney,
  rhythmHeatmap,
  bodyComposition,
  weighInHabits,
  yoyComparison,
  closingMedal,
}

List<AnnualDeckSlideKind> annualDeckSlides(AnnualReportStats stats) => [
  AnnualDeckSlideKind.cover,
  if (stats.weightPoints.isNotEmpty) AnnualDeckSlideKind.weightJourney,
  if (stats.monthlyBars.length >= 2 || stats.totalLoggedDays > 0)
    AnnualDeckSlideKind.rhythmHeatmap,
  if (stats.hasBodyComposition) AnnualDeckSlideKind.bodyComposition,
  if (stats.totalLoggedDays > 0) AnnualDeckSlideKind.weighInHabits,
  if (stats.yoy != null) AnnualDeckSlideKind.yoyComparison,
  AnnualDeckSlideKind.closingMedal,
];

PoiseChartPalette annualPosterPalette(AnnualPosterTheme theme) {
  switch (theme) {
    case AnnualPosterTheme.midnightTeal:
      return PoiseChartPalette(
        dark: true,
        bgTop: const Color(0xFF101317),
        bgBottom: const Color(0xFF0B1012),
        glow: const Color(0xFF1FD192).withValues(alpha: .16),
        cardSurface: Colors.white.withValues(alpha: .048),
        border: const Color(0xFF1FD192).withValues(alpha: .18),
        primary: const Color(0xFF1FD192),
        secondary: const Color(0xFF4DB5E8),
        goal: const Color(0xFFFFA052),
        text: const Color(0xFFF2F4F7),
        muted: const Color(0xFF8A929D),
        grid: Colors.white.withValues(alpha: .07),
        tooltipBg: const Color(0xFF182226),
      );
    case AnnualPosterTheme.obsidianGold:
      return PoiseChartPalette(
        dark: true,
        bgTop: const Color(0xFF17120B),
        bgBottom: const Color(0xFF080604),
        glow: const Color(0xFFF2C96B).withValues(alpha: .17),
        cardSurface: const Color(0xFFF2C96B).withValues(alpha: .055),
        border: const Color(0xFFF2C96B).withValues(alpha: .20),
        primary: const Color(0xFFF2C96B),
        secondary: const Color(0xFF6EE7C8),
        goal: const Color(0xFF6EE7C8),
        text: const Color(0xFFFAF4E8),
        muted: const Color(0xFFAA9D86),
        grid: const Color(0xFFF2C96B).withValues(alpha: .08),
        tooltipBg: const Color(0xFF201910),
      );
    case AnnualPosterTheme.porcelainLight:
      return PoiseChartPalette(
        dark: false,
        bgTop: const Color(0xFFF7FAF8),
        bgBottom: const Color(0xFFEDF4F1),
        glow: const Color(0xFF00B578).withValues(alpha: .10),
        cardSurface: Colors.white.withValues(alpha: .82),
        border: const Color(0xFF00B578).withValues(alpha: .16),
        primary: const Color(0xFF00B578),
        secondary: const Color(0xFF2D9CDB),
        goal: const Color(0xFFFF7D29),
        text: const Color(0xFF14191F),
        muted: const Color(0xFF64707A),
        grid: const Color(0xFF00B578).withValues(alpha: .08),
        tooltipBg: Colors.white,
      );
  }
}

class _AnnualThemeVisuals {
  final PoiseChartPalette base;
  final Color bgMid;
  final Color auroraSecondary;
  final Color medalLight;
  final Color medalMid;
  final Color medalDark;
  final List<Color> heroGradient;

  const _AnnualThemeVisuals({
    required this.base,
    required this.bgMid,
    required this.auroraSecondary,
    required this.medalLight,
    required this.medalMid,
    required this.medalDark,
    required this.heroGradient,
  });

  factory _AnnualThemeVisuals.of(AnnualPosterTheme theme) {
    final p = annualPosterPalette(theme);
    switch (theme) {
      case AnnualPosterTheme.midnightTeal:
        return _AnnualThemeVisuals(
          base: p,
          bgMid: const Color(0xFF121A1D),
          auroraSecondary: const Color(0xFF4DB5E8),
          medalLight: const Color(0xFFA6F7D8),
          medalMid: const Color(0xFF1FD192),
          medalDark: const Color(0xFF0A523B),
          heroGradient: const [
            Color(0xFFFFFFFF),
            Color(0xFF9DF2D2),
            Color(0xFF1FD192),
          ],
        );
      case AnnualPosterTheme.obsidianGold:
        return _AnnualThemeVisuals(
          base: p,
          bgMid: const Color(0xFF100C07),
          auroraSecondary: const Color(0xFFE87A5D),
          medalLight: const Color(0xFFFFF0C2),
          medalMid: const Color(0xFFF2C96B),
          medalDark: const Color(0xFF7D5717),
          heroGradient: const [
            Color(0xFFFFF9EA),
            Color(0xFFF6D98C),
            Color(0xFFDAA43E),
          ],
        );
      case AnnualPosterTheme.porcelainLight:
        return _AnnualThemeVisuals(
          base: p,
          bgMid: const Color(0xFFF1F7F4),
          auroraSecondary: const Color(0xFF2D9CDB),
          medalLight: const Color(0xFF34D399),
          medalMid: const Color(0xFF00B578),
          medalDark: const Color(0xFF046C4E),
          heroGradient: const [
            Color(0xFF14191F),
            Color(0xFF009965),
            Color(0xFF00B578),
          ],
        );
    }
  }
}

class ExtraMetricHighlight {
  final String key;
  final String label;
  final String unit;
  final double first;
  final double latest;
  final double delta;

  const ExtraMetricHighlight({
    required this.key,
    required this.label,
    required this.unit,
    required this.first,
    required this.latest,
    required this.delta,
  });
}

class AnnualYoYStats {
  final int prevYear;
  final int currYear;
  final int prevLoggedDays;
  final int currLoggedDays;
  final int prevStreak;
  final int currStreak;
  final double? prevWeightDelta;
  final double? currWeightDelta;
  final double? prevFatDelta;
  final double? currFatDelta;

  const AnnualYoYStats({
    required this.prevYear,
    required this.currYear,
    required this.prevLoggedDays,
    required this.currLoggedDays,
    required this.prevStreak,
    required this.currStreak,
    this.prevWeightDelta,
    this.currWeightDelta,
    this.prevFatDelta,
    this.currFatDelta,
  });
}

class AnnualReportStats {
  final int? year;
  final DateTime windowStart;
  final DateTime windowEnd;
  final DateTime? firstRecordDate;
  final DateTime? lastRecordDate;
  final List<TrendEntry> weightPoints;
  final List<TrendEntry> fatPoints;
  final List<TrendEntry> bmiPoints;
  final List<PoiseBarDatum> monthlyBars;
  final int totalLoggedDays;
  final int spanDays;
  final int longestStreak;
  final Map<DateTime, int> recordedDayCounts;
  final String? favoriteSlotLabel;
  final int favoriteSlotPercent;
  final List<int> timeSlotCounts;
  final String? earliestTimeLabel;
  final String? bestMonthLabel;
  final String? bestMonthSummary;
  final double? weightFirst;
  final double? weightLatest;
  final double? weightLowest;
  final double? weightDelta;
  final double goalDisplay;
  final String weightUnit;
  final String? funEquivalence;
  final double? fatFirst;
  final double? fatLatest;
  final double? fatDelta;
  final double? bmiStart;
  final double? bmiLatest;
  final String? bmiStartStage;
  final String? bmiLatestStage;
  final int bmiStagesImproved;
  final List<ExtraMetricHighlight> extraHighlights;
  final AnnualYoYStats? yoy;
  final String personaTitle;
  final String personaBadge;
  final String defaultReflection;

  const AnnualReportStats({
    required this.year,
    required this.windowStart,
    required this.windowEnd,
    required this.firstRecordDate,
    required this.lastRecordDate,
    required this.weightPoints,
    required this.fatPoints,
    required this.bmiPoints,
    required this.monthlyBars,
    required this.totalLoggedDays,
    required this.spanDays,
    required this.longestStreak,
    required this.recordedDayCounts,
    required this.favoriteSlotLabel,
    required this.favoriteSlotPercent,
    this.timeSlotCounts = const [0, 0, 0, 0],
    required this.earliestTimeLabel,
    required this.bestMonthLabel,
    required this.bestMonthSummary,
    required this.weightFirst,
    required this.weightLatest,
    required this.weightLowest,
    required this.weightDelta,
    required this.goalDisplay,
    required this.weightUnit,
    required this.funEquivalence,
    required this.fatFirst,
    required this.fatLatest,
    required this.fatDelta,
    required this.bmiStart,
    required this.bmiLatest,
    required this.bmiStartStage,
    required this.bmiLatestStage,
    required this.bmiStagesImproved,
    required this.extraHighlights,
    this.yoy,
    required this.personaTitle,
    required this.personaBadge,
    required this.defaultReflection,
  });

  bool get hasBodyComposition =>
      fatFirst != null || bmiStart != null || extraHighlights.isNotEmpty;
}

List<int> availableAnnualYears(BodyData data) {
  final years = <int>{};
  for (final r in data.allRecords) {
    years.add(r.time.year);
  }
  final list = years.toList()..sort((a, b) => b.compareTo(a));
  return list;
}

int _bmiTierIndex(double bmi) {
  if (bmi < 18.5) return 0; // Underweight
  if (bmi < 24.0) return 1; // Normal (Chinese WS/T 428)
  if (bmi < 28.0) return 2; // Overweight
  return 3; // Obese
}

String _bmiTierName(int tier, {required bool english}) {
  if (english) {
    switch (tier) {
      case 0:
        return 'Underweight';
      case 1:
        return 'Healthy';
      case 2:
        return 'Overweight';
      default:
        return 'Obese';
    }
  }
  switch (tier) {
    case 0:
      return '偏瘦';
    case 1:
      return '正常';
    case 2:
      return '超重';
    default:
      return '偏高';
  }
}

AnnualReportStats computeAnnualReportStats({
  required BodyData data,
  int? year,
  required bool english,
  DateTime? now,
  bool includeYoY = true,
}) {
  final viewData = data.forLanguage(english: english);
  final anchor = dayOf(now ?? DateTime.now());
  final DateTime windowStart;
  final DateTime windowEnd;
  if (year != null) {
    windowStart = DateTime(year, 1, 1);
    final yearEnd = DateTime(year, 12, 31);
    windowEnd = yearEnd.isAfter(anchor) ? anchor : yearEnd;
  } else {
    windowEnd = anchor;
    windowStart = DateTime(anchor.year, anchor.month, anchor.day - 364);
  }

  final weightPoints = viewData.trend(0, windowStart, windowEnd);
  final fatPoints = viewData.trend(1, windowStart, windowEnd);
  final bmiPoints = viewData.trend(2, windowStart, windowEnd);

  final dailyRecords = viewData.daily(windowStart, windowEnd);
  final dayCounts = <DateTime, int>{};
  for (final r in viewData.allRecords) {
    final d = dayOf(r.time);
    if (!d.isBefore(windowStart) && !d.isAfter(windowEnd)) {
      dayCounts[d] = (dayCounts[d] ?? 0) + 1;
    }
  }
  for (final p in weightPoints) {
    final d = dayOf(p.time);
    dayCounts.putIfAbsent(d, () => 1);
  }
  for (final p in fatPoints) {
    final d = dayOf(p.time);
    dayCounts.putIfAbsent(d, () => 1);
  }

  final loggedDays = dayCounts.keys.toList()..sort();
  final totalLoggedDays = loggedDays.length;
  final firstRecordDate = loggedDays.isEmpty ? null : loggedDays.first;
  final lastRecordDate = loggedDays.isEmpty ? null : loggedDays.last;
  final spanDays =
      firstRecordDate != null && lastRecordDate != null
          ? lastRecordDate.difference(firstRecordDate).inDays + 1
          : 0;

  var longestStreak = 0;
  var currentStreak = 0;
  DateTime? prevDay;
  for (final d in loggedDays) {
    if (prevDay != null && d.difference(prevDay).inDays == 1) {
      currentStreak++;
    } else {
      currentStreak = 1;
    }
    if (currentStreak > longestStreak) longestStreak = currentStreak;
    prevDay = d;
  }

  // Monthly averages
  final monthGroups = <String, List<TrendEntry>>{};
  for (final p in weightPoints) {
    final k = '${p.time.year}-${p.time.month.toString().padLeft(2, '0')}';
    monthGroups.putIfAbsent(k, () => <TrendEntry>[]).add(p);
  }
  final monthKeys = monthGroups.keys.toList()..sort();
  final clippedMonthKeys =
      monthKeys.length > 12
          ? monthKeys.sublist(monthKeys.length - 12)
          : monthKeys;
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
  final monthlyBars = <PoiseBarDatum>[
    for (final k in clippedMonthKeys)
      () {
        final entries = monthGroups[k]!;
        final m = entries.first.time.month;
        final avg =
            entries.map((e) => e.value).reduce((a, b) => a + b) /
            entries.length;
        return PoiseBarDatum(
          shortLabel: english ? enMonths[(m - 1).clamp(0, 11)] : '$m月',
          fullLabel: k,
          value: avg,
          count: entries.length,
        );
      }(),
  ];

  // Best month (largest drop across months or inside a month, else most logged days)
  String? bestMonthLabel;
  String? bestMonthSummary;
  if (monthKeys.length >= 2) {
    String? bestKey;
    double? bestDrop;
    for (var i = 0; i < monthKeys.length; i++) {
      final k = monthKeys[i];
      final entries = monthGroups[k]!;
      final prevEnd =
          i > 0 ? monthGroups[monthKeys[i - 1]]!.last.value : entries.first.value;
      final drop = entries.last.value - prevEnd;
      if (bestDrop == null || drop < bestDrop) {
        bestDrop = drop;
        bestKey = k;
      }
    }
    if (bestKey != null && bestDrop != null && bestDrop < -0.1) {
      final m = int.parse(bestKey.split('-')[1]);
      bestMonthLabel = english ? enMonths[(m - 1).clamp(0, 11)] : '$m 月';
      bestMonthSummary = '${bestDrop.toStringAsFixed(1)} ${viewData.unit}';
    }
  }
  if (bestMonthLabel == null && monthKeys.isNotEmpty) {
    var topKey = monthKeys.first;
    for (final k in monthKeys) {
      if (monthGroups[k]!.length > monthGroups[topKey]!.length) {
        topKey = k;
      }
    }
    final m = int.parse(topKey.split('-')[1]);
    bestMonthLabel = english ? enMonths[(m - 1).clamp(0, 11)] : '$m 月';
    bestMonthSummary =
        english
            ? '${monthGroups[topKey]!.length} logs'
            : '记录 ${monthGroups[topKey]!.length} 天';
  }

  // Favorite weigh-in time slot (from records with explicit time, ignoring dateOnly)
  final timed = [
    for (final r in dailyRecords)
      if (!r.dateOnly) r,
  ];
  String? favoriteSlotLabel;
  var favoriteSlotPercent = 0;
  var slotCounts = <int>[0, 0, 0, 0];
  String? earliestTimeLabel;
  if (timed.isNotEmpty) {
    // 0: Morning (5-10), 1: Midday (11-16), 2: Evening (17-21), 3: Late Night (22-4)
    var earliestMins = 24 * 60;
    for (final r in timed) {
      final h = r.time.hour;
      final mins = h * 60 + r.time.minute;
      if (mins < earliestMins) earliestMins = mins;
      if (h >= 5 && h <= 10) {
        slotCounts[0]++;
      } else if (h >= 11 && h <= 16) {
        slotCounts[1]++;
      } else if (h >= 17 && h <= 21) {
        slotCounts[2]++;
      } else {
        slotCounts[3]++;
      }
    }
    var topSlot = 0;
    for (var i = 1; i < 4; i++) {
      if (slotCounts[i] > slotCounts[topSlot]) topSlot = i;
    }
    favoriteSlotPercent = ((slotCounts[topSlot] / timed.length) * 100).round();
    favoriteSlotLabel =
        english
            ? ['Morning', 'Afternoon', 'Evening', 'Night'][topSlot]
            : ['清晨 05–10点', '午间 11–16点', '傍晚 17–21点', '深夜 22–04点'][topSlot];
    final eh = (earliestMins ~/ 60).toString().padLeft(2, '0');
    final em = (earliestMins % 60).toString().padLeft(2, '0');
    earliestTimeLabel = '$eh:$em';
  }

  final weightFirst = weightPoints.isEmpty ? null : weightPoints.first.value;
  final weightLatest = weightPoints.isEmpty ? null : weightPoints.last.value;
  final weightLowest =
      weightPoints.isEmpty
          ? null
          : weightPoints.map((e) => e.value).reduce(math.min);
  final weightDelta =
      weightPoints.length > 1 ? weightLatest! - weightFirst! : null;

  String? funEquivalence;
  if (weightDelta != null) {
    final lostKg = viewData.jin ? (-weightDelta / 2.0) : -weightDelta;
    if (lostKg >= 5.0) {
      final bags = (lostKg / 5.0).toStringAsFixed(1);
      funEquivalence =
          english
              ? 'About $bags 5kg rice bags lighter'
              : '约等于卸下 $bags 袋 10 斤大米';
    } else if (lostKg >= 1.0) {
      final bottles = (lostKg * 2).round();
      funEquivalence =
          english
              ? 'About $bottles 500ml water bottles lighter'
              : '约等于轻了 $bottles 瓶矿泉水';
    } else if (lostKg.abs() < 1.0 && spanDays >= 14) {
      funEquivalence =
          english
              ? 'Held a steady, balanced rhythm'
              : '长期维持了稳健的身体节律';
    }
  }

  final fatFirst = fatPoints.isEmpty ? null : fatPoints.first.value;
  final fatLatest = fatPoints.isEmpty ? null : fatPoints.last.value;
  final fatDelta = fatPoints.length > 1 ? fatLatest! - fatFirst! : null;

  final bmiStart = bmiPoints.isEmpty ? null : bmiPoints.first.value;
  final bmiLatest = bmiPoints.isEmpty ? null : bmiPoints.last.value;
  String? bmiStartStage;
  String? bmiLatestStage;
  var bmiStagesImproved = 0;
  if (bmiStart != null && bmiLatest != null) {
    final sTier = _bmiTierIndex(bmiStart);
    final eTier = _bmiTierIndex(bmiLatest);
    bmiStartStage = _bmiTierName(sTier, english: english);
    bmiLatestStage = _bmiTierName(eTier, english: english);
    if (eTier == 1 && sTier > 1) {
      bmiStagesImproved = sTier - eTier;
    } else if (sTier > eTier && eTier >= 1) {
      bmiStagesImproved = sTier - eTier;
    }
  }

  // Extract up to 3 rich body-composition highlights from imported extras.
  const priorityExtras = [
    '脂肪量',
    '肌肉率',
    '骨骼肌',
    '肌肉量',
    '内脏脂肪',
    '基础代谢',
    '水分率',
  ];
  final candidateKeys = <String>[
    for (final k in priorityExtras)
      if (viewData.extraMetricKeys.contains(k)) k,
    for (final k in viewData.extraMetricKeys)
      if (!priorityExtras.contains(k)) k,
  ];
  final extraHighlights = <ExtraMetricHighlight>[];
  for (final k in candidateKeys) {
    final series = viewData.extraTrend(k, windowStart, windowEnd);
    if (series.length < 2) continue;
    final first = series.first.value;
    final latest = series.last.value;
    extraHighlights.add(
      ExtraMetricHighlight(
        key: k,
        label: localizedMetricLabel(k, english: english),
        unit: localizedUnit(viewData.extraUnit(k), english: english),
        first: first,
        latest: latest,
        delta: latest - first,
      ),
    );
    if (extraHighlights.length >= 3) break;
  }

  // Persona & curated reflection
  final lostKg =
      weightDelta != null
          ? (viewData.jin ? -weightDelta / 2.0 : -weightDelta)
          : 0.0;
  String personaTitle;
  String personaBadge;
  String defaultReflection;
  if (lostKg >= 15.0) {
    personaTitle = english ? 'Milestone Transformer' : '长期主义破壁者';
    personaBadge = english ? 'EPIC SHIFT' : '年度重磅蜕变';
    defaultReflection =
        english
            ? 'Every morning step on the scale compounded into a remarkable transformation. Calm consistency beats short bursts every time.'
            : '每一次平静站上秤面，都在替你攒下惊人的复利；不急不躁的长期主义，最终兑现了最扎实的改变。';
  } else if (lostKg >= 4.0) {
    personaTitle = english ? 'Steady Sculptor' : '稳步重塑行者';
    personaBadge = english ? 'STEADY PROGRESS' : '稳态减脂派';
    defaultReflection =
        english
            ? 'You turned daily discipline into steady momentum without extreme swings. Keep trusting the long-term curve.'
            : '没有盲目冒进，你用清醒稳定的节奏把日常自律变成了看得到的身材变化。';
  } else if (longestStreak >= 21 || totalLoggedDays >= 60) {
    personaTitle = english ? 'Rhythm Keeper' : '自律节律守护者';
    personaBadge = english ? 'IRON HABIT' : '高黏性习惯';
    defaultReflection =
        english
            ? 'Keeping tabs on your body even on busy days is the hardest habit of all—and you made it second nature.'
            : '无论工作生活怎么忙碌，你始终记得回望自己的身体状态——这种觉察本身就是最好的掌控感。';
  } else {
    personaTitle = english ? 'Mindful Explorer' : '轻盈觉察起点';
    personaBadge = english ? 'FRESH START' : '新程启航';
    defaultReflection =
        english
            ? 'Every recorded point is an honest conversation with yourself. The best trend begins with showing up.'
            : '记录从不在于多少，而在于每一次愿意坦诚面对自己；好的变化，正在慢慢发生。';
  }

  AnnualYoYStats? yoy;
  if (includeYoY &&
      year != null &&
      data.allRecords.any((r) => r.time.year == year - 1) &&
      totalLoggedDays > 0) {
    final prev = computeAnnualReportStats(
      data: data,
      year: year - 1,
      english: english,
      now: now,
      includeYoY: false,
    );
    if (prev.totalLoggedDays > 0) {
      yoy = AnnualYoYStats(
        prevYear: year - 1,
        currYear: year,
        prevLoggedDays: prev.totalLoggedDays,
        currLoggedDays: totalLoggedDays,
        prevStreak: prev.longestStreak,
        currStreak: longestStreak,
        prevWeightDelta: prev.weightDelta,
        currWeightDelta: weightDelta,
        prevFatDelta: prev.fatDelta,
        currFatDelta: fatDelta,
      );
    }
  }

  return AnnualReportStats(
    year: year,
    windowStart: windowStart,
    windowEnd: windowEnd,
    firstRecordDate: firstRecordDate,
    lastRecordDate: lastRecordDate,
    weightPoints: weightPoints,
    fatPoints: fatPoints,
    bmiPoints: bmiPoints,
    monthlyBars: monthlyBars,
    totalLoggedDays: totalLoggedDays,
    spanDays: spanDays,
    longestStreak: longestStreak,
    recordedDayCounts: dayCounts,
    favoriteSlotLabel: favoriteSlotLabel,
    favoriteSlotPercent: favoriteSlotPercent,
    timeSlotCounts: List.unmodifiable(slotCounts),
    earliestTimeLabel: earliestTimeLabel,
    bestMonthLabel: bestMonthLabel,
    bestMonthSummary: bestMonthSummary,
    weightFirst: weightFirst,
    weightLatest: weightLatest,
    weightLowest: weightLowest,
    weightDelta: weightDelta,
    goalDisplay: viewData.displayWeight(viewData.goal),
    weightUnit: viewData.unit,
    funEquivalence: funEquivalence,
    fatFirst: fatFirst,
    fatLatest: fatLatest,
    fatDelta: fatDelta,
    bmiStart: bmiStart,
    bmiLatest: bmiLatest,
    bmiStartStage: bmiStartStage,
    bmiLatestStage: bmiLatestStage,
    bmiStagesImproved: bmiStagesImproved,
    extraHighlights: extraHighlights,
    yoy: yoy,
    personaTitle: personaTitle,
    personaBadge: personaBadge,
    defaultReflection: defaultReflection,
  );
}

class PoiseYearHeatmap extends StatelessWidget {
  final DateTime windowStart;
  final DateTime windowEnd;
  final Map<DateTime, int> dayCounts;
  final PoiseChartPalette palette;
  final bool english;

  const PoiseYearHeatmap({
    super.key,
    required this.windowStart,
    required this.windowEnd,
    required this.dayCounts,
    required this.palette,
    this.english = false,
  });

  @override
  Widget build(BuildContext context) {
    final fontFamily =
        DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';
    return LayoutBuilder(
      builder:
          (context, constraints) => CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: _PoiseYearHeatmapPainter(
              windowStart: windowStart,
              windowEnd: windowEnd,
              dayCounts: dayCounts,
              palette: palette,
              english: english,
              fontFamily: fontFamily,
            ),
          ),
    );
  }
}

class _PoiseYearHeatmapPainter extends CustomPainter {
  final DateTime windowStart;
  final DateTime windowEnd;
  final Map<DateTime, int> dayCounts;
  final PoiseChartPalette palette;
  final bool english;
  final String fontFamily;

  _PoiseYearHeatmapPainter({
    required this.windowStart,
    required this.windowEnd,
    required this.dayCounts,
    required this.palette,
    required this.english,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 40 || size.height <= 40) return;

    // Align grid start to Monday of windowStart's week, capped at 53 columns.
    final rawStart = dayOf(windowStart);
    final rawEnd = dayOf(windowEnd);
    final alignedStart = DateTime(
      rawStart.year,
      rawStart.month,
      rawStart.day - (rawStart.weekday - 1),
    );
    final totalDays = math.max(7, rawEnd.difference(alignedStart).inDays + 1);
    var weeks = (totalDays / 7).ceil().clamp(12, 53);
    final gridStart =
        totalDays > 53 * 7
            ? DateTime(
              rawEnd.year,
              rawEnd.month,
              rawEnd.day - (53 * 7 - (7 - rawEnd.weekday)) + 1,
            )
            : alignedStart;
    if (totalDays > 53 * 7) weeks = 53;

    const topLabelH = 14.0;
    const gap = 1.6;
    final cellByW = (size.width - gap * (weeks - 1)) / weeks;
    final cellByH = (size.height - topLabelH - gap * 6) / 7;
    final cell = math.min(cellByW, cellByH).clamp(2.5, 9.0);
    final gridW = weeks * cell + (weeks - 1) * gap;
    final offsetX = (size.width - gridW) / 2;

    final emptyColor =
        palette.dark
            ? Colors.white.withValues(alpha: .065)
            : const Color(0xFF147A70).withValues(alpha: .09);
    final midColor = palette.primary.withValues(alpha: palette.dark ? .55 : .58);
    final fullColor = palette.primary;

    final labelStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 8.5,
      color: palette.muted,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

    int? lastLabeledMonth;
    double lastLabelEndX = -999;

    for (var col = 0; col < weeks; col++) {
      final rawWeekAnchor = DateTime(
        gridStart.year,
        gridStart.month,
        gridStart.day + col * 7,
      );
      final weekAnchor =
          rawWeekAnchor.isBefore(rawStart) ? rawStart : rawWeekAnchor;
      if (col == 0 || weekAnchor.month != lastLabeledMonth) {
        final colX = offsetX + col * (cell + gap);
        if (colX - lastLabelEndX >= 22 && colX + 16 <= offsetX + gridW + 4) {
          final text = '${weekAnchor.month}${english ? '' : '月'}';
          final tp = TextPainter(
            text: TextSpan(
              text:
                  english
                      ? const [
                        'J',
                        'F',
                        'M',
                        'A',
                        'M',
                        'J',
                        'J',
                        'A',
                        'S',
                        'O',
                        'N',
                        'D',
                      ][(weekAnchor.month - 1).clamp(0, 11)]
                      : text,
              style: labelStyle,
            ),
            textDirection: ui.TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(colX, 0));
          lastLabelEndX = colX + tp.width;
          lastLabeledMonth = weekAnchor.month;
        }
      }

      for (var row = 0; row < 7; row++) {
        final day = DateTime(
          gridStart.year,
          gridStart.month,
          gridStart.day + col * 7 + row,
        );
        if (day.isBefore(rawStart) || day.isAfter(rawEnd)) continue;
        final count = dayCounts[day] ?? 0;
        final color =
            count == 0
                ? emptyColor
                : count == 1
                ? midColor
                : fullColor;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            offsetX + col * (cell + gap),
            topLabelH + row * (cell + gap),
            cell,
            cell,
          ),
          Radius.circular((cell * 0.28).clamp(1.0, 2.2)),
        );
        canvas.drawRRect(rect, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PoiseYearHeatmapPainter old) =>
      old.dayCounts != dayCounts ||
      old.windowStart != windowStart ||
      old.windowEnd != windowEnd ||
      old.palette.primary != palette.primary;
}

({double ratio, String caption, String? distanceNote}) _goalSummary(
  BuildContext context,
  AnnualReportStats stats,
) {
  if (stats.weightFirst != null &&
      stats.weightLatest != null &&
      (stats.weightFirst! - stats.goalDisplay).abs() >= 0.3 &&
      ((stats.weightFirst! - stats.goalDisplay) *
              (stats.weightFirst! - stats.weightLatest!)) >
          0) {
    final ratio = ((stats.weightFirst! - stats.weightLatest!) /
            (stats.weightFirst! - stats.goalDisplay))
        .clamp(0.0, 1.0);
    final diff = stats.weightLatest! - stats.goalDisplay;
    return (
      ratio: ratio,
      caption: tr(context, '目标达成'),
      distanceNote:
          diff.abs() < 0.05
              ? tr(context, '已达标')
              : '${tr(context, '距目标')} ${formatPoiseValue(diff.abs(), unit: stats.weightUnit)}',
    );
  }
  final denom = math.max(1, stats.spanDays);
  final latestDiff =
      stats.weightLatest == null
          ? null
          : stats.weightLatest! - stats.goalDisplay;
  return (
    ratio: (stats.totalLoggedDays / denom).clamp(0.0, 1.0),
    caption: tr(context, '打卡率'),
    distanceNote:
        latestDiff == null
            ? null
            : latestDiff.abs() < 0.05
            ? tr(context, '已达标')
            : '${tr(context, '距目标')} ${formatPoiseValue(latestDiff.abs(), unit: stats.weightUnit)}',
  );
}

Widget _editorialDividerWidget(
  PoiseChartPalette p,
  String num,
  String title,
  String kicker,
) => Row(
  children: [
    Text(
      num,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w900,
        color: p.primary,
        letterSpacing: .6,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      ),
    ),
    const SizedBox(width: 7),
    Expanded(
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(40.0, constraints.maxWidth - 24.0),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                  maxLines: 1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Container(height: .6, color: p.border)),
          ],
        ),
      ),
    ),
    const SizedBox(width: 8),
    Text(
      kicker,
      style: TextStyle(
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
        color: p.muted.withValues(alpha: .78),
        letterSpacing: 1.0,
      ),
    ),
  ],
);

Widget _posterBoxWidget(
  PoiseChartPalette p, {
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(12),
}) => Container(
  width: double.infinity,
  padding: padding,
  decoration: BoxDecoration(
    color: p.cardSurface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: p.border, width: .7),
  ),
  child: child,
);

Widget _heroStatStripWidget(
  BuildContext context,
  AnnualReportStats stats,
  PoiseChartPalette p, {
  bool hideAbsoluteWeight = false,
}) {
  final items = <(String, String)>[
    if (hideAbsoluteWeight)
      (
        tr(context, '全年变化'),
        stats.weightDelta != null
            ? formatPoiseDelta(stats.weightDelta!, unit: stats.weightUnit)
            : '—',
      )
    else
      (
        tr(context, '年度最低'),
        stats.weightLowest != null
            ? formatPoiseValue(stats.weightLowest!, unit: stats.weightUnit)
            : '—',
      ),
    (tr(context, '累计记录'), '${stats.totalLoggedDays} ${tr(context, '天')}'),
    (
      tr(context, '高光月份'),
      stats.bestMonthLabel != null
          ? '${stats.bestMonthLabel}${stats.bestMonthSummary != null ? ' (${stats.bestMonthSummary})' : ''}'
          : '—',
    ),
  ];
  return IntrinsicHeight(
    child: Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) Container(width: .6, color: p.border),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    items[i].$1,
                    style: TextStyle(fontSize: 9.5, color: p.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      items[i].$2,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

bool _isAbsoluteMassExtra(ExtraMetricHighlight ex) {
  final k = ex.key.toLowerCase();
  final l = ex.label.toLowerCase();
  return k.contains('脂肪量') ||
      k.contains('肌肉量') ||
      k.contains('骨量') ||
      k.contains('含水量') ||
      k.contains('去脂体重') ||
      k.contains('蛋白量') ||
      l.contains('fat mass') ||
      l.contains('muscle mass') ||
      l.contains('bone mass') ||
      l.contains('water mass') ||
      l.contains('lean') ||
      l.contains('protein mass');
}

List<TrendEntry> _relativeTrendPoints(List<TrendEntry> points) {
  if (points.isEmpty) return points;
  final base = points.first.value;
  return [
    for (final pt in points)
      TrendEntry(pt.time, pt.value - base, null),
  ];
}

// Original v0.9.20 cover layout restored; corner watermark renders inside DeckCard & LongPoster.

Widget _buildYoYComparisonBlock(
  BuildContext context,
  AnnualYoYStats yoy,
  PoiseChartPalette p,
) {
  Widget row({
    required String label,
    required String prevText,
    required String currText,
    required double prevRatio,
    required double currRatio,
    bool highlight = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.muted,
                ),
              ),
            ),
            Text(
              prevText,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.muted,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Icon(
                CupertinoIcons.arrow_right,
                size: 10,
                color: p.primary,
              ),
            ),
            Text(
              currText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: highlight ? p.primary : p.text,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '${yoy.prevYear}',
                style: TextStyle(
                  fontSize: 9,
                  color: p.muted,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  color: p.border.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: prevRatio.clamp(0.06, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.muted.withValues(alpha: .48),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '${yoy.currYear}',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: p.primary,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  color: p.border.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: currRatio.clamp(0.06, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [p.primary, p.secondary],
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  final maxDays = math.max(1, math.max(yoy.prevLoggedDays, yoy.currLoggedDays));
  final maxStreak = math.max(1, math.max(yoy.prevStreak, yoy.currStreak));
  final prevAbs = yoy.prevWeightDelta?.abs() ?? 0.0;
  final currAbs = yoy.currWeightDelta?.abs() ?? 0.0;
  final maxDelta = math.max(0.1, math.max(prevAbs, currAbs));

  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      row(
        label: tr(context, '累计记录'),
        prevText: '${yoy.prevLoggedDays} ${tr(context, '天')}',
        currText: '${yoy.currLoggedDays} ${tr(context, '天')}',
        prevRatio: yoy.prevLoggedDays / maxDays,
        currRatio: yoy.currLoggedDays / maxDays,
        highlight: yoy.currLoggedDays >= yoy.prevLoggedDays,
      ),
      row(
        label: tr(context, '最长连续'),
        prevText: '${yoy.prevStreak} ${tr(context, '天')}',
        currText: '${yoy.currStreak} ${tr(context, '天')}',
        prevRatio: yoy.prevStreak / maxStreak,
        currRatio: yoy.currStreak / maxStreak,
        highlight: yoy.currStreak >= yoy.prevStreak,
      ),
      if (yoy.prevWeightDelta != null || yoy.currWeightDelta != null)
        row(
          label: tr(context, '全年变化'),
          prevText:
              yoy.prevWeightDelta != null
                  ? formatPoiseDelta(yoy.prevWeightDelta!)
                  : '—',
          currText:
              yoy.currWeightDelta != null
                  ? formatPoiseDelta(yoy.currWeightDelta!)
                  : '—',
          prevRatio: prevAbs / maxDelta,
          currRatio: currAbs / maxDelta,
          highlight: true,
        ),
    ],
  );
}

List<_CompositionTrackData> _buildCompositionRows(
  BuildContext context,
  AnnualReportStats stats,
  _AnnualThemeVisuals v, {
  bool hideAbsoluteWeight = false,
}) {
  final p = v.base;
  final rows = <_CompositionTrackData>[];
  if (stats.fatLatest != null) {
    final deltaText =
        stats.fatDelta != null
            ? '${stats.fatDelta! > 0 ? '+' : ''}${stats.fatDelta!.toStringAsFixed(1)}%'
            : null;
    rows.add(
      _CompositionTrackData(
        label: tr(context, '体脂率'),
        latestText: '${stats.fatLatest!.toStringAsFixed(1)}%',
        badgeText: deltaText,
        firstText:
            stats.fatFirst != null
                ? '${stats.fatFirst!.toStringAsFixed(1)}%'
                : null,
        firstVal: stats.fatFirst,
        latestVal: stats.fatLatest!,
        accent: p.secondary,
      ),
    );
  }
  for (final ex in stats.extraHighlights) {
    if (hideAbsoluteWeight && _isAbsoluteMassExtra(ex)) continue;
    final unitLower = ex.unit.toLowerCase();
    final keyLower = ex.key.toLowerCase();
    final isIntegerMetric =
        unitLower == 'kcal' ||
        unitLower == '岁' ||
        unitLower == 'yrs' ||
        keyLower.contains('基础代谢') ||
        keyLower.contains('身体年龄') ||
        keyLower.contains('bmr') ||
        keyLower.contains('body age');
    String fmtNum(double val) =>
        isIntegerMetric ? val.round().toString() : val.toStringAsFixed(1);
    final sign = ex.delta > 0 ? '+' : '';
    final uSuffix = ex.unit.isEmpty ? '' : ' ${ex.unit}';
    rows.add(
      _CompositionTrackData(
        label: ex.label,
        latestText: '${fmtNum(ex.latest)}$uSuffix',
        badgeText: '$sign${fmtNum(ex.delta)}$uSuffix',
        firstText: fmtNum(ex.first),
        firstVal: ex.first,
        latestVal: ex.latest,
        accent:
            ex.delta >= 0 &&
                    (ex.key.contains('肌') ||
                        ex.key.contains('骨') ||
                        ex.key.toLowerCase().contains('muscle') ||
                        ex.key.toLowerCase().contains('bone'))
                ? p.primary
                : ex.delta < 0
                ? p.primary
                : v.auroraSecondary,
      ),
    );
  }
  return rows;
}

String? _bmiBadgeLabel(
  BuildContext context,
  AnnualReportStats stats,
  bool english,
) {
  if (stats.bmiStagesImproved > 0) {
    return english
        ? '-${stats.bmiStagesImproved} tiers · ${stats.bmiLatest! < 24.0 ? 'Healthy' : (stats.bmiLatestStage ?? '')}'
        : '跨越 ${stats.bmiStagesImproved} 级 · ${stats.bmiLatest! < 24.0 ? '回到正常区' : (stats.bmiLatestStage ?? '')}';
  }
  if (stats.bmiLatest != null &&
      stats.bmiLatest! >= 18.5 &&
      stats.bmiLatest! < 24.0) {
    return tr(context, '稳居正常区');
  }
  return stats.bmiLatestStage;
}

Widget _compositionTrackRowWidget(
  BuildContext context,
  PoiseChartPalette p,
  _CompositionTrackData item,
  bool english,
) {
  final maxV = math.max(
    1e-6,
    math.max(item.firstVal?.abs() ?? 0.0, item.latestVal.abs()),
  );
  final firstFrac =
      item.firstVal != null
          ? (item.firstVal!.abs() / maxV).clamp(0.10, 1.0)
          : 1.0;
  final latestFrac = (item.latestVal.abs() / maxV).clamp(0.10, 1.0);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              item.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.muted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (item.badgeText != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: item.accent.withValues(alpha: p.dark ? .16 : .11),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                item.badgeText!,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: item.accent,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
          Text(
            item.latestText,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: p.text,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      const SizedBox(height: 5),
      Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 11,
              child: LayoutBuilder(
                builder: (_, box) {
                  final w = box.maxWidth;
                  return Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        width: w,
                        height: 6,
                        decoration: BoxDecoration(
                          color:
                              p.dark
                                  ? Colors.white.withValues(alpha: .06)
                                  : p.border.withValues(alpha: .55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      if (item.firstVal != null)
                        Container(
                          width: w * firstFrac,
                          height: 3,
                          decoration: BoxDecoration(
                            color: p.muted.withValues(alpha: .35),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      Container(
                        width: w * latestFrac,
                        height: 6,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              item.accent.withValues(alpha: .72),
                              item.accent,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            item.firstText != null
                ? '${item.firstText} ${english ? 'to' : '至'} ${item.latestText}'
                : tr(context, '最新'),
            style: TextStyle(
              fontSize: 9.5,
              color: p.muted,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ],
  );
}

Widget _rhythmBarColumnWidget({
  required PoiseChartPalette p,
  required String label,
  required int pct,
  required bool active,
  required bool dimmed,
  double barWidth = 14,
  double trackHeight = 54,
  bool showTrack = false,
  String? sublabel,
}) {
  final minBar = trackHeight * 0.15;
  final maxSpan = trackHeight - minBar - 4;
  final barH = dimmed ? minBar + 8 : (minBar + (pct / 100.0) * maxSpan);
  final barWidget = Container(
    width: barWidth,
    height: barH,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(showTrack ? 7 : 5),
      gradient:
          active && !dimmed
              ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.primary, p.primary.withValues(alpha: .42)],
              )
              : null,
      color:
          active && !dimmed
              ? null
              : (p.dark
                  ? Colors.white.withValues(alpha: .10)
                  : p.primary.withValues(alpha: .14)),
    ),
  );
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          dimmed ? '—' : '$pct%',
          style: TextStyle(
            fontSize: 9,
            height: 1.15,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active && !dimmed ? p.primary : p.muted,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ),
      const SizedBox(height: 4),
      SizedBox(
        height: trackHeight,
        child:
            showTrack
                ? Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      width: barWidth,
                      height: trackHeight,
                      decoration: BoxDecoration(
                        color: p.border.withValues(alpha: p.dark ? .35 : .42),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    barWidget,
                  ],
                )
                : Align(alignment: Alignment.bottomCenter, child: barWidget),
      ),
      const SizedBox(height: 5),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            height: 1.15,
            fontWeight: active && !dimmed ? FontWeight.w700 : FontWeight.w500,
            color: active && !dimmed ? p.text : p.muted,
          ),
          maxLines: 1,
        ),
      ),
      if (sublabel != null) ...[
        const SizedBox(height: 1),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            sublabel,
            style: TextStyle(
              fontSize: 8.2,
              height: 1.15,
              color: p.muted.withValues(alpha: .78),
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
            maxLines: 1,
          ),
        ),
      ],
    ],
  );
}

Widget _deckMetricTrioBox(
  PoiseChartPalette p,
  List<({String label, String value, bool highlight})> items, {
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
}) => _posterBoxWidget(
  p,
  padding: padding,
  child: Row(
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) ...[
          Container(width: .6, height: 24, color: p.border),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: _habitMiniRowWidget(
            p,
            items[i].label,
            items[i].value,
            highlight: items[i].highlight,
          ),
        ),
      ],
    ],
  ),
);

Widget _habitMiniRowWidget(
  PoiseChartPalette p,
  String label,
  String value, {
  bool highlight = false,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [
    Text(
      label,
      style: TextStyle(fontSize: 9.5, color: p.muted),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    const SizedBox(height: 1.5),
    FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        value,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          color: highlight ? p.primary : p.text,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    ),
  ],
);

Widget _heatmapFooterLegend(BuildContext context, PoiseChartPalette p) => Row(
  mainAxisAlignment: MainAxisAlignment.end,
  children: [
    Text(tr(context, '少'), style: TextStyle(fontSize: 9, color: p.muted)),
    const SizedBox(width: 4),
    for (final alpha in const [0.08, 0.32, 0.58, 0.82, 1.0])
      Container(
        width: 7,
        height: 7,
        margin: const EdgeInsets.only(right: 2.5),
        decoration: BoxDecoration(
          color:
              alpha < 0.15
                  ? (p.dark
                      ? Colors.white.withValues(alpha: .08)
                      : const Color(0xFF147A70).withValues(alpha: .10))
                  : p.primary.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    const SizedBox(width: 2),
    Text(tr(context, '多'), style: TextStyle(fontSize: 9, color: p.muted)),
  ],
);

/// Standard 3:4 slide card for the Annual Body Review chaptered deck.
class PoiseAnnualDeckCard extends StatelessWidget {
  final AnnualReportStats stats;
  final AnnualPosterTheme theme;
  final AnnualDeckSlideKind slide;
  final int slideIndex;
  final int totalSlides;
  final String? customReflection;
  final bool includeQrKey;
  final bool hideAbsoluteWeight;

  const PoiseAnnualDeckCard({
    super.key,
    required this.stats,
    required this.theme,
    required this.slide,
    required this.slideIndex,
    required this.totalSlides,
    this.customReflection,
    this.includeQrKey = true,
    this.hideAbsoluteWeight = false,
  });

  @override
  Widget build(BuildContext context) {
    final english = isEnglish(context);
    final v = _AnnualThemeVisuals.of(theme);
    final p = v.base;
    final fontFamily =
        DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';

    return Container(
      width: 360,
      height: 480,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _AnnualAuroraBackdropPainter(visuals: v),
            ),
          ),
          if (slide == AnnualDeckSlideKind.cover)
            Positioned(
              top: 32,
              right: 12,
              child: IgnorePointer(
                child: Text(
                  stats.year?.toString() ?? '365',
                  style: TextStyle(
                    fontSize: 88,
                    height: 0.92,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -4,
                    color: p.primary.withValues(alpha: p.dark ? .085 : .065),
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: _buildSlideContent(context, v, english, fontFamily),
          ),
        ],
      ),
    );
  }

  Widget _buildSlideContent(
    BuildContext context,
    _AnnualThemeVisuals v,
    bool english,
    String fontFamily,
  ) {
    final p = v.base;
    switch (slide) {
      case AnnualDeckSlideKind.cover:
        return _buildCoverSlide(context, v, p);
      case AnnualDeckSlideKind.weightJourney:
        return _buildWeightJourneySlide(context, p, english);
      case AnnualDeckSlideKind.rhythmHeatmap:
        return _buildRhythmHeatmapSlide(context, p, english);
      case AnnualDeckSlideKind.bodyComposition:
        return _buildBodyCompositionSlide(context, v, p, english, fontFamily);
      case AnnualDeckSlideKind.weighInHabits:
        return _buildHabitsSlide(context, p);
      case AnnualDeckSlideKind.yoyComparison:
        return _buildYoYSlide(context, p);
      case AnnualDeckSlideKind.closingMedal:
        return _buildClosingMedalSlide(context, v, p, fontFamily);
    }
  }

  Widget _deckTopBar(BuildContext context, PoiseChartPalette p) => Row(
    children: [
      PoisePosterLogo(
        size: 22,
        borderColor: p.primary.withValues(alpha: .42),
        dark: p.dark,
      ),
      const SizedBox(width: 7),
      Expanded(
        child: Text(
          tr(context, 'Poise'),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: p.text.withValues(alpha: .9),
            letterSpacing: .2,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.primary.withValues(alpha: .28), width: .6),
        ),
        child: Text(
          stats.year != null ? '${stats.year} REVIEW' : 'ANNUAL REVIEW',
          style: TextStyle(
            fontSize: 8.8,
            fontWeight: FontWeight.w800,
            color: p.primary,
            letterSpacing: .8,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );

  Widget _deckBottomFooter(BuildContext context, PoiseChartPalette p) => Row(
    children: [
      Expanded(
        child: Text(
          tr(context, 'Poise · 记录每一次轻盈的变化'),
          style: TextStyle(
            fontSize: 9.2,
            color: p.muted.withValues(alpha: .78),
            letterSpacing: .2,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      Text(
        'poise.onepeak.cn',
        style: TextStyle(
          fontSize: 9.2,
          fontWeight: FontWeight.w700,
          color: p.primary.withValues(alpha: .88),
          letterSpacing: .2,
        ),
      ),
    ],
  );

  Widget _buildCoverSlide(
    BuildContext context,
    _AnnualThemeVisuals v,
    PoiseChartPalette p,
  ) {
    final spanText =
        stats.firstRecordDate != null && stats.lastRecordDate != null
            ? '${dateLabel(stats.firstRecordDate!).replaceAll('-', '.')} – ${dateLabel(stats.lastRecordDate!).replaceAll('-', '.')}'
            : '${dateLabel(stats.windowStart).replaceAll('-', '.')} – ${dateLabel(stats.windowEnd).replaceAll('-', '.')}';
    final hasDelta = stats.weightDelta != null && stats.weightDelta!.abs() >= 0.05;
    final heroValue =
        hasDelta
            ? '${stats.weightDelta! > 0 ? '+' : ''}${stats.weightDelta!.toStringAsFixed(1)}'
            : (!hideAbsoluteWeight && stats.weightLatest != null)
            ? stats.weightLatest!.toStringAsFixed(1)
            : '${stats.totalLoggedDays}';
    final heroUnit =
        (hasDelta || (!hideAbsoluteWeight && stats.weightLatest != null))
            ? stats.weightUnit
            : tr(context, '天');
    final heroCaption =
        hasDelta
            ? tr(context, '全年体重变化')
            : (!hideAbsoluteWeight && stats.weightLatest != null)
            ? tr(context, '年度最新体重')
            : tr(context, '全年记录天数');
    final goalInfo = _goalSummary(context, stats);

    return Column(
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
                    size: 28,
                    borderColor: p.primary.withValues(alpha: .42),
                    dark: p.dark,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      tr(context, 'Poise'),
                      style: TextStyle(
                        fontSize: 12.5,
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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: p.primary.withValues(alpha: .30),
                  width: .7,
                ),
              ),
              child: Text(
                stats.year != null
                    ? '${stats.year} ANNUAL REVIEW'
                    : 'YEAR IN REVIEW',
                style: TextStyle(
                  fontSize: 9.2,
                  fontWeight: FontWeight.w800,
                  color: p.primary,
                  letterSpacing: .9,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          heroCaption,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback:
                      (bounds) => LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: v.heroGradient,
                      ).createShader(bounds),
                  child: Text(
                    heroValue,
                    style: const TextStyle(
                      fontSize: 62,
                      height: 0.96,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.8,
                      color: Colors.white,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            if (heroUnit.isNotEmpty) ...[
              const SizedBox(width: 7),
              Text(
                heroUnit,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: p.primary,
                ),
              ),
            ],
          ],
        ),
        if (stats.funEquivalence != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  p.primary.withValues(alpha: p.dark ? .18 : .13),
                  v.auroraSecondary.withValues(alpha: p.dark ? .12 : .07),
                ],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: p.primary.withValues(alpha: .36),
                width: .7,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.rosette, size: 13.5, color: p.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    stats.funEquivalence!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const Spacer(),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: p.cardSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border, width: .7),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hideAbsoluteWeight)
                      Text(
                        tr(context, '已隐藏真实体重'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.text.withValues(alpha: .88),
                        ),
                      )
                    else if (stats.weightFirst != null &&
                        stats.weightLatest != null &&
                        stats.weightPoints.length >= 2)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              stats.weightFirst!.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: p.muted,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Icon(
                                CupertinoIcons.arrow_right,
                                size: 13,
                                color: p.primary,
                              ),
                            ),
                            Text(
                              formatPoiseValue(
                                stats.weightLatest!,
                                unit: stats.weightUnit,
                              ),
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: p.text,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        '${stats.totalLoggedDays} ${tr(context, '天')}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    const SizedBox(height: 5),
                    Text(
                      spanText,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: p.muted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    if (goalInfo.distanceNote != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        goalInfo.distanceNote!,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: p.primary,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 66,
                height: 66,
                child: CustomPaint(
                  painter: _GoalProgressRingPainter(
                    ratio: goalInfo.ratio,
                    caption: goalInfo.caption,
                    visuals: v,
                    fontFamily:
                        DefaultTextStyle.of(context).style.fontFamily ??
                        'NotoSansSC',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        _deckMetricTrioBox(p, [
          (
            label: tr(context, '累计记录'),
            value: '${stats.totalLoggedDays} ${tr(context, '天')}',
            highlight: false,
          ),
          if (stats.fatDelta != null)
            (
              label: tr(context, '体脂变化'),
              value: formatPoiseDelta(stats.fatDelta!, unit: '%'),
              highlight: true,
            )
          else if (!hideAbsoluteWeight)
            (
              label: tr(context, '年度最低'),
              value:
                  stats.weightLowest != null
                      ? formatPoiseValue(
                        stats.weightLowest!,
                        unit: stats.weightUnit,
                      )
                      : '—',
              highlight: false,
            )
          else
            (
              label: tr(context, '全年变化'),
              value:
                  stats.weightDelta != null
                      ? formatPoiseDelta(
                        stats.weightDelta!,
                        unit: stats.weightUnit,
                      )
                      : '—',
              highlight: true,
            ),
          (
            label: tr(context, '最长连续'),
            value: '${stats.longestStreak} ${tr(context, '天')}',
            highlight: stats.fatDelta == null && !hideAbsoluteWeight,
          ),
        ]),
        const SizedBox(height: 9),
        _posterBoxWidget(
          p,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(CupertinoIcons.rosette, size: 13, color: p.primary),
              const SizedBox(width: 6),
              Text(
                tr(context, '年度荣誉'),
                style: TextStyle(fontSize: 10, color: p.muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  stats.personaTitle,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: p.dark ? .18 : .12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  stats.personaBadge,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: p.primary,
                    letterSpacing: .4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _deckBottomFooter(context, p),
      ],
    );
  }

  Widget _buildWeightJourneySlide(
    BuildContext context,
    PoiseChartPalette p,
    bool english,
  ) {
    final pts =
        hideAbsoluteWeight
            ? _relativeTrendPoints(stats.weightPoints)
            : stats.weightPoints;
    final goalVal =
        hideAbsoluteWeight && stats.weightPoints.isNotEmpty
            ? stats.goalDisplay - stats.weightPoints.first.value
            : stats.goalDisplay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _deckTopBar(context, p),
        const SizedBox(height: 12),
        _editorialDividerWidget(p, '01', tr(context, '体重蜕变曲线'), 'JOURNEY'),
        if (hideAbsoluteWeight) ...[
          const SizedBox(height: 4),
          Text(
            tr(context, '已隐藏绝对体重，仅保留趋势与变化'),
            style: TextStyle(fontSize: 10, color: p.primary.withValues(alpha: .88)),
          ),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: _posterBoxWidget(
            p,
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
            child: PoiseTrendCanvas(
              points: pts,
              unit: stats.weightUnit,
              goalValue: hideAbsoluteWeight ? null : goalVal,
              english: english,
              palette: p,
              interactive: false,
              showCallouts: !hideAbsoluteWeight,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _posterBoxWidget(
          p,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: _heroStatStripWidget(
            context,
            stats,
            p,
            hideAbsoluteWeight: hideAbsoluteWeight,
          ),
        ),
        const SizedBox(height: 10),
        _deckBottomFooter(context, p),
      ],
    );
  }

  Widget _buildRhythmHeatmapSlide(
    BuildContext context,
    PoiseChartPalette p,
    bool english,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _deckTopBar(context, p),
      const SizedBox(height: 12),
      _editorialDividerWidget(p, '02', tr(context, '月度节奏与称重足迹'), 'RHYTHM'),
      const SizedBox(height: 12),
      if (stats.monthlyBars.length >= 2 && !hideAbsoluteWeight) ...[
        Expanded(
          child: _posterBoxWidget(
            p,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
            child: PoiseMonthlyBarCanvas(
              bars: stats.monthlyBars,
              unit: stats.weightUnit,
              english: english,
              palette: p,
              interactive: false,
            ),
          ),
        ),
        const SizedBox(height: 10),
      ] else
        const Spacer(),
      _posterBoxWidget(
        p,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, '年度称重热力图'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (stats.longestStreak > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: p.dark ? .15 : .10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${tr(context, '最长连续')} ${stats.longestStreak} ${tr(context, '天')}',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  )
                else
                  Text(
                    '${stats.totalLoggedDays} ${tr(context, '天')}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height:
                  stats.monthlyBars.length >= 2 && !hideAbsoluteWeight
                      ? 74
                      : 108,
              child: PoiseYearHeatmap(
                windowStart: stats.windowStart,
                windowEnd: stats.windowEnd,
                dayCounts: stats.recordedDayCounts,
                palette: p,
                english: english,
              ),
            ),
            const SizedBox(height: 6),
            _heatmapFooterLegend(context, p),
          ],
        ),
      ),
      if (stats.monthlyBars.length < 2) const Spacer(),
      const SizedBox(height: 10),
      _deckBottomFooter(context, p),
    ],
  );

  Widget _buildBodyCompositionSlide(
    BuildContext context,
    _AnnualThemeVisuals v,
    PoiseChartPalette p,
    bool english,
    String fontFamily,
  ) {
    final rows = _buildCompositionRows(
      context,
      stats,
      v,
      hideAbsoluteWeight: hideAbsoluteWeight,
    );
    final showBmi =
        !hideAbsoluteWeight &&
        stats.bmiStart != null &&
        stats.bmiLatest != null;
    final bmiBadge = _bmiBadgeLabel(context, stats, english);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _deckTopBar(context, p),
        const SizedBox(height: 12),
        _editorialDividerWidget(p, '03', tr(context, '体成分跃迁'), 'BODY SHIFT'),
        const SizedBox(height: 10),
        Expanded(
          child: _posterBoxWidget(
            p,
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
            child: LayoutBuilder(
              builder: (_, box) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: box.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showBmi) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(context, 'BMI 健康区间跃迁'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.text,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (bmiBadge != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: p.primary.withValues(
                                    alpha: p.dark ? .16 : .11,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  bmiBadge,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.primary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 64,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _BmiLeapScalePainter(
                              bmiStart: stats.bmiStart!,
                              bmiLatest: stats.bmiLatest!,
                              palette: p,
                              english: english,
                              fontFamily: fontFamily,
                            ),
                          ),
                        ),
                        if (rows.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Container(height: .6, color: p.border),
                          ),
                      ],
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Container(
                              height: .5,
                              color: p.border.withValues(alpha: .6),
                            ),
                          ),
                        _compositionTrackRowWidget(context, p, rows[i], english),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _deckBottomFooter(context, p),
      ],
    );
  }

  Widget _buildHabitsSlide(BuildContext context, PoiseChartPalette p) {
    final counts =
        stats.timeSlotCounts.length == 4
            ? stats.timeSlotCounts
            : const [0, 0, 0, 0];
    final totalTimed = counts.fold<int>(0, (a, b) => a + b);
    var maxSlotIdx = 0;
    for (var i = 1; i < 4; i++) {
      if (counts[i] > counts[maxSlotIdx]) maxSlotIdx = i;
    }
    final slotNames = [
      tr(context, '清晨'),
      tr(context, '午间'),
      tr(context, '傍晚'),
      tr(context, '深夜'),
    ];

    final slotSublabels = const ['05–10', '11–16', '17–21', '22–04'];
    final denom =
        stats.spanDays > 0
            ? stats.spanDays
            : (stats.totalLoggedDays > 0 ? stats.totalLoggedDays : 1);
    final activeRatio = (stats.totalLoggedDays / denom).clamp(0.0, 1.0);
    final activePct = (activeRatio * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _deckTopBar(context, p),
        const SizedBox(height: 10),
        _editorialDividerWidget(p, '04', tr(context, '你的称重节律'), 'HABITS'),
        const SizedBox(height: 10),
        _posterBoxWidget(
          p,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr(context, '最常称重时段'),
                      style: TextStyle(fontSize: 10, color: p.muted),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        stats.favoriteSlotLabel ?? tr(context, '日常记录'),
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          color: p.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      tr(context, '记录最集中的黄金时间段'),
                      style: TextStyle(fontSize: 9.2, color: p.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (stats.favoriteSlotLabel != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: p.dark ? .16 : .11),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${stats.favoriteSlotPercent}%',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: p.primary,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        Expanded(
          child: _posterBoxWidget(
            p,
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '24 小时称重分布'),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      totalTimed > 0
                          ? tr(context, '共 $totalTimed 次有时刻记录')
                          : tr(context, '日常记录'),
                      style: TextStyle(
                        fontSize: 9.2,
                        color: p.muted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Center(
                    child: LayoutBuilder(
                      builder: (_, box) {
                        final trackH = math.max(
                          18.0,
                          math.min(112.0, box.maxHeight - 52.0),
                        );
                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: box.maxWidth,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (var i = 0; i < 4; i++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      child: _rhythmBarColumnWidget(
                                        p: p,
                                        label: slotNames[i],
                                        pct:
                                            totalTimed > 0
                                                ? ((counts[i] / totalTimed) *
                                                        100)
                                                    .round()
                                                : (i == 0 ? 100 : 0),
                                        active:
                                            totalTimed > 0
                                                ? i == maxSlotIdx
                                                : i == 0,
                                        dimmed: totalTimed == 0,
                                        barWidth: 24,
                                        trackHeight: trackH,
                                        showTrack: true,
                                        sublabel: slotSublabels[i],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        _posterBoxWidget(
          p,
          padding: const EdgeInsets.fromLTRB(13, 9, 13, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, '年度出勤率'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                  ),
                  Text(
                    '$activePct%',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: p.primary,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '· ${tr(context, '累计 ${stats.totalLoggedDays} / $denom 天')}',
                    style: TextStyle(
                      fontSize: 9.2,
                      color: p.muted,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                height: 6,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: p.border.withValues(alpha: .42),
                  borderRadius: BorderRadius.circular(999),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: activeRatio.clamp(0.04, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(
                        colors: [p.primary, p.secondary],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        _deckMetricTrioBox(p, [
          (
            label: tr(context, '最早打卡'),
            value: stats.earliestTimeLabel ?? '—',
            highlight: false,
          ),
          (
            label: tr(context, '最长连续打卡'),
            value: '${stats.longestStreak} ${tr(context, '天')}',
            highlight: true,
          ),
          (
            label: tr(context, '记录跨度'),
            value:
                stats.spanDays > 0
                    ? '${stats.spanDays} ${tr(context, '天')}'
                    : '${stats.totalLoggedDays} ${tr(context, '天')}',
            highlight: false,
          ),
        ]),
        const SizedBox(height: 9),
        _deckBottomFooter(context, p),
      ],
    );
  }

  Widget _buildYoYSlide(BuildContext context, PoiseChartPalette p) {
    final yoy = stats.yoy!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _deckTopBar(context, p),
        const SizedBox(height: 12),
        _editorialDividerWidget(p, '05', tr(context, '年度跨年对比'), 'YoY'),
        const SizedBox(height: 14),
        Expanded(
          child: _posterBoxWidget(
            p,
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${yoy.prevYear} vs ${yoy.currYear}',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: p.text,
                    letterSpacing: -0.6,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 18),
                _buildYoYComparisonBlock(context, yoy, p),
                const Spacer(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        _deckBottomFooter(context, p),
      ],
    );
  }

  Widget _buildClosingMedalSlide(
    BuildContext context,
    _AnnualThemeVisuals v,
    PoiseChartPalette p,
    String fontFamily,
  ) {
    final reflectionText =
        customReflection != null && customReflection!.trim().isNotEmpty
            ? customReflection!.trim()
            : stats.defaultReflection;
    final goalInfo = _goalSummary(context, stats);
    return Column(
      children: [
        Text(
          'POISE ${stats.year ?? 365} · ${stats.totalLoggedDays} DAYS',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: p.primary.withValues(alpha: .88),
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 96,
          height: 96,
          child: CustomPaint(
            painter: _AnnualHonorMedalPainter(
              yearText: stats.year?.toString() ?? '365',
              visuals: v,
              fontFamily: fontFamily,
            ),
          ),
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: p.primary.withValues(alpha: p.dark ? .18 : .12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: p.primary.withValues(alpha: .36),
              width: .7,
            ),
          ),
          child: Text(
            stats.personaBadge,
            style: TextStyle(
              fontSize: 9.2,
              fontWeight: FontWeight.w800,
              color: p.primary,
              letterSpacing: .8,
            ),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback:
                (bounds) =>
                    LinearGradient(colors: v.heroGradient).createShader(bounds),
            child: Text(
              stats.personaTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: .2,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _deckMetricTrioBox(p, [
          (
            label: tr(context, '全年变化'),
            value:
                stats.weightDelta != null
                    ? formatPoiseDelta(
                      stats.weightDelta!,
                      unit: stats.weightUnit,
                    )
                    : '${stats.totalLoggedDays} ${tr(context, '天')}',
            highlight: true,
          ),
          if (goalInfo.caption == tr(context, '目标达成'))
            (
              label: goalInfo.caption,
              value: '${(goalInfo.ratio * 100).round()}%',
              highlight: false,
            )
          else if (stats.fatDelta != null)
            (
              label: tr(context, '体脂变化'),
              value: formatPoiseDelta(stats.fatDelta!, unit: '%'),
              highlight: false,
            )
          else
            (
              label: tr(context, '累计记录'),
              value: '${stats.totalLoggedDays} ${tr(context, '天')}',
              highlight: false,
            ),
          (
            label: tr(context, '最长连续'),
            value: '${stats.longestStreak} ${tr(context, '天')}',
            highlight: false,
          ),
        ]),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                p.primary.withValues(alpha: p.dark ? .11 : .08),
                p.cardSurface,
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: p.primary.withValues(alpha: .28),
              width: .8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    '“',
                    style: TextStyle(
                      fontSize: 18,
                      height: 0.85,
                      fontWeight: FontWeight.w900,
                      color: p.primary.withValues(alpha: .46),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr(context, '年度寄语'),
                    style: TextStyle(
                      fontSize: 8.8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .8,
                      color: p.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                reflectionText,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.48,
                  color: p.text.withValues(alpha: .92),
                ),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const Spacer(),
        SizedBox(
          height: 16,
          width: double.infinity,
          child: CustomPaint(
            painter: _TicketStubDividerPainter(
              lineColor: p.border,
              notchColor: p.bgBottom,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PoisePosterLogo(
              size: 30,
              borderColor: p.primary.withValues(alpha: .38),
              dark: p.dark,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'poise.onepeak.cn',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.text.withValues(alpha: .94),
                      letterSpacing: .3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    tr(context, 'Poise · 记录每一次轻盈的变化'),
                    style: TextStyle(
                      fontSize: 9.2,
                      color: p.muted.withValues(alpha: .85),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            PoiseWebsiteQrBadge(
              key:
                  includeQrKey
                      ? const ValueKey('annual-poster-website-qr')
                      : null,
              size: 56,
              quietZone: 5,
              dark: p.dark,
              borderColor:
                  p.dark ? Colors.white.withValues(alpha: .16) : p.border,
            ),
          ],
        ),
      ],
    );
  }
}

class PoiseAnnualLongPoster extends StatelessWidget {
  final AnnualReportStats stats;
  final AnnualPosterTheme theme;
  final String? customReflection;
  final bool hideAbsoluteWeight;

  const PoiseAnnualLongPoster({
    super.key,
    required this.stats,
    required this.theme,
    this.customReflection,
    this.hideAbsoluteWeight = false,
  });

  @override
  Widget build(BuildContext context) {
    final english = isEnglish(context);
    final v = _AnnualThemeVisuals.of(theme);
    final p = v.base;
    final fontFamily =
        DefaultTextStyle.of(context).style.fontFamily ?? 'NotoSansSC';

    final spanText =
        stats.firstRecordDate != null && stats.lastRecordDate != null
            ? '${dateLabel(stats.firstRecordDate!).replaceAll('-', '.')} – ${dateLabel(stats.lastRecordDate!).replaceAll('-', '.')}'
            : '${dateLabel(stats.windowStart).replaceAll('-', '.')} – ${dateLabel(stats.windowEnd).replaceAll('-', '.')}';

    final hasDelta = stats.weightDelta != null && stats.weightDelta!.abs() >= 0.05;
    final heroValue =
        hasDelta
            ? '${stats.weightDelta! > 0 ? '+' : ''}${stats.weightDelta!.toStringAsFixed(1)}'
            : (!hideAbsoluteWeight && stats.weightLatest != null)
            ? stats.weightLatest!.toStringAsFixed(1)
            : '${stats.totalLoggedDays}';
    final heroUnit =
        (hasDelta || (!hideAbsoluteWeight && stats.weightLatest != null))
            ? stats.weightUnit
            : tr(context, '天');
    final heroCaption =
        hasDelta
            ? tr(context, '全年体重变化')
            : (!hideAbsoluteWeight && stats.weightLatest != null)
            ? tr(context, '年度最新体重')
            : tr(context, '全年记录天数');

    final reflectionText =
        customReflection != null && customReflection!.trim().isNotEmpty
            ? customReflection!.trim()
            : stats.defaultReflection;

    final goalInfo = _goalSummary(context, stats);
    final ringRatio = goalInfo.ratio;
    final ringCaption = goalInfo.caption;
    final goalDistanceNote = goalInfo.distanceNote;

    return Container(
      width: 360,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: p.border, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _AnnualAuroraBackdropPainter(visuals: v),
            ),
          ),
          Positioned(
            top: 34,
            right: 12,
            child: IgnorePointer(
              child: Text(
                stats.year?.toString() ?? '365',
                style: TextStyle(
                  fontSize: 90,
                  height: 0.92,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -4,
                  color: p.primary.withValues(alpha: p.dark ? .085 : .065),
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Act 1: Magazine Cover Hero Stage
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PoisePosterLogo(
                                size: 28,
                                borderColor: p.primary.withValues(alpha: .45),
                                dark: p.dark,
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  tr(context, 'Poise'),
                                  style: TextStyle(
                                    fontSize: 12.5,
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
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: p.cardSurface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: p.primary.withValues(alpha: .30),
                                width: .7,
                              ),
                            ),
                            child: Text(
                              stats.year != null
                                  ? '${stats.year} ANNUAL REVIEW'
                                  : 'YEAR IN REVIEW',
                              style: TextStyle(
                                fontSize: 9.2,
                                fontWeight: FontWeight.w800,
                                color: p.primary,
                                letterSpacing: .9,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      heroCaption,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.muted,
                        letterSpacing: .4,
                      ),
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
                            child: ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback:
                                  (bounds) => LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: v.heroGradient,
                                  ).createShader(bounds),
                              child: Text(
                                heroValue,
                                style: const TextStyle(
                                  fontSize: 54,
                                  height: 0.98,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1.8,
                                  color: Colors.white,
                                  fontFeatures: [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (heroUnit.isNotEmpty) ...[
                          const SizedBox(width: 7),
                          Text(
                            heroUnit,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: p.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (stats.funEquivalence != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5.5,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              p.primary.withValues(alpha: p.dark ? .18 : .13),
                              v.auroraSecondary.withValues(
                                alpha: p.dark ? .12 : .07,
                              ),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: p.primary.withValues(alpha: .36),
                            width: .7,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.rosette,
                              size: 13.5,
                              color: p.primary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                stats.funEquivalence!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    // Hero Contrast + Goal Progress Ring Glass Strip
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.border, width: .7),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (hideAbsoluteWeight)
                                  Text(
                                    tr(context, '已隐藏真实体重'),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: p.text.withValues(alpha: .86),
                                    ),
                                  )
                                else if (stats.weightFirst != null &&
                                    stats.weightLatest != null &&
                                    stats.weightPoints.length >= 2)
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          stats.weightFirst!.toStringAsFixed(1),
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: p.muted,
                                            fontFeatures: const [
                                              ui.FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          child: Icon(
                                            CupertinoIcons.arrow_right,
                                            size: 13,
                                            color: p.primary,
                                          ),
                                        ),
                                        Text(
                                          formatPoiseValue(
                                            stats.weightLatest!,
                                            unit: stats.weightUnit,
                                          ),
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                            color: p.text,
                                            fontFeatures: const [
                                              ui.FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  Text(
                                    '${stats.totalLoggedDays} ${tr(context, '天')}',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: p.text,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 5),
                                Text(
                                  spanText,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.muted,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (goalDistanceNote != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    goalDistanceNote,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.primary,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 68,
                            height: 68,
                            child: CustomPaint(
                              painter: _GoalProgressRingPainter(
                                ratio: ringRatio,
                                caption: ringCaption,
                                visuals: v,
                                fontFamily: fontFamily,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Act 2: Main Transformation Curve (Open Borderless Stage)
                    if (stats.weightPoints.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _editorialDividerWidget(
                        p,
                        '01',
                        tr(context, '体重蜕变曲线'),
                        'JOURNEY',
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              p.primary.withValues(alpha: p.dark ? .06 : .04),
                              Colors.transparent,
                            ],
                          ),
                          border: Border(
                            top: BorderSide(color: p.border, width: .7),
                            bottom: BorderSide(color: p.border, width: .7),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 198,
                              child: PoiseTrendCanvas(
                                points:
                                    hideAbsoluteWeight
                                        ? _relativeTrendPoints(
                                          stats.weightPoints,
                                        )
                                        : stats.weightPoints,
                                unit: stats.weightUnit,
                                goalValue:
                                    hideAbsoluteWeight
                                        ? null
                                        : stats.goalDisplay,
                                english: english,
                                palette: p,
                                interactive: false,
                                showCallouts: !hideAbsoluteWeight,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(height: .6, color: p.border),
                            const SizedBox(height: 10),
                            _heroStatStripWidget(
                              context,
                              stats,
                              p,
                              hideAbsoluteWeight: hideAbsoluteWeight,
                            ),
                            const SizedBox(height: 2),
                          ],
                        ),
                      ),
                    ],

                    // Act 3: Monthly Rhythm & 52-Week Heatmap
                    if (stats.monthlyBars.length >= 2 ||
                        stats.totalLoggedDays > 0) ...[
                      const SizedBox(height: 22),
                      _editorialDividerWidget(
                        p,
                        '02',
                        tr(context, '月度节奏与称重足迹'),
                        'RHYTHM',
                      ),
                      const SizedBox(height: 10),
                      _posterBoxWidget(
                        p,
                        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (stats.monthlyBars.length >= 2 &&
                                !hideAbsoluteWeight) ...[
                              SizedBox(
                                height: 148,
                                child: PoiseMonthlyBarCanvas(
                                  bars: stats.monthlyBars,
                                  unit: stats.weightUnit,
                                  english: english,
                                  palette: p,
                                  interactive: false,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Container(height: .6, color: p.border),
                              ),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tr(context, '年度称重热力图'),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.text,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (stats.longestStreak > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.primary.withValues(
                                        alpha: p.dark ? .15 : .10,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${tr(context, '最长连续')} ${stats.longestStreak} ${tr(context, '天')}',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.primary,
                                        fontFeatures: const [
                                          ui.FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    '${stats.totalLoggedDays} ${tr(context, '天')}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: p.text,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 76,
                              child: PoiseYearHeatmap(
                                windowStart: stats.windowStart,
                                windowEnd: stats.windowEnd,
                                dayCounts: stats.recordedDayCounts,
                                palette: p,
                                english: english,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _heatmapFooterLegend(context, p),
                          ],
                        ),
                      ),
                    ],

                    // Act 4: Body Composition Leap (Visual BMI Scale + Proportional Tracks)
                    if (stats.hasBodyComposition) ...[
                      const SizedBox(height: 22),
                      _editorialDividerWidget(
                        p,
                        '03',
                        tr(context, '体成分跃迁'),
                        'BODY SHIFT',
                      ),
                      const SizedBox(height: 10),
                      _buildCompositionShowcase(
                        context,
                        v,
                        english,
                        fontFamily,
                      ),
                    ],

                    // Act 5: Personal Weighing Rhythm
                    const SizedBox(height: 22),
                    _editorialDividerWidget(
                      p,
                      '04',
                      tr(context, '你的称重节律'),
                      'HABITS',
                    ),
                    const SizedBox(height: 10),
                    _buildHabitsShowcase(context, v, english),

                    if (stats.yoy != null) ...[
                      const SizedBox(height: 22),
                      _editorialDividerWidget(
                        p,
                        '05',
                        tr(context, '年度跨年对比'),
                        'YoY',
                      ),
                      const SizedBox(height: 10),
                      _posterBoxWidget(
                        p,
                        padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
                        child: _buildYoYComparisonBlock(context, stats.yoy!, p),
                      ),
                    ],

                    // Act 6: 3D Metallic Honor Medal & Persona Reflection
                    const SizedBox(height: 26),
                    Center(
                      child: SizedBox(
                        width: 96,
                        height: 96,
                        child: CustomPaint(
                          painter: _AnnualHonorMedalPainter(
                            yearText: stats.year?.toString() ?? '365',
                            visuals: v,
                            fontFamily: fontFamily,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: p.dark ? .18 : .12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: p.primary.withValues(alpha: .36),
                            width: .7,
                          ),
                        ),
                        child: Text(
                          stats.personaBadge,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: p.primary,
                            letterSpacing: .8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Center(
                      child: ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback:
                            (bounds) => LinearGradient(
                              colors: v.heroGradient,
                            ).createShader(bounds),
                        child: Text(
                          stats.personaTitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: .2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            p.primary.withValues(alpha: p.dark ? .11 : .08),
                            p.cardSurface,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: p.primary.withValues(alpha: .28),
                          width: .8,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '“',
                            style: TextStyle(
                              fontSize: 24,
                              height: 0.9,
                              fontWeight: FontWeight.w900,
                              color: p.primary.withValues(alpha: .42),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            reflectionText,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.6,
                              color: p.text.withValues(alpha: .92),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Collector's Ticket Stub Footer
              const SizedBox(height: 16),
              SizedBox(
                height: 22,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TicketStubDividerPainter(
                    lineColor: p.border,
                    notchColor: p.bgBottom,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    PoisePosterLogo(
                      size: 32,
                      borderColor: p.primary.withValues(alpha: .38),
                      dark: p.dark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'NO.${stats.year ?? 365} · ${stats.totalLoggedDays} DAYS',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              color: p.primary,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'poise.onepeak.cn',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: p.text.withValues(alpha: .92),
                              letterSpacing: .3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            tr(context, 'Poise · 记录每一次轻盈的变化'),
                            style: TextStyle(
                              fontSize: 9.5,
                              color: p.muted.withValues(alpha: .85),
                              letterSpacing: .3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    PoiseWebsiteQrBadge(
                      key: const ValueKey('annual-poster-website-qr'),
                      size: 62,
                      quietZone: 6,
                      dark: p.dark,
                      borderColor:
                          p.dark ? Colors.white.withValues(alpha: .16) : p.border,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompositionShowcase(
    BuildContext context,
    _AnnualThemeVisuals v,
    bool english,
    String fontFamily,
  ) {
    final p = v.base;
    final rows = _buildCompositionRows(
      context,
      stats,
      v,
      hideAbsoluteWeight: hideAbsoluteWeight,
    );
    final showBmi =
        !hideAbsoluteWeight &&
        stats.bmiStart != null &&
        stats.bmiLatest != null;
    final bmiBadge = _bmiBadgeLabel(context, stats, english);

    return _posterBoxWidget(
      p,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showBmi) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, 'BMI 健康区间跃迁'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (bmiBadge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: p.dark ? .16 : .11),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      bmiBadge,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 78,
              width: double.infinity,
              child: CustomPaint(
                painter: _BmiLeapScalePainter(
                  bmiStart: stats.bmiStart!,
                  bmiLatest: stats.bmiLatest!,
                  palette: p,
                  english: english,
                  fontFamily: fontFamily,
                ),
              ),
            ),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Container(height: .6, color: p.border),
              ),
          ],
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Container(
                  height: .5,
                  color: p.border.withValues(alpha: .6),
                ),
              ),
            _compositionTrackRowWidget(context, p, rows[i], english),
          ],
        ],
      ),
    );
  }

  Widget _buildHabitsShowcase(
    BuildContext context,
    _AnnualThemeVisuals v,
    bool english,
  ) {
    final p = v.base;
    final counts =
        stats.timeSlotCounts.length == 4
            ? stats.timeSlotCounts
            : const [0, 0, 0, 0];
    final totalTimed = counts.fold<int>(0, (a, b) => a + b);
    var maxSlotIdx = 0;
    for (var i = 1; i < 4; i++) {
      if (counts[i] > counts[maxSlotIdx]) maxSlotIdx = i;
    }
    final slotNames = [
      tr(context, '清晨'),
      tr(context, '午间'),
      tr(context, '傍晚'),
      tr(context, '深夜'),
    ];

    return _posterBoxWidget(
      p,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stats.favoriteSlotLabel != null
                        ? '${tr(context, '最爱时段')} · ${stats.favoriteSlotPercent}%'
                        : tr(context, '按天记录'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _rhythmBarColumnWidget(
                              p: p,
                              label: slotNames[i],
                              pct:
                                  totalTimed > 0
                                      ? ((counts[i] / totalTimed) * 100).round()
                                      : (i == 0 ? 100 : 0),
                              active:
                                  totalTimed > 0 ? i == maxSlotIdx : i == 0,
                              dimmed: totalTimed == 0,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              width: .6,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              color: p.border,
            ),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _habitMiniRowWidget(
                    p,
                    tr(context, '最爱时段'),
                    stats.favoriteSlotLabel ?? tr(context, '日常记录'),
                    highlight: true,
                  ),
                  const SizedBox(height: 8),
                  _habitMiniRowWidget(
                    p,
                    tr(context, '最早打卡'),
                    stats.earliestTimeLabel ?? '—',
                  ),
                  const SizedBox(height: 8),
                  _habitMiniRowWidget(
                    p,
                    tr(context, '记录跨度'),
                    stats.spanDays > 0
                        ? '${stats.spanDays} ${tr(context, '天')}'
                        : '${stats.totalLoggedDays} ${tr(context, '天')}',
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

class _CompositionTrackData {
  final String label;
  final String latestText;
  final String? badgeText;
  final String? firstText;
  final double? firstVal;
  final double latestVal;
  final Color accent;

  const _CompositionTrackData({
    required this.label,
    required this.latestText,
    this.badgeText,
    this.firstText,
    this.firstVal,
    required this.latestVal,
    required this.accent,
  });
}

class _AnnualAuroraBackdropPainter extends CustomPainter {
  final _AnnualThemeVisuals visuals;

  const _AnnualAuroraBackdropPainter({required this.visuals});

  @override
  void paint(Canvas canvas, Size size) {
    final p = visuals.base;
    final w = size.width;
    final h = size.height;

    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, h),
        [p.bgTop, visuals.bgMid, p.bgBottom],
        const [0.0, 0.48, 1.0],
      );
    canvas.drawRect(Offset.zero & size, bgPaint);

    void drawBloom(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [color.withValues(alpha: alpha), color.withValues(alpha: 0.0)],
        );
      canvas.drawCircle(center, radius, paint);
    }

    drawBloom(Offset(w * 0.90, 95), 240, p.primary, p.dark ? 0.22 : 0.14);
    drawBloom(
      Offset(w * 0.08, 175),
      210,
      visuals.auroraSecondary,
      p.dark ? 0.16 : 0.09,
    );
    drawBloom(
      Offset(w * 0.86, h * 0.50),
      195,
      visuals.auroraSecondary,
      p.dark ? 0.09 : 0.05,
    );
    drawBloom(
      Offset(w * 0.50, math.max(240.0, h - 220)),
      225,
      p.primary,
      p.dark ? 0.16 : 0.09,
    );

    // Subtle editorial dot matrix across the cover area
    const step = 18.0;
    final maxY = math.min(230.0, h);
    for (double y = 16; y < maxY; y += step) {
      final fade = (1.0 - y / 230.0).clamp(0.0, 1.0);
      final dotPaint = Paint()
        ..color = (p.dark ? Colors.white : p.primary).withValues(
          alpha: fade * (p.dark ? 0.085 : 0.065),
        );
      for (double x = 18; x < w - 14; x += step) {
        canvas.drawCircle(Offset(x, y), 0.8, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AnnualAuroraBackdropPainter old) =>
      old.visuals.base.bgTop != visuals.base.bgTop ||
      old.visuals.base.primary != visuals.base.primary;
}

class _GoalProgressRingPainter extends CustomPainter {
  final double ratio;
  final String caption;
  final _AnnualThemeVisuals visuals;
  final String fontFamily;

  const _GoalProgressRingPainter({
    required this.ratio,
    required this.caption,
    required this.visuals,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = visuals.base;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 6.0;
    if (radius <= 6) return;

    final trackPaint = Paint()
      ..color =
          p.dark
              ? Colors.white.withValues(alpha: .10)
              : p.primary.withValues(alpha: .13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (ratio.clamp(0.02, 1.0)) * 2 * math.pi;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + 2 * math.pi,
        colors: [p.primary, visuals.auroraSecondary, p.primary],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);

    final endAngle = -math.pi / 2 + sweep;
    final tip = Offset(
      center.dx + radius * math.cos(endAngle),
      center.dy + radius * math.sin(endAngle),
    );
    canvas.drawCircle(
      tip,
      4.2,
      Paint()..color = p.primary.withValues(alpha: .35),
    );
    canvas.drawCircle(tip, 2.5, Paint()..color = Colors.white);

    final pctText = '${(ratio * 100).round()}%';
    final pctPainter = TextPainter(
      text: TextSpan(
        text: pctText,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w900,
          color: p.text,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();

    final capPainter = TextPainter(
      text: TextSpan(
        text: caption,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 7.5,
          fontWeight: FontWeight.w600,
          color: p.muted,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: radius * 1.65);

    final totalH = pctPainter.height + capPainter.height - 1;
    final topY = center.dy - totalH / 2;
    pctPainter.paint(canvas, Offset(center.dx - pctPainter.width / 2, topY));
    capPainter.paint(
      canvas,
      Offset(center.dx - capPainter.width / 2, topY + pctPainter.height - 1),
    );
  }

  @override
  bool shouldRepaint(covariant _GoalProgressRingPainter old) =>
      old.ratio != ratio ||
      old.caption != caption ||
      old.visuals.base.primary != visuals.base.primary;
}

class _BmiLeapScalePainter extends CustomPainter {
  final double bmiStart;
  final double bmiLatest;
  final PoiseChartPalette palette;
  final bool english;
  final String fontFamily;

  const _BmiLeapScalePainter({
    required this.bmiStart,
    required this.bmiLatest,
    required this.palette,
    required this.english,
    required this.fontFamily,
  });

  double _normalizeBmi(double bmi) {
    final b = bmi.clamp(14.0, 42.0);
    if (b < 18.5) {
      return ((b - 14.0) / 4.5) * 0.25;
    } else if (b < 24.0) {
      return 0.25 + ((b - 18.5) / 5.5) * 0.25;
    } else if (b < 28.0) {
      return 0.50 + ((b - 24.0) / 4.0) * 0.25;
    } else {
      return 0.75 + ((b - 28.0) / 14.0) * 0.25;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 12.0;
    final trackW = size.width - padX * 2;
    if (trackW <= 40) return;

    const trackY = 48.0;
    const trackH = 8.0;
    const segGap = 3.0;
    final segW = (trackW - segGap * 3) / 4.0;

    final zones = <(Color, String)>[
      (const Color(0xFF60A5FA), english ? '<18.5' : '偏瘦'),
      (const Color(0xFF28C997), english ? 'Normal' : '正常'),
      (const Color(0xFFF3B354), english ? 'Over' : '超重'),
      (const Color(0xFFEA6B66), english ? 'High' : '偏高'),
    ];

    for (var i = 0; i < 4; i++) {
      final sx = padX + i * (segW + segGap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(sx, trackY - trackH / 2, segW, trackH),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = zones[i].$1.withValues(alpha: palette.dark ? .35 : .42),
      );

      final zPainter = TextPainter(
        text: TextSpan(
          text: zones[i].$2,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: 9,
            fontWeight: i == 1 ? FontWeight.w700 : FontWeight.w500,
            color: i == 1 ? palette.primary : palette.muted,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      zPainter.paint(
        canvas,
        Offset(sx + (segW - zPainter.width) / 2, trackY + 9),
      );
    }

    final startX = padX + _normalizeBmi(bmiStart) * trackW;
    final endX = padX + _normalizeBmi(bmiLatest) * trackW;

    if ((endX - startX).abs() > 10) {
      final arcPath = Path()
        ..moveTo(startX, trackY)
        ..quadraticBezierTo(
          (startX + endX) / 2,
          trackY - 28,
          endX,
          trackY,
        );
      final arcPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(startX, trackY),
          Offset(endX, trackY),
          [palette.muted.withValues(alpha: .45), palette.primary],
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(arcPath, arcPaint);
    }

    // Start hollow marker
    if ((endX - startX).abs() > 6) {
      canvas.drawCircle(
        Offset(startX, trackY),
        4.5,
        Paint()..color = palette.dark ? const Color(0xFF0A141A) : Colors.white,
      );
      canvas.drawCircle(
        Offset(startX, trackY),
        4.5,
        Paint()
          ..color = palette.muted
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    // End glowing beacon
    canvas.drawCircle(
      Offset(endX, trackY),
      9.0,
      Paint()..color = palette.primary.withValues(alpha: .28),
    );
    canvas.drawCircle(
      Offset(endX, trackY),
      5.0,
      Paint()..color = palette.primary,
    );
    canvas.drawCircle(
      Offset(endX, trackY),
      2.2,
      Paint()..color = Colors.white,
    );

    // Value labels above track (collision-free)
    final endTp = TextPainter(
      text: TextSpan(
        text: bmiLatest.toStringAsFixed(1),
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          color: palette.text,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final endLabelX = (endX - endTp.width / 2).clamp(
      0.0,
      size.width - endTp.width,
    );
    endTp.paint(canvas, Offset(endLabelX, 2));

    if ((endX - startX).abs() > 26) {
      final startTp = TextPainter(
        text: TextSpan(
          text: bmiStart.toStringAsFixed(1),
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: palette.muted,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      var startLabelX = (startX - startTp.width / 2).clamp(
        0.0,
        size.width - startTp.width,
      );
      if ((startLabelX - endLabelX).abs() < endTp.width + 6) {
        startLabelX =
            startX < endX
                ? math.max(0.0, endLabelX - startTp.width - 8)
                : math.min(size.width - startTp.width, endLabelX + endTp.width + 8);
      }
      startTp.paint(canvas, Offset(startLabelX, 4));
    }
  }

  @override
  bool shouldRepaint(covariant _BmiLeapScalePainter old) =>
      old.bmiStart != bmiStart ||
      old.bmiLatest != bmiLatest ||
      old.palette.primary != palette.primary;
}

class _AnnualHonorMedalPainter extends CustomPainter {
  final String yearText;
  final _AnnualThemeVisuals visuals;
  final String fontFamily;

  const _AnnualHonorMedalPainter({
    required this.yearText,
    required this.visuals,
    required this.fontFamily,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = visuals.base;
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = math.min(size.width, size.height) / 2 - 2;

    // Outer orbital ring
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..color = p.primary.withValues(alpha: .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Radial bezel ticks
    final tickPaint = Paint()
      ..color = p.primary.withValues(alpha: .42)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 24; i++) {
      final a = (i / 24.0) * 2 * math.pi;
      final r1 = outerR - 4.0;
      final r2 = outerR - (i % 6 == 0 ? 8.5 : 6.0);
      canvas.drawLine(
        Offset(center.dx + r1 * math.cos(a), center.dy + r1 * math.sin(a)),
        Offset(center.dx + r2 * math.cos(a), center.dy + r2 * math.sin(a)),
        tickPaint,
      );
    }

    // 16-point faceted metallic crest
    final crest = Path();
    final rHigh = outerR - 11.0;
    final rLow = outerR - 14.5;
    for (var i = 0; i < 16; i++) {
      final a = (i / 16.0) * 2 * math.pi - math.pi / 2;
      final r = i.isEven ? rHigh : rLow;
      final pt = Offset(center.dx + r * math.cos(a), center.dy + r * math.sin(a));
      if (i == 0) {
        crest.moveTo(pt.dx, pt.dy);
      } else {
        crest.lineTo(pt.dx, pt.dy);
      }
    }
    crest.close();

    final medalRect = Rect.fromCircle(center: center, radius: rHigh);
    final crestPaint = Paint()
      ..shader = ui.Gradient.linear(
        medalRect.topLeft,
        medalRect.bottomRight,
        [visuals.medalLight, visuals.medalMid, visuals.medalDark],
        const [0.0, 0.52, 1.0],
      );
    canvas.drawPath(crest, crestPaint);

    // Inner recessed core
    final innerR = rLow - 5.0;
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color =
            p.dark
                ? const Color(0xFF0A1216).withValues(alpha: .88)
                : Colors.white.withValues(alpha: .94),
    );
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = visuals.medalLight.withValues(alpha: .65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // 4-point star spark above the year
    final starCenter = Offset(center.dx, center.dy - 11);
    const sr = 4.2;
    final star = Path()
      ..moveTo(starCenter.dx, starCenter.dy - sr)
      ..lineTo(starCenter.dx + sr * 0.32, starCenter.dy - sr * 0.32)
      ..lineTo(starCenter.dx + sr, starCenter.dy)
      ..lineTo(starCenter.dx + sr * 0.32, starCenter.dy + sr * 0.32)
      ..lineTo(starCenter.dx, starCenter.dy + sr)
      ..lineTo(starCenter.dx - sr * 0.32, starCenter.dy + sr * 0.32)
      ..lineTo(starCenter.dx - sr, starCenter.dy)
      ..lineTo(starCenter.dx - sr * 0.32, starCenter.dy - sr * 0.32)
      ..close();
    canvas.drawPath(star, Paint()..color = p.primary);

    // Engraved year
    final yearTp = TextPainter(
      text: TextSpan(
        text: yearText,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w900,
          letterSpacing: .6,
          color: p.text,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    yearTp.paint(
      canvas,
      Offset(center.dx - yearTp.width / 2, center.dy - 1),
    );
  }

  @override
  bool shouldRepaint(covariant _AnnualHonorMedalPainter old) =>
      old.yearText != yearText ||
      old.visuals.base.primary != visuals.base.primary;
}

class _TicketStubDividerPainter extends CustomPainter {
  final Color lineColor;
  final Color notchColor;

  const _TicketStubDividerPainter({
    required this.lineColor,
    required this.notchColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const notchR = 8.0;

    final notchPaint = Paint()..color = notchColor;
    final notchRim = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawCircle(Offset(0, cy), notchR, notchPaint);
    canvas.drawCircle(Offset(0, cy), notchR, notchRim);
    canvas.drawCircle(Offset(size.width, cy), notchR, notchPaint);
    canvas.drawCircle(Offset(size.width, cy), notchR, notchRim);

    final dashPaint = Paint()
      ..color = lineColor.withValues(alpha: .85)
      ..strokeWidth = 1.0;
    const dashW = 4.0;
    const dashGap = 4.0;
    var x = notchR + 6;
    while (x < size.width - notchR - 6) {
      canvas.drawLine(
        Offset(x, cy),
        Offset(math.min(x + dashW, size.width - notchR - 6), cy),
        dashPaint,
      );
      x += dashW + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketStubDividerPainter old) =>
      old.lineColor != lineColor || old.notchColor != notchColor;
}

Future<void> showAnnualReportSheet({
  required BuildContext context,
  required BodyData data,
  int? initialYear,
  String? initialReflection,
  GeminiBodyService? aiService,
  AnnualPosterFormat initialFormat = AnnualPosterFormat.longPoster,
  required Future<void> Function(Uint8List pngBytes, String fileName) onSavePng,
  Future<void> Function(Uint8List pngBytes, String fileName)? onSharePng,
  Future<void> Function(List<({Uint8List bytes, String fileName})> images)?
  onSavePngBatch,
  Future<void> Function(List<({Uint8List bytes, String fileName})> images)?
  onSharePngBatch,
}) async {
  final years = availableAnnualYears(data);
  int? selectedYear =
      initialYear != null && years.contains(initialYear)
          ? initialYear
          : (years.isNotEmpty ? years.first : null);
  var selectedTheme =
      Theme.of(context).brightness == Brightness.dark
          ? AnnualPosterTheme.midnightTeal
          : AnnualPosterTheme.porcelainLight;
  var selectedFormat = initialFormat;
  var currentSlideIndex = 0;
  var hideAbsoluteWeight = false;
  var customReflection = initialReflection?.trim();
  var generatingReflection = false;
  String? activeAction;
  String? batchProgress;
  final repaintKey = GlobalKey();
  final deckCaptureKeys = <AnnualDeckSlideKind, GlobalKey>{
    for (final k in AnnualDeckSlideKind.values) k: GlobalKey(),
  };
  final pageController = PageController();

  try {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: tr(context, '年度身体总结'),
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder:
          (dialogCtx, _, __) => StatefulBuilder(
            builder: (c, setModalState) {
              final english = isEnglish(c);
              final exporting = activeAction != null;
              final stats = computeAnnualReportStats(
                data: data,
                year: selectedYear,
                english: english,
              );
              final slides = annualDeckSlides(stats);
              final safeSlideIndex =
                  currentSlideIndex.clamp(0, slides.length - 1);

              Future<void> generateAiReflection() async {
                if (aiService == null || generatingReflection) return;
                setModalState(() => generatingReflection = true);
                try {
                  final cfg = await aiService.loadConfig();
                  final key = await aiService.loadApiKey(
                    provider: cfg.provider,
                  );
                  if (key == null || key.trim().isEmpty) {
                    if (c.mounted) {
                      ScaffoldMessenger.maybeOf(c)
                        ?..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(tr(c, '请先在设置中配置 AI 模型与 API Key')),
                          ),
                        );
                    }
                    return;
                  }
                  final prompt =
                      english
                          ? 'Write a warm, concise 2-sentence annual reflection for my body log (${stats.totalLoggedDays} logged days, weight ${stats.weightFirst?.toStringAsFixed(1) ?? '-'} to ${stats.weightLatest?.toStringAsFixed(1) ?? '-'} ${stats.weightUnit}, longest streak ${stats.longestStreak} days). Output ONLY the 2 sentences, no markdown or code blocks.'
                          : '请结合我这一年（记录 ${stats.totalLoggedDays} 天、体重 ${stats.weightFirst?.toStringAsFixed(1) ?? '-'} 至 ${stats.weightLatest?.toStringAsFixed(1) ?? '-'} ${stats.weightUnit}、最长连续 ${stats.longestStreak} 天）的真实数据，写一段真诚、克制、有力量感的 2 句话年度寄语。只输出正文两句话，不要标题和代码块。';
                  final buf = StringBuffer();
                  await aiService
                      .sendChatMessageStream(
                        data: data,
                        rangeDays: 365,
                        english: english,
                        history: const [],
                        userMessage: prompt,
                        apiKeyOverride: key,
                        configOverride: cfg,
                      )
                      .forEach(buf.write);
                  final cleaned =
                      buf
                          .toString()
                          .replaceAll(RegExp(r'```[\s\S]*?```'), '')
                          .replaceAll(RegExp(r'^["“”\s]+|["“”\s]+$'), '')
                          .trim();
                  if (cleaned.isNotEmpty && c.mounted) {
                    setModalState(() => customReflection = cleaned);
                  }
                } catch (_) {
                  if (c.mounted) {
                    ScaffoldMessenger.maybeOf(c)
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(tr(c, '生成寄语失败，请稍后重试'))),
                      );
                  }
                } finally {
                  if (c.mounted) {
                    setModalState(() => generatingReflection = false);
                  }
                }
              }

              Future<Uint8List?> captureBoundaryPng(
                GlobalKey key, {
                double preferredRatio = 3.0,
              }) async {
                final boundary =
                    key.currentContext?.findRenderObject()
                        as RenderRepaintBoundary?;
                if (boundary == null) return null;
                ui.Image? image;
                try {
                  image = await boundary.toImage(pixelRatio: preferredRatio);
                } catch (_) {
                  image = await boundary.toImage(pixelRatio: 2.0);
                }
                try {
                  final byteData = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  return byteData?.buffer.asUint8List();
                } finally {
                  image.dispose();
                }
              }

              Future<void> exportLongPoster({required bool share}) async {
                if (exporting) return;
                final boundary =
                    repaintKey.currentContext?.findRenderObject()
                        as RenderRepaintBoundary?;
                if (boundary == null) return;
                setModalState(() {
                  activeAction = share ? 'share' : 'save';
                  batchProgress = null;
                });
                try {
                  final ratio = boundary.size.height > 1100 ? 2.5 : 3.0;
                  final bytes = await captureBoundaryPng(
                    repaintKey,
                    preferredRatio: ratio,
                  );
                  if (bytes == null) return;
                  final tag = selectedYear?.toString() ?? '365d';
                  final stamp = DateTime.now().millisecondsSinceEpoch;
                  final fileName = 'poise_annual_${tag}_$stamp.png';
                  if (share && onSharePng != null) {
                    await onSharePng(bytes, fileName);
                  } else {
                    if (c.mounted) Navigator.pop(c);
                    await onSavePng(bytes, fileName);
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
                    setModalState(() {
                      activeAction = null;
                      batchProgress = null;
                    });
                  }
                }
              }

              Future<void> saveSingleDeckSlide() async {
                if (exporting) return;
                final kind = slides[safeSlideIndex];
                final key = deckCaptureKeys[kind];
                if (key == null) return;
                setModalState(() {
                  activeAction = 'save_single';
                  batchProgress = null;
                });
                try {
                  final bytes = await captureBoundaryPng(
                    key,
                    preferredRatio: 3.0,
                  );
                  if (bytes == null) return;
                  final tag = selectedYear?.toString() ?? '365d';
                  final stamp = DateTime.now().millisecondsSinceEpoch;
                  final cardNum = (safeSlideIndex + 1).toString().padLeft(
                    2,
                    '0',
                  );
                  final fileName = 'poise_annual_${tag}_card${cardNum}_$stamp.png';
                  if (c.mounted) Navigator.pop(c);
                  await onSavePng(bytes, fileName);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.maybeOf(context)
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(tr(context, '保存图表失败，请重试'))),
                      );
                  }
                } finally {
                  if (c.mounted) {
                    setModalState(() => activeAction = null);
                  }
                }
              }

              Future<void> exportDeckBatch({required bool share}) async {
                if (exporting) return;
                setModalState(() {
                  activeAction = share ? 'share' : 'save';
                  batchProgress = '1/${slides.length}';
                });
                try {
                  final tag = selectedYear?.toString() ?? '365d';
                  final stamp = DateTime.now().millisecondsSinceEpoch;
                  final batch = <({Uint8List bytes, String fileName})>[];
                  for (var i = 0; i < slides.length; i++) {
                    if (c.mounted) {
                      setModalState(
                        () => batchProgress = '${i + 1}/${slides.length}',
                      );
                    }
                    final key = deckCaptureKeys[slides[i]];
                    if (key == null) continue;
                    final bytes = await captureBoundaryPng(
                      key,
                      preferredRatio: 3.0,
                    );
                    if (bytes == null || bytes.isEmpty) continue;
                    final numStr = (i + 1).toString().padLeft(2, '0');
                    batch.add((
                      bytes: bytes,
                      fileName: 'poise_annual_${tag}_card${numStr}_$stamp.png',
                    ));
                  }
                  if (batch.isEmpty) return;
                  if (share && onSharePngBatch != null) {
                    await onSharePngBatch(batch);
                  } else if (share && onSharePng != null) {
                    await onSharePng(
                      batch.first.bytes,
                      batch.first.fileName,
                    );
                  } else {
                    if (c.mounted) Navigator.pop(c);
                    if (onSavePngBatch != null) {
                      await onSavePngBatch(batch);
                    } else {
                      for (final item in batch) {
                        await onSavePng(item.bytes, item.fileName);
                      }
                    }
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
                    setModalState(() {
                      activeAction = null;
                      batchProgress = null;
                    });
                  }
                }
              }

              void jumpSlide(int nextIdx) {
                final clamped = nextIdx.clamp(0, slides.length - 1);
                setModalState(() => currentSlideIndex = clamped);
                if (pageController.hasClients) {
                  pageController.animateToPage(
                    clamped,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                  );
                }
              }

              final String saveLabelText;
              if (activeAction == 'save') {
                saveLabelText =
                    selectedFormat == AnnualPosterFormat.cardDeck &&
                            batchProgress != null
                        ? tr(c, '保存中 ${batchProgress!}…')
                        : tr(c, '生成中…');
              } else if (selectedFormat == AnnualPosterFormat.cardDeck) {
                saveLabelText = tr(c, '保存整套 (${slides.length})');
              } else {
                saveLabelText = tr(
                  c,
                  onSharePng != null ? '保存相册' : '保存长海报到相册',
                );
              }

              final String shareLabelText;
              if (activeAction == 'share') {
                shareLabelText =
                    selectedFormat == AnnualPosterFormat.cardDeck &&
                            batchProgress != null
                        ? tr(c, '准备中 ${batchProgress!}…')
                        : tr(c, '准备中…');
              } else {
                shareLabelText = tr(
                  c,
                  selectedFormat == AnnualPosterFormat.cardDeck
                      ? '分享整套'
                      : '直接分享',
                );
              }

              final vTheme = _AnnualThemeVisuals.of(selectedTheme);
              final tp = vTheme.base;

              return Material(
                color: tp.bgBottom,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        child: SizedBox.expand(
                          key: ValueKey('story-bg-${selectedTheme.name}'),
                          child: CustomPaint(
                            painter: _AnnualAuroraBackdropPainter(
                              visuals: vTheme,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            children: [
                              if (selectedFormat == AnnualPosterFormat.cardDeck)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    2,
                                  ),
                                  child: Row(
                                    children: [
                                      for (var i = 0; i < slides.length; i++) ...[
                                        if (i > 0) const SizedBox(width: 4),
                                        Expanded(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap:
                                                exporting
                                                    ? null
                                                    : () => jumpSlide(i),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 4,
                                                  ),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                child: Container(
                                                  height: 2.5,
                                                  color: tp.text.withValues(
                                                    alpha: .16,
                                                  ),
                                                  child:
                                                      i < safeSlideIndex
                                                          ? Container(
                                                            color: tp.primary,
                                                          )
                                                          : i == safeSlideIndex
                                                          ? TweenAnimationBuilder<
                                                            double
                                                          >(
                                                            key: ValueKey(
                                                              'story-bar-$safeSlideIndex',
                                                            ),
                                                            tween: Tween(
                                                              begin: 0.0,
                                                              end: 1.0,
                                                            ),
                                                            duration:
                                                                const Duration(
                                                                  milliseconds:
                                                                      340,
                                                                ),
                                                            curve:
                                                                Curves
                                                                    .easeOutCubic,
                                                            builder:
                                                                (
                                                                  _,
                                                                  val,
                                                                  __,
                                                                ) => Align(
                                                                  alignment:
                                                                      Alignment
                                                                          .centerLeft,
                                                                  child: FractionallySizedBox(
                                                                    widthFactor:
                                                                        val,
                                                                    child: Container(
                                                                      color:
                                                                          tp.primary,
                                                                    ),
                                                                  ),
                                                                ),
                                                          )
                                                          : const SizedBox.shrink(),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  8,
                                  4,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      CupertinoIcons.rosette,
                                      size: 17,
                                      color: tp.primary,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        tr(c, '年度身体总结'),
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: tp.text,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      key: const ValueKey(
                                        'annual-privacy-toggle',
                                      ),
                                      tooltip: tr(c, '隐私模式'),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      style: IconButton.styleFrom(
                                        backgroundColor:
                                            hideAbsoluteWeight
                                                ? tp.primary.withValues(
                                                  alpha: tp.dark ? .20 : .13,
                                                )
                                                : Colors.transparent,
                                        foregroundColor:
                                            hideAbsoluteWeight
                                                ? tp.primary
                                                : tp.muted,
                                      ),
                                      onPressed:
                                          exporting
                                              ? null
                                              : () => setModalState(
                                                () =>
                                                    hideAbsoluteWeight =
                                                        !hideAbsoluteWeight,
                                              ),
                                      icon: Icon(
                                        hideAbsoluteWeight
                                            ? CupertinoIcons.eye_slash
                                            : CupertinoIcons.eye,
                                        size: 16,
                                      ),
                                    ),
                                    if (aiService != null)
                                      TextButton.icon(
                                        key: const ValueKey(
                                          'annual-ai-reflection-btn',
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: tp.primary,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed:
                                            generatingReflection || exporting
                                                ? null
                                                : generateAiReflection,
                                        icon:
                                            generatingReflection
                                                ? SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 1.8,
                                                        color: tp.primary,
                                                      ),
                                                )
                                                : const Icon(
                                                  CupertinoIcons.sparkles,
                                                  size: 14,
                                                ),
                                        label: Text(
                                          tr(
                                            c,
                                            generatingReflection
                                                ? '撰写中…'
                                                : 'AI 写寄语',
                                          ),
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    IconButton(
                                      key: const ValueKey(
                                        'annual-story-close-btn',
                                      ),
                                      tooltip: tr(c, '关闭'),
                                      color: tp.text.withValues(alpha: .85),
                                      visualDensity: VisualDensity.compact,
                                      onPressed:
                                          exporting
                                              ? null
                                              : () => Navigator.pop(c),
                                      icon: const Icon(
                                        CupertinoIcons.xmark,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  6,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: SegmentedButton<AnnualPosterFormat>(
                                    showSelectedIcon: false,
                                    style: SegmentedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      foregroundColor: tp.text.withValues(
                                        alpha: .78,
                                      ),
                                      selectedForegroundColor: tp.primary,
                                      selectedBackgroundColor: tp.primary
                                          .withValues(
                                            alpha: tp.dark ? .18 : .13,
                                          ),
                                      side: BorderSide(
                                        color: tp.border,
                                        width: .7,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      textStyle: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    segments: [
                                      ButtonSegment<AnnualPosterFormat>(
                                        value: AnnualPosterFormat.longPoster,
                                        icon: const Icon(
                                          CupertinoIcons.doc_text,
                                          size: 14,
                                        ),
                                        label: Text(
                                          tr(c, '长海报'),
                                          key: const ValueKey(
                                            'annual-format-long',
                                          ),
                                        ),
                                      ),
                                      ButtonSegment<AnnualPosterFormat>(
                                        value: AnnualPosterFormat.cardDeck,
                                        icon: const Icon(
                                          CupertinoIcons
                                              .square_stack_3d_down_right,
                                          size: 14,
                                        ),
                                        label: Text(
                                          tr(c, '短图套卡'),
                                          key: const ValueKey(
                                            'annual-format-deck',
                                          ),
                                        ),
                                      ),
                                    ],
                                    selected: {selectedFormat},
                                    onSelectionChanged:
                                        exporting
                                            ? null
                                            : (next) {
                                              setModalState(() {
                                                selectedFormat = next.first;
                                                currentSlideIndex = 0;
                                              });
                                              if (selectedFormat ==
                                                      AnnualPosterFormat
                                                          .cardDeck &&
                                                  pageController.hasClients) {
                                                pageController.jumpToPage(0);
                                              }
                                            },
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final t in AnnualPosterTheme.values)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 5,
                                          ),
                                          child: ChoiceChip(
                                            key: ValueKey(
                                              'annual-theme-${t.name}',
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            labelPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 2,
                                                ),
                                            showCheckmark: false,
                                            backgroundColor: tp.cardSurface,
                                            selectedColor: tp.primary
                                                .withValues(
                                                  alpha: tp.dark ? .22 : .14,
                                                ),
                                            side: BorderSide(
                                              color:
                                                  selectedTheme == t
                                                      ? tp.primary.withValues(
                                                        alpha: .6,
                                                      )
                                                      : tp.border.withValues(
                                                        alpha: .6,
                                                      ),
                                              width: .7,
                                            ),
                                            label: Text(
                                              tr(
                                                c,
                                                t ==
                                                        AnnualPosterTheme
                                                            .midnightTeal
                                                    ? '极光典藏'
                                                    : t ==
                                                        AnnualPosterTheme
                                                            .obsidianGold
                                                    ? '黑金典藏'
                                                    : '瓷白画报',
                                              ),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight:
                                                    selectedTheme == t
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                color:
                                                    selectedTheme == t
                                                        ? tp.primary
                                                        : tp.text.withValues(
                                                          alpha: .82,
                                                        ),
                                              ),
                                            ),
                                            selected: selectedTheme == t,
                                            onSelected:
                                                exporting
                                                    ? null
                                                    : (_) => setModalState(
                                                      () => selectedTheme = t,
                                                    ),
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 5,
                                        ),
                                        child: ChoiceChip(
                                          key: const ValueKey(
                                            'annual-year-365',
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          materialTapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          labelPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 2,
                                              ),
                                          showCheckmark: false,
                                          backgroundColor: tp.cardSurface,
                                          selectedColor: tp.primary.withValues(
                                            alpha: tp.dark ? .22 : .14,
                                          ),
                                          side: BorderSide(
                                            color:
                                                selectedYear == null
                                                    ? tp.primary.withValues(
                                                      alpha: .6,
                                                    )
                                                    : tp.border.withValues(
                                                      alpha: .6,
                                                    ),
                                            width: .7,
                                          ),
                                          label: Text(
                                            tr(c, '近一年'),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight:
                                                  selectedYear == null
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                              color:
                                                  selectedYear == null
                                                      ? tp.primary
                                                      : tp.text.withValues(
                                                        alpha: .82,
                                                      ),
                                            ),
                                          ),
                                          selected: selectedYear == null,
                                          onSelected:
                                              exporting
                                                  ? null
                                                  : (_) => setModalState(() {
                                                    selectedYear = null;
                                                    currentSlideIndex = 0;
                                                  }),
                                        ),
                                      ),
                                      for (final y in years.take(4))
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 5,
                                          ),
                                          child: ChoiceChip(
                                            key: ValueKey('annual-year-$y'),
                                            visualDensity:
                                                VisualDensity.compact,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            labelPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 2,
                                                ),
                                            showCheckmark: false,
                                            backgroundColor: tp.cardSurface,
                                            selectedColor: tp.primary
                                                .withValues(
                                                  alpha: tp.dark ? .22 : .14,
                                                ),
                                            side: BorderSide(
                                              color:
                                                  selectedYear == y
                                                      ? tp.primary.withValues(
                                                        alpha: .6,
                                                      )
                                                      : tp.border.withValues(
                                                        alpha: .6,
                                                      ),
                                              width: .7,
                                            ),
                                            label: Text(
                                              '$y',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight:
                                                    selectedYear == y
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                color:
                                                    selectedYear == y
                                                        ? tp.primary
                                                        : tp.text.withValues(
                                                          alpha: .82,
                                                        ),
                                              ),
                                            ),
                                            selected: selectedYear == y,
                                            onSelected:
                                                exporting
                                                    ? null
                                                    : (_) => setModalState(() {
                                                      selectedYear = y;
                                                      currentSlideIndex = 0;
                                                    }),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (selectedFormat ==
                                  AnnualPosterFormat.longPoster)
                                Expanded(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      4,
                                      14,
                                      16,
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: RepaintBoundary(
                                          key: repaintKey,
                                          child: PoiseAnnualLongPoster(
                                            stats: stats,
                                            theme: selectedTheme,
                                            customReflection: customReflection,
                                            hideAbsoluteWeight:
                                                hideAbsoluteWeight,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else ...[
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      4,
                                      14,
                                      4,
                                    ),
                                    child: Center(
                                      child: AspectRatio(
                                        aspectRatio: 3 / 4,
                                        child: Stack(
                                          children: [
                                            Positioned.fill(
                                              child: ExcludeSemantics(
                                                child: IgnorePointer(
                                                  child: Opacity(
                                                    opacity: 0.004,
                                                    child: FittedBox(
                                                      fit: BoxFit.contain,
                                                      child: Stack(
                                                        children: [
                                                          for (
                                                            var i = 0;
                                                            i < slides.length;
                                                            i++
                                                          )
                                                            RepaintBoundary(
                                                              key:
                                                                  deckCaptureKeys[slides[i]],
                                                              child: PoiseAnnualDeckCard(
                                                                stats: stats,
                                                                theme:
                                                                    selectedTheme,
                                                                slide:
                                                                    slides[i],
                                                                slideIndex: i,
                                                                totalSlides:
                                                                    slides
                                                                        .length,
                                                                customReflection:
                                                                    customReflection,
                                                                includeQrKey:
                                                                    false,
                                                                hideAbsoluteWeight:
                                                                    hideAbsoluteWeight,
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            PageView.builder(
                                              key: const ValueKey(
                                                'annual-deck-pageview',
                                              ),
                                              controller: pageController,
                                              itemCount: slides.length,
                                              onPageChanged: (idx) {
                                                if (idx != currentSlideIndex) {
                                                  setModalState(
                                                    () =>
                                                        currentSlideIndex = idx,
                                                  );
                                                }
                                              },
                                              itemBuilder:
                                                  (_, i) =>
                                                      TweenAnimationBuilder<
                                                        double
                                                      >(
                                                        key: ValueKey(
                                                          'deck-anim-$i-${selectedTheme.name}-$hideAbsoluteWeight',
                                                        ),
                                                        tween: Tween(
                                                          begin: 0.95,
                                                          end: 1.0,
                                                        ),
                                                        duration:
                                                            const Duration(
                                                              milliseconds: 240,
                                                            ),
                                                        curve:
                                                            Curves.easeOutCubic,
                                                        builder:
                                                            (
                                                              _,
                                                              scale,
                                                              child,
                                                            ) => Transform.scale(
                                                              scale: scale,
                                                              child: Opacity(
                                                                opacity: ((scale -
                                                                            0.95) /
                                                                        0.05)
                                                                    .clamp(
                                                                      0.0,
                                                                      1.0,
                                                                    ),
                                                                child: child,
                                                              ),
                                                            ),
                                                        child: Center(
                                                          child: FittedBox(
                                                            fit: BoxFit.contain,
                                                            child: PoiseAnnualDeckCard(
                                                              stats: stats,
                                                              theme:
                                                                  selectedTheme,
                                                              slide: slides[i],
                                                              slideIndex: i,
                                                              totalSlides:
                                                                  slides.length,
                                                              customReflection:
                                                                  customReflection,
                                                              hideAbsoluteWeight:
                                                                  hideAbsoluteWeight,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    2,
                                    12,
                                    4,
                                  ),
                                  child: Row(
                                    children: [
                                      IconButton(
                                        key: const ValueKey(
                                          'annual-deck-prev-btn',
                                        ),
                                        color: tp.text,
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 30,
                                          minHeight: 30,
                                        ),
                                        onPressed:
                                            exporting || safeSlideIndex <= 0
                                                ? null
                                                : () => jumpSlide(
                                                  safeSlideIndex - 1,
                                                ),
                                        icon: const Icon(
                                          CupertinoIcons.chevron_left,
                                          size: 16,
                                        ),
                                      ),
                                      Expanded(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              for (
                                                var i = 0;
                                                i < slides.length;
                                                i++
                                              )
                                                Container(
                                                  width:
                                                      i == safeSlideIndex
                                                          ? 14
                                                          : 6,
                                                  height: 6,
                                                  margin:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 2.5,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        i == safeSlideIndex
                                                            ? tp.primary
                                                            : tp.text
                                                                .withValues(
                                                                  alpha: .22,
                                                                ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                ),
                                              const SizedBox(width: 6),
                                              Text(
                                                '${safeSlideIndex + 1}/${slides.length}',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: tp.muted,
                                                  fontFeatures: const [
                                                    ui.FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        key: const ValueKey(
                                          'annual-deck-next-btn',
                                        ),
                                        color: tp.text,
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 30,
                                          minHeight: 30,
                                        ),
                                        onPressed:
                                            exporting ||
                                                    safeSlideIndex >=
                                                        slides.length - 1
                                                ? null
                                                : () => jumpSlide(
                                                  safeSlideIndex + 1,
                                                ),
                                        icon: const Icon(
                                          CupertinoIcons.chevron_right,
                                          size: 16,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      TextButton.icon(
                                        key: const ValueKey(
                                          'annual-deck-save-single-btn',
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: tp.primary,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed:
                                            exporting
                                                ? null
                                                : saveSingleDeckSlide,
                                        icon: const Icon(
                                          CupertinoIcons.arrow_down_circle,
                                          size: 14,
                                        ),
                                        label: Text(
                                          tr(c, '存此页'),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              Container(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  14,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(
                                      color: tp.border.withValues(alpha: .45),
                                      width: .6,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children:
                                      onSharePng != null ||
                                              onSharePngBatch != null
                                          ? [
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                key: const ValueKey(
                                                  'annual-poster-save-btn',
                                                ),
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor:
                                                      tp.cardSurface,
                                                  foregroundColor: tp.text,
                                                  side: BorderSide(
                                                    color: tp.border,
                                                  ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 10,
                                                      ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          14,
                                                        ),
                                                  ),
                                                ),
                                                onPressed:
                                                    exporting
                                                        ? null
                                                        : () =>
                                                            selectedFormat ==
                                                                    AnnualPosterFormat
                                                                        .cardDeck
                                                                ? exportDeckBatch(
                                                                  share: false,
                                                                )
                                                                : exportLongPoster(
                                                                  share: false,
                                                                ),
                                                icon:
                                                    activeAction == 'save'
                                                        ? SizedBox(
                                                          width: 14,
                                                          height: 14,
                                                          child:
                                                              CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                                color:
                                                                    tp.primary,
                                                              ),
                                                        )
                                                        : const Icon(
                                                          CupertinoIcons
                                                              .arrow_down_to_line,
                                                          size: 16,
                                                        ),
                                                label: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(saveLabelText),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: FilledButton.icon(
                                                key: const ValueKey(
                                                  'annual-poster-share-btn',
                                                ),
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: tp.primary,
                                                  foregroundColor:
                                                      tp.dark
                                                          ? const Color(
                                                            0xFF0A1410,
                                                          )
                                                          : Colors.white,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 10,
                                                      ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          14,
                                                        ),
                                                  ),
                                                ),
                                                onPressed:
                                                    exporting
                                                        ? null
                                                        : () =>
                                                            selectedFormat ==
                                                                    AnnualPosterFormat
                                                                        .cardDeck
                                                                ? exportDeckBatch(
                                                                  share: true,
                                                                )
                                                                : exportLongPoster(
                                                                  share: true,
                                                                ),
                                                icon:
                                                    activeAction == 'share'
                                                        ? SizedBox(
                                                          width: 14,
                                                          height: 14,
                                                          child:
                                                              CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                                color:
                                                                    tp.dark
                                                                        ? const Color(
                                                                          0xFF0A1410,
                                                                        )
                                                                        : Colors
                                                                            .white,
                                                              ),
                                                        )
                                                        : const Icon(
                                                          CupertinoIcons.share,
                                                          size: 16,
                                                        ),
                                                label: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(shareLabelText),
                                                ),
                                              ),
                                            ),
                                          ]
                                          : [
                                            Expanded(
                                              child: OutlinedButton(
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor:
                                                      tp.cardSurface,
                                                  foregroundColor: tp.text,
                                                  side: BorderSide(
                                                    color: tp.border,
                                                  ),
                                                ),
                                                onPressed:
                                                    exporting
                                                        ? null
                                                        : () =>
                                                            Navigator.pop(c),
                                                child: Text(tr(c, '关闭')),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              flex: 2,
                                              child: FilledButton.icon(
                                                key: const ValueKey(
                                                  'annual-poster-save-btn',
                                                ),
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: tp.primary,
                                                  foregroundColor:
                                                      tp.dark
                                                          ? const Color(
                                                            0xFF0A1410,
                                                          )
                                                          : Colors.white,
                                                ),
                                                onPressed:
                                                    exporting
                                                        ? null
                                                        : () =>
                                                            selectedFormat ==
                                                                    AnnualPosterFormat
                                                                        .cardDeck
                                                                ? exportDeckBatch(
                                                                  share: false,
                                                                )
                                                                : exportLongPoster(
                                                                  share: false,
                                                                ),
                                                icon:
                                                    activeAction == 'save'
                                                        ? SizedBox(
                                                          width: 14,
                                                          height: 14,
                                                          child:
                                                              CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                                color:
                                                                    tp.dark
                                                                        ? const Color(
                                                                          0xFF0A1410,
                                                                        )
                                                                        : Colors
                                                                            .white,
                                                              ),
                                                        )
                                                        : const Icon(
                                                          CupertinoIcons
                                                              .arrow_down_to_line,
                                                          size: 16,
                                                        ),
                                                label: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(saveLabelText),
                                                ),
                                              ),
                                            ),
                                          ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
    );
  } finally {
    pageController.dispose();
  }
}
