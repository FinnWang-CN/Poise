import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'model.dart';

enum ActivitySource { healthConnect, healthKit, pedometer, manual }

extension ActivitySourceInfo on ActivitySource {
  String get label => switch (this) {
    ActivitySource.healthConnect => 'Health Connect',
    ActivitySource.healthKit => 'HealthKit',
    ActivitySource.pedometer => '本机计步',
    ActivitySource.manual => '手动记录',
  };

  bool get isLayer1 =>
      this == ActivitySource.healthConnect || this == ActivitySource.healthKit;

  static ActivitySource? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in ActivitySource.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

String normalizeWorkoutType(String raw) {
  final upper = raw.trim().toUpperCase();
  if (upper.isEmpty) return 'other';
  if (upper.contains('RUN') || upper.contains('JOG')) return 'running';
  if (upper.contains('WALK')) return 'walking';
  if (upper.contains('BIK') || upper.contains('CYCL')) return 'cycling';
  if (upper.contains('SWIM')) return 'swimming';
  if (upper.contains('STRENGTH') ||
      upper.contains('WEIGHTLIFT') ||
      upper.contains('CALISTHENICS')) {
    return 'strength';
  }
  if (upper.contains('YOGA') || upper.contains('PILATES')) return 'yoga';
  if (upper.contains('HIGH_INTENSITY') || upper.contains('HIIT')) return 'hiit';
  if (upper.contains('HIKE') || upper.contains('HIKING')) return 'hiking';
  if (upper.contains('BADMINTON')) return 'badminton';
  if (upper.contains('BASKETBALL')) return 'basketball';
  return 'other';
}

String workoutTypeLabel(String type) => switch (type) {
  'running' => '跑步',
  'walking' => '步行',
  'cycling' => '骑行',
  'swimming' => '游泳',
  'strength' => '力量训练',
  'yoga' => '瑜伽',
  'hiit' => 'HIIT',
  'hiking' => '徒步',
  'badminton' => '羽毛球',
  'basketball' => '篮球',
  _ => '运动',
};

class WorkoutRecord {
  final String id;
  final DateTime start;
  final DateTime end;
  final String type;
  final double? kcal;
  final double? distanceMeters;
  final String sourceName;

  const WorkoutRecord({
    required this.id,
    required this.start,
    required this.end,
    this.type = 'other',
    this.kcal,
    this.distanceMeters,
    this.sourceName = '',
  });

  int get durationMinutes {
    final diff = end.difference(start).inMinutes;
    return diff < 1 ? 1 : diff;
  }

  String get typeLabel => workoutTypeLabel(type);

  Map<String, dynamic> toJson() => {
    'id': id,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'type': type,
    if (kcal != null) 'kcal': kcal,
    if (distanceMeters != null) 'distanceMeters': distanceMeters,
    if (sourceName.isNotEmpty) 'sourceName': sourceName,
  };

  factory WorkoutRecord.fromJson(Map<String, dynamic> j) {
    final id = (j['id'] as String? ?? '').trim();
    if (id.isEmpty) {
      throw const FormatException('运动记录缺少 ID');
    }
    final start = DateTime.parse(j['start'] as String).toLocal();
    final end = DateTime.parse(j['end'] as String).toLocal();
    if (start.year < 1900 ||
        start.year > 2200 ||
        end.year < 1900 ||
        end.year > 2200) {
      throw const FormatException('运动记录时间不合法');
    }
    final kcalRaw = (j['kcal'] as num?)?.toDouble();
    final distRaw = (j['distanceMeters'] as num?)?.toDouble();
    final kcal =
        kcalRaw != null && kcalRaw.isFinite && kcalRaw >= 0 && kcalRaw <= 20000
            ? kcalRaw
            : null;
    final dist =
        distRaw != null && distRaw.isFinite && distRaw >= 0 && distRaw <= 500000
            ? distRaw
            : null;
    return WorkoutRecord(
      id: id,
      start: start,
      end: end.isBefore(start) ? start : end,
      type: normalizeWorkoutType(j['type'] as String? ?? 'other'),
      kcal: kcal,
      distanceMeters: dist,
      sourceName: (j['sourceName'] as String? ?? '').trim(),
    );
  }
}

class ActivityDayLog {
  final String date; // YYYY-MM-DD
  final int? steps;
  final double? activeKcal;
  final double? distanceMeters;
  final List<WorkoutRecord> workouts;
  final ActivitySource? source;
  final String sourceName;
  final DateTime? updatedAt;

