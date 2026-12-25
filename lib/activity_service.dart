import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import 'activity_core.dart';
import 'model.dart';

class PedometerDayReading {
  final String date; // YYYY-MM-DD
  final int steps;
  final double? distanceMeters;

  const PedometerDayReading({
    required this.date,
    required this.steps,
    this.distanceMeters,
  });
}

abstract class PedometerBridge {
  Future<bool> isAvailable();
  Future<bool> hasPermission();
  Future<bool> requestPermission();
  Future<List<PedometerDayReading>> readDays(int days);
  Future<bool> setBackgroundTracking(bool enabled);
  Future<bool> isBackgroundTrackingEnabled();
}

class MethodChannelPedometerBridge implements PedometerBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.qingheng.bodylog/activity',
  );

  const MethodChannelPedometerBridge();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel
              .invokeMethod<bool>('isPedometerAvailable')
              .timeout(const Duration(milliseconds: 800)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasPermission() async {
    try {
      return await _channel
              .invokeMethod<bool>('hasActivityPermission')
              .timeout(const Duration(milliseconds: 800)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _channel
              .invokeMethod<bool>('requestActivityPermission')
              .timeout(const Duration(seconds: 30)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<PedometerDayReading>> readDays(int days) async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('readPedometerDays', {'days': days})
          .timeout(const Duration(seconds: 5));
      if (raw == null) return const [];
      final out = <PedometerDayReading>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final date = (item['date'] ?? '').toString().trim();
        final steps = (item['steps'] as num?)?.round() ?? 0;
        final dist = (item['distanceMeters'] as num?)?.toDouble();
        if (date.isEmpty || steps <= 0) continue;
        out.add(
          PedometerDayReading(
            date: date,
            steps: steps,
            distanceMeters:
                (dist != null && dist.isFinite && dist > 0) ? dist : null,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> setBackgroundTracking(bool enabled) async {
    try {
      return await _channel
              .invokeMethod<bool>('setBackgroundStepTracking', {
                'enabled': enabled,
              })
              .timeout(const Duration(seconds: 5)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isBackgroundTrackingEnabled() async {
    try {
      return await _channel
              .invokeMethod<bool>('isBackgroundStepTrackingEnabled')
              .timeout(const Duration(milliseconds: 800)) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

class ActivitySyncResult {
  final List<ActivityDayLog> days;
  final List<String> notices;

  const ActivitySyncResult({
    this.days = const [],
    this.notices = const [],
  });
}

class ActivityService {
  final Health _health;
  final PedometerBridge _pedometer;

  ActivityService({Health? health, PedometerBridge? pedometer})
    : _health = health ?? Health(),
      _pedometer = pedometer ?? const MethodChannelPedometerBridge();

  bool get supported =>
      !kIsWeb &&
      const [
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform);

  bool get android => defaultTargetPlatform == TargetPlatform.android;
  bool get ios => defaultTargetPlatform == TargetPlatform.iOS;
  String get healthPlatformName => android ? 'Health Connect' : 'HealthKit';

  Future<bool> isHealthAvailable() async {
    if (!supported) return false;
    try {
      await _health.configure();
      return !android || await _health.isHealthConnectAvailable();
    } catch (_) {
      return false;
    }
  }

  Future<void> installHealthConnect() => _health.installHealthConnect();

  List<HealthDataType> get _healthTypes => [
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.WORKOUT,
    if (android) HealthDataType.TOTAL_CALORIES_BURNED,
    if (android) HealthDataType.DISTANCE_DELTA,
  ];

  Future<ActivitySyncResult> readHealthActivity({
    required int days,
    required bool requestAccess,
    DateTime? now,
  }) async {
    if (!supported) {
      return const ActivitySyncResult(notices: ['当前平台不支持系统健康运动同步。']);
    }
    if (!await isHealthAvailable()) {
      throw StateError('系统健康服务不可用，请安装或更新 Health Connect。');
    }
    final safeDays = days.clamp(1, 30);
    final refNow = now ?? DateTime.now();
    final today = dayOf(refNow);
    final start = DateTime(today.year, today.month, today.day - (safeDays - 1));
    final types = _healthTypes;
    final permissions = List.filled(types.length, HealthDataAccess.READ);

    if (requestAccess &&
        await _health.hasPermissions(types, permissions: permissions) != true) {
      await _health.requestAuthorization(types, permissions: permissions);
    }

    final notices = <String>[];
    final byDate = <String, _DayAccumulator>{};
    _DayAccumulator slot(String dateKey) =>
        byDate.putIfAbsent(dateKey, () => _DayAccumulator());

    final source =
        android ? ActivitySource.healthConnect : ActivitySource.healthKit;

    // 1. Daily aggregated steps (native platform deduplication across phone + watch).
    var canReadSteps = true;
    if (android) {
      canReadSteps =
          await _health.hasPermissions(
            const [HealthDataType.STEPS],
            permissions: const [HealthDataAccess.READ],
          ) ==
          true;
    }
    if (canReadSteps) {
      for (var i = 0; i < safeDays; i++) {
        final d = DateTime(start.year, start.month, start.day + i);
        final next = DateTime(d.year, d.month, d.day + 1);
        final dayEnd = d == today ? refNow : next;
        try {
          final count = await _health.getTotalStepsInInterval(d, dayEnd);
          if (count != null && count > 0) {
            slot(dateLabel(d)).steps = count;
          }
        } catch (_) {
          if (i == safeDays - 1) {
            notices.add('步数读取失败，已保留本地数据。');
          }
        }
      }
    } else {
      notices.add('步数未获读取授权');
    }

    // 2. Active calories burned per local calendar day.
    var canReadActiveKcal = true;
    if (android) {
      canReadActiveKcal =
          await _health.hasPermissions(
            const [HealthDataType.ACTIVE_ENERGY_BURNED],
            permissions: const [HealthDataAccess.READ],
          ) ==
          true;
    }
    if (canReadActiveKcal) {
      try {
        final raw = await _health.getHealthDataFromTypes(
          types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
          startTime: start,
          endTime: refNow,
        );
        final clean = _health.removeDuplicates(raw);
        for (final p in clean) {
          if (p.value is! NumericHealthValue) continue;
          final v = (p.value as NumericHealthValue).numericValue.toDouble();
          if (!v.isFinite || v <= 0) continue;
          final key = dateLabel(dayOf(p.dateFrom.toLocal()));
          final acc = slot(key);
          acc.activeKcal = (acc.activeKcal ?? 0) + v;
          if (p.sourceName.isNotEmpty) acc.sourceName = p.sourceName;
        }
      } catch (_) {
        notices.add('活动消耗读取失败，已保留本地数据。');
      }
    } else {
      notices.add('活动消耗未获读取授权');
    }

    // 3. Workouts (Android internal handler also reads distance, total kcal, and steps).
    var canReadWorkouts = true;
    if (android) {
      canReadWorkouts =
          await _health.hasPermissions(
            const [
              HealthDataType.WORKOUT,
              HealthDataType.DISTANCE_DELTA,
              HealthDataType.TOTAL_CALORIES_BURNED,
              HealthDataType.STEPS,
            ],
            permissions: const [
              HealthDataAccess.READ,
              HealthDataAccess.READ,
              HealthDataAccess.READ,
              HealthDataAccess.READ,
            ],
          ) ==
          true;
    }
    if (canReadWorkouts) {
      try {
        final raw = await _health.getHealthDataFromTypes(
          types: const [HealthDataType.WORKOUT],
          startTime: start,
          endTime: refNow,
        );
        final clean = _health.removeDuplicates(raw);
        for (final p in clean) {
          final val = p.value;
          if (val is! WorkoutHealthValue) continue;
          final from = p.dateFrom.toLocal();
          final to = p.dateTo.toLocal();
          final key = dateLabel(dayOf(from));
          final id =
              p.uuid.isNotEmpty
                  ? p.uuid
                  : 'wk:${from.toUtc().millisecondsSinceEpoch}:${val.workoutActivityType.name}';
          final acc = slot(key);
          acc.workouts.add(
            WorkoutRecord(
              id: id,
              start: from,
              end: to.isBefore(from) ? from : to,
              type: normalizeWorkoutType(val.workoutActivityType.name),
              kcal:
                  (val.totalEnergyBurned != null && val.totalEnergyBurned! > 0)
                      ? val.totalEnergyBurned!.toDouble()
                      : null,
              distanceMeters:
                  (val.totalDistance != null && val.totalDistance! > 0)
                      ? val.totalDistance!.toDouble()
                      : null,
              sourceName: p.sourceName,
            ),
          );
          if (p.sourceName.isNotEmpty) acc.sourceName = p.sourceName;
        }
      } catch (_) {
        notices.add('锻炼记录读取失败，已保留本地数据。');
      }
    } else {
      notices.add('锻炼记录未获读取授权');
    }

    if (ios) {
      notices.add('Apple 不披露读取权限状态；空结果可能表示无数据或未授权。');
    }

    final resultDays = <ActivityDayLog>[];
    final sortedKeys = byDate.keys.toList()..sort();
    for (final key in sortedKeys) {
      final acc = byDate[key]!;
      final log = ActivityDayLog(
        date: key,
        steps: acc.steps,
        activeKcal:
            acc.activeKcal != null && acc.activeKcal! > 0
                ? acc.activeKcal!.roundToDouble()
                : null,
        workouts: acc.workouts..sort((a, b) => a.start.compareTo(b.start)),
        source: source,
        sourceName:
            acc.sourceName.isNotEmpty ? acc.sourceName : healthPlatformName,
        updatedAt: refNow,
      );
      if (!log.isEmpty) resultDays.add(log);
    }

    return ActivitySyncResult(
      days: resultDays,
      notices: notices.toSet().toList(),
    );
  }

  Future<bool> isPedometerAvailable() async {
    if (!supported) return false;
    return _pedometer.isAvailable();
  }

  Future<bool> hasPedometerPermission() async {
    if (!supported) return false;
    return _pedometer.hasPermission();
  }

  Future<bool> requestPedometerPermission() async {
    if (!supported) return false;
    return _pedometer.requestPermission();
  }

  Future<ActivitySyncResult> readPedometerActivity({
    int days = 7,
    required bool requestAccess,
    DateTime? now,
  }) async {
    if (!supported) {
      return const ActivitySyncResult(notices: ['当前平台不支持本机硬件计步。']);
    }
    if (!await isPedometerAvailable()) {
      return const ActivitySyncResult(notices: ['当前设备未检测到硬件计步传感器。']);
    }
    var granted = await hasPedometerPermission();
    if (!granted && requestAccess) {
      granted = await requestPedometerPermission();
    }
    if (!granted) {
      return const ActivitySyncResult(notices: ['未获得运动与健身读取权限。']);
    }
    final safeDays = ios ? days.clamp(1, 7) : days.clamp(1, 30);
    final readings = await _pedometer.readDays(safeDays);
    final refNow = now ?? DateTime.now();
    final sourceLabel = ios ? 'iPhone 运动协处理器' : '本机计步传感器';
    final out = <ActivityDayLog>[];
    for (final r in readings) {
      if (r.steps <= 0) continue;
      out.add(
        ActivityDayLog(
          date: r.date,
          steps: r.steps,
          distanceMeters: r.distanceMeters,
          source: ActivitySource.pedometer,
          sourceName: sourceLabel,
          updatedAt: refNow,
        ),
      );
    }
    return ActivitySyncResult(days: out);
  }

  Future<bool> setAndroidBackgroundTracking(bool enabled) async {
    if (!supported || !android) return false;
    return _pedometer.setBackgroundTracking(enabled);
  }

  Future<bool> isAndroidBackgroundTrackingEnabled() async {
    if (!supported || !android) return false;
    return _pedometer.isBackgroundTrackingEnabled();
  }

  /// Silent background/foreground refresh across enabled sources.
  /// Merges Layer 2 first, then Layer 1 so HealthKit / Health Connect wins.
  Future<ActivitySyncResult> syncEnabledSources({
    required ActivitySettings settings,
    DateTime? now,
  }) async {
    if (!supported) return const ActivitySyncResult();
    final notices = <String>[];
    final combined = <String, ActivityDayLog>{};

    void fold(List<ActivityDayLog> items) {
      for (final item in items) {
        if (item.isEmpty) continue;
        final prev = combined[item.date];
        combined[item.date] = prev == null ? item : prev.mergeIncoming(item);
      }
    }

    if (settings.pedometerEnabled) {
      try {
        final ped = await readPedometerActivity(
          days: ios ? 7 : 14,
          requestAccess: false,
          now: now,
        );
        fold(ped.days);
        notices.addAll(ped.notices);
      } catch (_) {}
    }

    if (settings.healthAutoSync && settings.healthConnected) {
      try {
        final health = await readHealthActivity(
          days: settings.syncDays,
          requestAccess: false,
          now: now,
        );
        fold(health.days);
        notices.addAll(health.notices);
      } catch (_) {}
    }

    final sortedDays = combined.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return ActivitySyncResult(
      days: sortedDays,
      notices: notices.toSet().toList(),
    );
  }
}

class _DayAccumulator {
  int? steps;
  double? activeKcal;
  final List<WorkoutRecord> workouts = [];
  String sourceName = '';
}