  ActivityDayLog({
    required this.date,
    this.steps,
    this.activeKcal,
    this.distanceMeters,
    List<WorkoutRecord>? workouts,
    this.source,
    this.sourceName = '',
    this.updatedAt,
  }) : workouts = List.unmodifiable(workouts ?? const []);

  bool get isEmpty =>
      steps == null &&
      activeKcal == null &&
      distanceMeters == null &&
      workouts.isEmpty;

  double? get workoutKcal {
    double sum = 0;
    var found = false;
    for (final w in workouts) {
      if (w.kcal != null && w.kcal! > 0 && w.kcal!.isFinite) {
        sum += w.kcal!;
        found = true;
      }
    }
    return found ? sum : null;
  }

  double? effectiveBurnKcal({required double weightKg}) {
    if (activeKcal != null && activeKcal! > 0) return activeKcal;
    final wk = workoutKcal;
    if (wk != null && wk > 0) return wk;
    if (steps != null && steps! > 0) {
      final safeWeight = weightKg.isFinite ? weightKg.clamp(30.0, 200.0) : 65.0;
      return (steps! * 0.0005 * safeWeight).roundToDouble();
    }
    return null;
  }

  bool get isBurnEstimated =>
      (activeKcal == null || activeKcal! <= 0) &&
      (workoutKcal == null || workoutKcal! <= 0) &&
      steps != null &&
      steps! > 0;

  ActivityDayLog copyWith({
    int? steps,
    bool clearSteps = false,
    double? activeKcal,
    bool clearActiveKcal = false,
    double? distanceMeters,
    bool clearDistanceMeters = false,
    List<WorkoutRecord>? workouts,
    ActivitySource? source,
    bool clearSource = false,
    String? sourceName,
    DateTime? updatedAt,
  }) => ActivityDayLog(
    date: date,
    steps: clearSteps ? null : (steps ?? this.steps),
    activeKcal: clearActiveKcal ? null : (activeKcal ?? this.activeKcal),
    distanceMeters:
        clearDistanceMeters ? null : (distanceMeters ?? this.distanceMeters),
    workouts: workouts ?? this.workouts,
    source: clearSource ? null : (source ?? this.source),
    sourceName: sourceName ?? this.sourceName,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// Merges [incoming] into this day log respecting source priority:
  /// `manual` > Layer 1 (`healthConnect` / `healthKit`) > Layer 2 (`pedometer`).
  ActivityDayLog mergeIncoming(ActivityDayLog incoming) {
    assert(date == incoming.date);
    if (incoming.isEmpty) return this;
    if (isEmpty) return incoming;

    final existingSrc = source;
    final incomingSrc = incoming.source;
    final mergedWorkouts = <String, WorkoutRecord>{
      for (final w in workouts) w.id: w,
      for (final w in incoming.workouts) w.id: w,
    };
    final workoutList = mergedWorkouts.values.toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    if (incomingSrc == ActivitySource.manual) {
      return ActivityDayLog(
        date: date,
        steps: incoming.steps ?? steps,
        activeKcal: incoming.activeKcal ?? activeKcal,
        distanceMeters: incoming.distanceMeters ?? distanceMeters,
        workouts: workoutList,
        source: ActivitySource.manual,
        sourceName:
            incoming.sourceName.isNotEmpty ? incoming.sourceName : sourceName,
        updatedAt: incoming.updatedAt ?? DateTime.now(),
      );
    }

    if (incomingSrc != null && incomingSrc.isLayer1) {
      final hasIncomingSteps = incoming.steps != null && incoming.steps! > 0;
      final hasIncomingKcal =
          incoming.activeKcal != null && incoming.activeKcal! > 0;
      final keepManualSteps =
          existingSrc == ActivitySource.manual && steps != null && steps! > 0;
      final keepManualKcal =
          existingSrc == ActivitySource.manual &&
          activeKcal != null &&
          activeKcal! > 0;
      final nextSteps =
          keepManualSteps
              ? steps
              : (hasIncomingSteps ? incoming.steps : steps);
      final nextKcal =
          keepManualKcal
              ? activeKcal
              : (hasIncomingKcal ? incoming.activeKcal : activeKcal);
      final nextDist = incoming.distanceMeters ?? distanceMeters;
      final contributed =
          hasIncomingSteps || hasIncomingKcal || incoming.workouts.isNotEmpty;
      final nextSource =
          existingSrc == ActivitySource.manual
              ? ActivitySource.manual
              : (contributed ? incomingSrc : (existingSrc ?? incomingSrc));
      final nextSourceName =
          contributed && incoming.sourceName.isNotEmpty
              ? incoming.sourceName
              : sourceName;
      return ActivityDayLog(
        date: date,
        steps: nextSteps,
        activeKcal: nextKcal,
        distanceMeters: nextDist,
        workouts: workoutList,
        source: nextSource,
        sourceName: nextSourceName,
        updatedAt: incoming.updatedAt ?? DateTime.now(),
      );
    }

    // Layer 2 (pedometer): never overwrite manual or Layer 1 steps.
    final canReplaceSteps =
        existingSrc == null || existingSrc == ActivitySource.pedometer;
    int? nextSteps = steps;
    ActivitySource? nextSource = existingSrc;
    String nextSourceName = sourceName;
    if (canReplaceSteps) {
      final best = math.max(steps ?? 0, incoming.steps ?? 0);
      if (best > 0) {
        nextSteps = best;
        nextSource = ActivitySource.pedometer;
        if (incoming.sourceName.isNotEmpty) {
          nextSourceName = incoming.sourceName;
        }
      }
    } else if ((steps == null || steps! <= 0) &&
        incoming.steps != null &&
        incoming.steps! > 0) {
      nextSteps = incoming.steps;
    }
    final nextDist =
        canReplaceSteps
            ? (incoming.distanceMeters ?? distanceMeters)
            : (distanceMeters ?? incoming.distanceMeters);
    return ActivityDayLog(
      date: date,
      steps: nextSteps,
      activeKcal: activeKcal ?? incoming.activeKcal,
      distanceMeters: nextDist,
      workouts: workoutList,
      source: nextSource,
      sourceName: nextSourceName,
      updatedAt: incoming.updatedAt ?? updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    if (steps != null) 'steps': steps,
    if (activeKcal != null) 'activeKcal': activeKcal,
    if (distanceMeters != null) 'distanceMeters': distanceMeters,
    if (workouts.isNotEmpty)
      'workouts': workouts.map((w) => w.toJson()).toList(),
    if (source != null) 'source': source!.name,
    if (sourceName.isNotEmpty) 'sourceName': sourceName,
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
  };

  factory ActivityDayLog.fromJson(Map<String, dynamic> j) {
    final date = (j['date'] as String? ?? '').trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('运动日期格式不合法');
    }
    final parsedDate = DateTime.tryParse(date);
    if (parsedDate == null || dateLabel(parsedDate) != date) {
      throw const FormatException('运动日期不合法');
    }
    final rawSteps = (j['steps'] as num?)?.round();
    final steps =
        rawSteps != null && rawSteps >= 0 && rawSteps <= 300000
            ? rawSteps
            : null;
    final rawKcal = (j['activeKcal'] as num?)?.toDouble();
    final activeKcal =
        rawKcal != null && rawKcal.isFinite && rawKcal >= 0 && rawKcal <= 20000
            ? rawKcal
            : null;
    final rawDist = (j['distanceMeters'] as num?)?.toDouble();
    final distanceMeters =
        rawDist != null && rawDist.isFinite && rawDist >= 0 && rawDist <= 500000
            ? rawDist
            : null;
    final workouts = <WorkoutRecord>[];
    final rawWorkouts = j['workouts'];
    if (rawWorkouts is List) {
      for (final item in rawWorkouts) {
        if (item is Map<String, dynamic>) {
          try {
            workouts.add(WorkoutRecord.fromJson(item));
          } catch (_) {}
        } else if (item is Map) {
          try {
            workouts.add(
              WorkoutRecord.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ),
            );
          } catch (_) {}
        }
      }
    }
    final updatedRaw = j['updatedAt'] as String?;
    return ActivityDayLog(
      date: date,
      steps: steps,
      activeKcal: activeKcal,
      distanceMeters: distanceMeters,
      workouts: workouts,
      source: ActivitySourceInfo.fromName(j['source'] as String?),
      sourceName: (j['sourceName'] as String? ?? '').trim(),
      updatedAt:
          updatedRaw == null ? null : DateTime.tryParse(updatedRaw)?.toLocal(),
    );
  }
}

class ActivityData {
  static const int defaultStepGoal = 8000;
  final Map<String, ActivityDayLog> days;
  final int stepGoal;

  ActivityData({
    Map<String, ActivityDayLog>? days,
    int stepGoal = defaultStepGoal,
  }) : days = Map.unmodifiable(days ?? const {}),
       stepGoal = stepGoal.clamp(1000, 50000);

  ActivityDayLog day(String date) => days[date] ?? ActivityDayLog(date: date);

  bool get hasAnyData => days.values.any((d) => !d.isEmpty);

  ActivityData copyWith({
    Map<String, ActivityDayLog>? days,
    int? stepGoal,
  }) => ActivityData(
    days: days ?? this.days,
    stepGoal: stepGoal ?? this.stepGoal,
  );

  ActivityData withDay(ActivityDayLog log) {
    final next = Map<String, ActivityDayLog>.from(days);
    if (log.isEmpty) {
      next.remove(log.date);
    } else {
      next[log.date] = log;
    }
    return ActivityData(days: next, stepGoal: stepGoal);
  }

  ActivityData mergeDays(Iterable<ActivityDayLog> incoming) {
    final next = Map<String, ActivityDayLog>.from(days);
    for (final item in incoming) {
      if (item.isEmpty) continue;
      final existing = next[item.date];
      final merged = existing == null ? item : existing.mergeIncoming(item);
      if (!merged.isEmpty) {
        next[item.date] = merged;
      }
    }
    return ActivityData(days: next, stepGoal: stepGoal);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'stepGoal': stepGoal,
    'days': {
      for (final e in days.entries)
        if (!e.value.isEmpty) e.key: e.value.toJson(),
    },
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory ActivityData.fromJson(Map<String, dynamic> j) {
    final goalRaw = (j['stepGoal'] as num?)?.round() ?? defaultStepGoal;
    final days = <String, ActivityDayLog>{};
    final rawDays = j['days'];
    if (rawDays is Map) {
      for (final e in rawDays.entries) {
        if (e.value is Map) {
          try {
            final map = (e.value as Map).map(
              (k, v) => MapEntry(k.toString(), v),
            );
            final log = ActivityDayLog.fromJson({
              'date': e.key.toString(),
              ...map,
            });
            if (!log.isEmpty) days[log.date] = log;
          } catch (_) {}
        }
      }
    }
    return ActivityData(days: days, stepGoal: goalRaw);
  }

  factory ActivityData.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('运动数据格式不合法');
    }
    return ActivityData.fromJson(decoded);
  }
}

class ActivitySettings {
  static const healthAutoSyncKey = 'poise.activity.healthAutoSync.v1';
  static const healthConnectedKey = 'poise.activity.healthConnected.v1';
  static const pedometerEnabledKey = 'poise.activity.pedometerEnabled.v1';
  static const androidBgStepsKey = 'poise.activity.androidBgSteps.v1';
  static const autoFillFoodBurnKey = 'poise.activity.autoFillFoodBurn.v1';
  static const syncDaysKey = 'poise.activity.syncDays.v1';

  final bool healthAutoSync;
  final bool healthConnected;
  final bool pedometerEnabled;
  final bool androidBgSteps;
  final bool autoFillFoodBurn;
  final int syncDays;

  const ActivitySettings({
    this.healthAutoSync = false,
    this.healthConnected = false,
    this.pedometerEnabled = false,
    this.androidBgSteps = false,
    this.autoFillFoodBurn = true,
    this.syncDays = 14,
  });

  static Future<ActivitySettings> load() async {
    final p = await SharedPreferences.getInstance();
    final rawDays = p.getInt(syncDaysKey) ?? 14;
    return ActivitySettings(
      healthAutoSync: p.getBool(healthAutoSyncKey) ?? false,
      healthConnected: p.getBool(healthConnectedKey) ?? false,
      pedometerEnabled: p.getBool(pedometerEnabledKey) ?? false,
      androidBgSteps: p.getBool(androidBgStepsKey) ?? false,
      autoFillFoodBurn: p.getBool(autoFillFoodBurnKey) ?? true,
      syncDays: (rawDays == 7 || rawDays == 30) ? rawDays : 14,
    );
  }

  static Future<void> setHealthConnected({
    required bool connected,
    required bool autoSync,
    required int days,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(healthConnectedKey, connected);
    await p.setBool(healthAutoSyncKey, autoSync);
    await p.setInt(syncDaysKey, days == 7 ? 7 : (days == 30 ? 30 : 14));
  }

  static Future<void> setHealthAutoSync(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(healthAutoSyncKey, value);
  }

  static Future<void> setSyncDays(int days) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(syncDaysKey, days == 7 ? 7 : (days == 30 ? 30 : 14));
  }

  static Future<void> setPedometerEnabled(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(pedometerEnabledKey, value);
  }

  static Future<void> setAndroidBgSteps(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(androidBgStepsKey, value);
  }

  static Future<void> setAutoFillFoodBurn(bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(autoFillFoodBurnKey, value);
  }
}

class ActivityStore {
  static const dataKey = 'poise.activity.v1';

  Future<ActivityData> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(dataKey);
    if (raw == null || raw.trim().isEmpty) return ActivityData();
    try {
      return ActivityData.decode(raw);
    } catch (_) {
      return ActivityData();
    }
  }

  Future<void> save(ActivityData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(dataKey, data.encode());
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(dataKey);
  }
}

/// Anchor state used for Android `Sensor.TYPE_STEP_COUNTER` daily rollover.
class StepCounterAnchor {
  final String date; // YYYY-MM-DD
  final int lastRawSteps;
  final int lastElapsedMs;
  final int todaySteps;
  final DateTime updatedAt;

  const StepCounterAnchor({
    required this.date,
    required this.lastRawSteps,
    required this.lastElapsedMs,
    required this.todaySteps,
    required this.updatedAt,
  });
}

/// Advances [prev] with a hardware step counter reading (`rawSteps` since boot,
/// `elapsedMs` since boot, and local wall clock `now`).
StepCounterAnchor advanceStepCounterAnchor({
  StepCounterAnchor? prev,
  required int rawSteps,
  required int elapsedMs,
  required DateTime now,
}) {
  final safeRaw = rawSteps < 0 ? 0 : rawSteps;
  final safeElapsed = elapsedMs < 0 ? 0 : elapsedMs;
  final today = dayOf(now);
  final todayKey = dateLabel(today);
  final startOfToday = DateTime(today.year, today.month, today.day);
  final bootTime = now.subtract(Duration(milliseconds: safeElapsed));
  final bootedToday = !bootTime.isBefore(startOfToday);

  if (prev == null) {
    return StepCounterAnchor(
      date: todayKey,
      lastRawSteps: safeRaw,
      lastElapsedMs: safeElapsed,
      todaySteps: bootedToday ? safeRaw : 0,
      updatedAt: now,
    );
  }

  final rebooted =
      safeElapsed < prev.lastElapsedMs || safeRaw < prev.lastRawSteps;
  final delta = rebooted ? safeRaw : (safeRaw - prev.lastRawSteps);
  final prevDay = DateTime.tryParse(prev.date);
  final dayDiff =
      prevDay == null ? 999 : today.difference(dayOf(prevDay)).inDays;

  int nextTodaySteps;
  if (dayDiff == 0) {
    // Same day: add delta (or full rawSteps after a mid-day reboot).
    nextTodaySteps = math.max(0, prev.todaySteps + delta);
  } else if (dayDiff < 0) {
    // Clock moved backwards: preserve existing count and refresh baseline.
    nextTodaySteps = prev.todaySteps;
  } else {
    // New calendar day.
    if (rebooted) {
      nextTodaySteps = bootedToday ? safeRaw : 0;
    } else if (dayDiff == 1 && prev.updatedAt.hour >= 21) {
      nextTodaySteps = math.max(0, math.min(delta, 100000));
    } else {
      nextTodaySteps = 0;
    }
  }

  return StepCounterAnchor(
    date: todayKey,
    lastRawSteps: safeRaw,
    lastElapsedMs: safeElapsed,
    todaySteps: math.min(nextTodaySteps, 300000),
    updatedAt: now,
  );
}

class ActivityTrendBucket {
  final DateTime start;
  final DateTime end;
  final String label;
  final double? steps;
  final double? activeKcal;
  final int loggedDays;
  final int goalHitDays;

  const ActivityTrendBucket({
    required this.start,
    required this.end,
    required this.label,
    required this.steps,
    required this.activeKcal,
    required this.loggedDays,
    required this.goalHitDays,
  });
}

class ActivityPeriodStats {
  final double? avgSteps;
  final double? totalActiveKcal;
  final int loggedDays;
  final int goalHitDays;
  final int? goalHitPercent;
  final List<ActivityDayLog> daily;

  const ActivityPeriodStats({
    required this.avgSteps,
    required this.totalActiveKcal,
    required this.loggedDays,
    required this.goalHitDays,
    required this.goalHitPercent,
    required this.daily,
  });
}

ActivityPeriodStats summarizeActivityPeriod({
  required ActivityData data,
  required DateTime start,
  required DateTime end,
}) {
  final s = dayOf(start);
  final e = dayOf(end);
  final daily = <ActivityDayLog>[];
  double stepsSum = 0;
  int stepsDays = 0;
  int hitDays = 0;
  double kcalSum = 0;
  var hasKcal = false;

  for (var d = s; !d.isAfter(e); d = DateTime(d.year, d.month, d.day + 1)) {
    final log = data.days[dateLabel(d)];
    if (log == null || log.isEmpty) continue;
    daily.add(log);
    if (log.steps != null && log.steps! > 0) {
      stepsSum += log.steps!;
      stepsDays++;
      if (log.steps! >= data.stepGoal) hitDays++;
    }
    if (log.activeKcal != null && log.activeKcal! > 0) {
      kcalSum += log.activeKcal!;
      hasKcal = true;
    }
  }

  return ActivityPeriodStats(
    avgSteps: stepsDays == 0 ? null : stepsSum / stepsDays,
    totalActiveKcal: hasKcal ? kcalSum : null,
    loggedDays: daily.length,
    goalHitDays: hitDays,
    goalHitPercent:
        stepsDays == 0 ? null : ((hitDays * 100) / stepsDays).round(),
    daily: daily,
  );
}

List<ActivityTrendBucket> buildActivityTrendBuckets({
  required ActivityData data,
  required DateTime start,
  required DateTime end,
  required int rangeDays,
  required bool english,
}) {
  final s = dayOf(start);
  final e = dayOf(end);
  if (rangeDays <= 30) {
    final buckets = <ActivityTrendBucket>[];
    for (var d = s; !d.isAfter(e); d = DateTime(d.year, d.month, d.day + 1)) {
      final log = data.days[dateLabel(d)];
      final steps =
          log != null && log.steps != null && log.steps! > 0
              ? log.steps!.toDouble()
              : null;
      buckets.add(
        ActivityTrendBucket(
          start: d,
          end: d,
          label: '${d.month}/${d.day}',
          steps: steps,
          activeKcal: log?.activeKcal,
          loggedDays: steps == null ? 0 : 1,
          goalHitDays: (steps != null && steps >= data.stepGoal) ? 1 : 0,
        ),
      );
    }
    return buckets;
  }

  if (rangeDays <= 90) {
    final buckets = <ActivityTrendBucket>[];
    for (var ws = s; !ws.isAfter(e); ws = DateTime(ws.year, ws.month, ws.day + 7)) {
      final rawWe = DateTime(ws.year, ws.month, ws.day + 6);
      final we = rawWe.isAfter(e) ? e : rawWe;
      double sum = 0;
      double kcalSum = 0;
      var count = 0;
      var hits = 0;
      var hasKcal = false;
      for (var d = ws; !d.isAfter(we); d = DateTime(d.year, d.month, d.day + 1)) {
        final log = data.days[dateLabel(d)];
        if (log?.steps != null && log!.steps! > 0) {
          sum += log.steps!;
          count++;
          if (log.steps! >= data.stepGoal) hits++;
        }
        if (log?.activeKcal != null && log!.activeKcal! > 0) {
          kcalSum += log.activeKcal!;
          hasKcal = true;
        }
      }
      buckets.add(
        ActivityTrendBucket(
          start: ws,
          end: we,
          label: '${ws.month}/${ws.day}',
          steps: count == 0 ? null : sum / count,
          activeKcal: hasKcal ? kcalSum : null,
          loggedDays: count,
          goalHitDays: hits,
        ),
      );
    }
    return buckets;
  }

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
  final buckets = <ActivityTrendBucket>[];
  var cursor = DateTime(s.year, s.month, 1);
  while (!cursor.isAfter(e)) {
    final ms = cursor.isBefore(s) ? s : cursor;
    final monthEnd = DateTime(cursor.year, cursor.month + 1, 0);
    final me = monthEnd.isAfter(e) ? e : monthEnd;
    double sum = 0;
    double kcalSum = 0;
    var count = 0;
    var hits = 0;
    var hasKcal = false;
    for (var d = ms; !d.isAfter(me); d = DateTime(d.year, d.month, d.day + 1)) {
      final log = data.days[dateLabel(d)];
      if (log?.steps != null && log!.steps! > 0) {
        sum += log.steps!;
        count++;
        if (log.steps! >= data.stepGoal) hits++;
      }
      if (log?.activeKcal != null && log!.activeKcal! > 0) {
        kcalSum += log.activeKcal!;
        hasKcal = true;
      }
    }
    buckets.add(
      ActivityTrendBucket(
        start: ms,
        end: me,
        label: english ? enMonths[cursor.month - 1] : '${cursor.month}月',
        steps: count == 0 ? null : sum / count,
        activeKcal: hasKcal ? kcalSum : null,
        loggedDays: count,
        goalHitDays: hits,
      ),
    );
    cursor = DateTime(cursor.year, cursor.month + 1, 1);
  }
  return buckets;
}

String formatSteps(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final fromEnd = s.length - i;
    buf.write(s[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) {
      buf.write(',');
    }
  }
  return buf.toString();
}

ActivityData buildDemoActivityData({DateTime? now}) {
  final today = dayOf(now ?? DateTime.now());
  final days = <String, ActivityDayLog>{};
  const pattern = [
    8420, 6310, 9540, 7280, 10860, 5890, 9120,
    7650, 8940, 6420, 11230, 8010, 5420, 9380,
    7140, 8620, 10410, 6870, 9260, 7530, 8810,
    6190, 9740, 8350, 10190, 7420, 8960, 6780,
    9450, 7840,
  ];
  for (var i = 29; i >= 0; i--) {
    final d = DateTime(today.year, today.month, today.day - i);
    final key = dateLabel(d);
    final steps = pattern[(29 - i) % pattern.length];
    final activeKcal = (steps * 0.036 + (i % 3 == 0 ? 120 : 0)).roundToDouble();
    final workouts = <WorkoutRecord>[
      if (i == 0)
        WorkoutRecord(
          id: 'demo-w-0',
          start: DateTime(d.year, d.month, d.day, 18, 20),
          end: DateTime(d.year, d.month, d.day, 18, 55),
          type: 'running',
          kcal: 295,
          distanceMeters: 5200,
          sourceName: 'Demo',
        ),
      if (i == 2)
        WorkoutRecord(
          id: 'demo-w-2',
          start: DateTime(d.year, d.month, d.day, 19, 10),
          end: DateTime(d.year, d.month, d.day, 20, 0),
          type: 'strength',
          kcal: 240,
          sourceName: 'Demo',
        ),
      if (i == 5)
        WorkoutRecord(
          id: 'demo-w-5',
          start: DateTime(d.year, d.month, d.day, 8, 15),
          end: DateTime(d.year, d.month, d.day, 9, 5),
          type: 'cycling',
          kcal: 360,
          distanceMeters: 16400,
          sourceName: 'Demo',
        ),
      if (i == 9)
        WorkoutRecord(
          id: 'demo-w-9',
          start: DateTime(d.year, d.month, d.day, 18, 40),
          end: DateTime(d.year, d.month, d.day, 19, 15),
          type: 'running',
          kcal: 280,
          distanceMeters: 4800,
          sourceName: 'Demo',
        ),
    ];
    days[key] = ActivityDayLog(
      date: key,
      steps: steps,
      activeKcal: activeKcal,
      distanceMeters: (steps * 0.72).roundToDouble(),
      workouts: workouts,
      source: ActivitySource.pedometer,
      sourceName: 'Demo',
      updatedAt: today,
    );
  }
  return ActivityData(days: days, stepGoal: ActivityData.defaultStepGoal);
}
