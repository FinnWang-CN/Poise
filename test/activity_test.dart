import 'package:bodylog/activity_core.dart';
import 'package:bodylog/activity_page.dart';
import 'package:bodylog/activity_service.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/food_page.dart';
import 'package:bodylog/language.dart';
import 'package:bodylog/main.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/nutrition_core.dart';
import 'package:bodylog/store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart' hide MealType;
import 'package:shared_preferences/shared_preferences.dart';

class _MemAiVault implements AiKeyVault {
  String? value;
  _MemAiVault(this.value);
  @override
  Future<String?> read({AiProvider? provider}) async => value;
  @override
  Future<void> write(String key, {AiProvider? provider}) async => value = key;
  @override
  Future<void> delete({AiProvider? provider}) async => value = null;
}

class _FakePedometerBridge implements PedometerBridge {
  bool available = true;
  bool permitted = false;
  bool requestReturns = true;
  bool bgEnabled = false;
  List<PedometerDayReading> readings = const [];

  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> hasPermission() async => permitted;
  @override
  Future<bool> requestPermission() async {
    if (requestReturns) permitted = true;
    return requestReturns;
  }

  @override
  Future<List<PedometerDayReading>> readDays(int days) async => readings;
  @override
  Future<bool> setBackgroundTracking(bool enabled) async {
    bgEnabled = enabled;
    return true;
  }

  @override
  Future<bool> isBackgroundTrackingEnabled() async => bgEnabled;
}

class _FakeActivityHealth extends Health {
  bool available = true;
  Set<HealthDataType> allowed = {
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.WORKOUT,
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.TOTAL_CALORIES_BURNED,
  };
  List<HealthDataType>? requested;
  Map<String, int> stepsByDate = {};
  List<HealthDataPoint> points = [];

  @override
  Future<void> configure() async {}
  @override
  Future<bool> isHealthConnectAvailable() async => available;
  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async =>
      defaultTargetPlatform == TargetPlatform.iOS
          ? null
          : types.every(allowed.contains);

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    requested = types;
    return true;
  }

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime, {
    bool includeManualEntry = true,
  }) async {
    return stepsByDate[dateLabel(dayOf(startTime))];
  }

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async => points.where((p) => types.contains(p.type)).toList();

  @override
  List<HealthDataPoint> removeDuplicates(List<HealthDataPoint> points) {
    final seen = <String>{};
    final out = <HealthDataPoint>[];
    for (final p in points) {
      final k = p.uuid.isNotEmpty
          ? p.uuid
          : '${p.type.name}:${p.dateFrom.toIso8601String()}';
      if (seen.add(k)) out.add(p);
    }
    return out;
  }
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('activity_core', () {
    test('JSON round-trip and validation bounds', () {
      final now = DateTime(2026, 12, 25, 18, 30);
      final data = ActivityData(
        stepGoal: 10000,
        days: {
          '2026-12-25': ActivityDayLog(
            date: '2026-12-25',
            steps: 9420,
            activeKcal: 365,
            distanceMeters: 6820,
            source: ActivitySource.healthKit,
            sourceName: 'Apple Watch',
            updatedAt: now,
            workouts: [
              WorkoutRecord(
                id: 'wk-1',
                start: DateTime(2026, 12, 25, 17, 30),
                end: DateTime(2026, 12, 25, 18, 5),
                type: 'running',
                kcal: 290,
                distanceMeters: 5000,
                sourceName: 'Apple Watch',
              ),
            ],
          ),
        },
      );

      final decoded = ActivityData.decode(data.encode());
      expect(decoded.stepGoal, 10000);
      final day = decoded.day('2026-12-25');
      expect(day.steps, 9420);
      expect(day.activeKcal, 365);
      expect(day.source, ActivitySource.healthKit);
      expect(day.workouts.single.type, 'running');
      expect(day.workouts.single.durationMinutes, 35);

      // Invalid values are dropped safely.
      final sanitized = ActivityDayLog.fromJson({
        'date': '2026-12-25',
        'steps': 9999999,
        'activeKcal': -10,
      });
      expect(sanitized.isEmpty, isTrue);
    });

    test('merge priority: manual > Layer 1 > Layer 2 and workout dedup', () {
      final ped1 = ActivityDayLog(
        date: '2026-12-25',
        steps: 5200,
        source: ActivitySource.pedometer,
        sourceName: 'Sensor',
      );
      final ped2 = ActivityDayLog(
        date: '2026-12-25',
        steps: 4100, // e.g., smaller value after reboot
        source: ActivitySource.pedometer,
        sourceName: 'Sensor',
      );
      expect(ped1.mergeIncoming(ped2).steps, 5200);

      final ped3 = ActivityDayLog(
        date: '2026-12-25',
        steps: 6400,
        source: ActivitySource.pedometer,
        sourceName: 'Sensor',
      );
      final afterPed = ped1.mergeIncoming(ped3);
      expect(afterPed.steps, 6400);

      final health = ActivityDayLog(
        date: '2026-12-25',
        steps: 7850,
        activeKcal: 310,
        source: ActivitySource.healthConnect,
        sourceName: 'Health Connect',
        workouts: [
          WorkoutRecord(
            id: 'w1',
            start: DateTime(2026, 12, 25, 7, 0),
            end: DateTime(2026, 12, 25, 7, 30),
            type: 'walking',
            kcal: 120,
          ),
        ],
      );
      final mergedL1 = afterPed.mergeIncoming(health);
      expect(mergedL1.steps, 7850);
      expect(mergedL1.source, ActivitySource.healthConnect);
      expect(mergedL1.workouts, hasLength(1));

      // Layer 2 arriving later must NOT overwrite Layer 1 steps.
      final pedLater = ActivityDayLog(
        date: '2026-12-25',
        steps: 9999,
        source: ActivitySource.pedometer,
      );
      final afterPedLater = mergedL1.mergeIncoming(pedLater);
      expect(afterPedLater.steps, 7850);
      expect(afterPedLater.source, ActivitySource.healthConnect);

      // Duplicate workout IDs deduplicate cleanly.
      final healthDup = health.copyWith(
        workouts: [
          WorkoutRecord(
            id: 'w1',
            start: DateTime(2026, 12, 25, 7, 0),
            end: DateTime(2026, 12, 25, 7, 35),
            type: 'walking',
            kcal: 135,
          ),
        ],
      );
      final mergedDup = afterPedLater.mergeIncoming(healthDup);
      expect(mergedDup.workouts, hasLength(1));
      expect(mergedDup.workouts.single.kcal, 135);
    });

    test('effectiveBurnKcal priority and estimation flag', () {
      final both = ActivityDayLog(
        date: '2026-12-25',
        steps: 10000,
        activeKcal: 420,
        workouts: [
          WorkoutRecord(
            id: 'w1',
            start: DateTime(2026, 12, 25, 7),
            end: DateTime(2026, 12, 25, 7, 30),
            kcal: 200,
          ),
        ],
      );
      expect(both.effectiveBurnKcal(weightKg: 70), 420);
      expect(both.isBurnEstimated, isFalse);

      final workoutOnly = ActivityDayLog(
        date: '2026-12-25',
        steps: 10000,
        workouts: [
          WorkoutRecord(
            id: 'w1',
            start: DateTime(2026, 12, 25, 7),
            end: DateTime(2026, 12, 25, 7, 30),
            kcal: 215,
          ),
        ],
      );
      expect(workoutOnly.effectiveBurnKcal(weightKg: 70), 215);
      expect(workoutOnly.isBurnEstimated, isFalse);

      final stepsOnly = ActivityDayLog(
        date: '2026-12-25',
        steps: 8000,
      );
      // 8000 * 0.0005 * 70 = 280
      expect(stepsOnly.effectiveBurnKcal(weightKg: 70), 280);
      expect(stepsOnly.isBurnEstimated, isTrue);
    });

    test('advanceStepCounterAnchor handles boot, reboot, and rollover', () {
      // First run, booted 2 days ago -> baseline is 0 today.
      final day1Morning = DateTime(2026, 12, 24, 8, 0);
      final a1 = advanceStepCounterAnchor(
        rawSteps: 50000,
        elapsedMs: const Duration(days: 2).inMilliseconds,
        now: day1Morning,
      );
      expect(a1.todaySteps, 0);

      // First run, booted earlier today -> keep rawSteps.
      final a1BootToday = advanceStepCounterAnchor(
        rawSteps: 1200,
        elapsedMs: const Duration(hours: 2).inMilliseconds,
        now: day1Morning,
      );
      expect(a1BootToday.todaySteps, 1200);

      // Same-day increment.
      final a2 = advanceStepCounterAnchor(
        prev: a1,
        rawSteps: 53200,
        elapsedMs: const Duration(days: 2, hours: 4).inMilliseconds,
        now: DateTime(2026, 12, 24, 12, 0),
      );
      expect(a2.todaySteps, 3200);

      // Same-day reboot adds new raw steps onto existing today count.
      final a3 = advanceStepCounterAnchor(
        prev: a2,
        rawSteps: 850,
        elapsedMs: const Duration(minutes: 25).inMilliseconds,
        now: DateTime(2026, 12, 24, 22, 30),
      );
      expect(a3.todaySteps, 4050);

      // Next-day no reboot after late-evening reading (hour >= 21) carries delta.
      final a4 = advanceStepCounterAnchor(
        prev: a3,
        rawSteps: 1200,
        elapsedMs: const Duration(hours: 10).inMilliseconds,
        now: DateTime(2026, 12, 25, 8, 0),
      );
      expect(a4.todaySteps, 350);

      // Multi-day gap resets cleanly to 0 when phone wasn't rebooted today.
      final a5 = advanceStepCounterAnchor(
        prev: a4,
        rawSteps: 9000,
        elapsedMs: const Duration(days: 3).inMilliseconds,
        now: DateTime(2026, 12, 28, 9, 0),
      );
      expect(a5.todaySteps, 0);
    });
  });

  group('ActivityService', () {
    test('Layer 1 reads steps, dedups active kcal, parses workouts, respects silent mode', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final now = DateTime(2026, 12, 25, 18, 0);
      final fakeHealth = _FakeActivityHealth()
        ..stepsByDate = {'2026-12-25': 8340, '2026-12-24': 6120}
        ..points = [
          HealthDataPoint(
            uuid: 'kcal-1',
            value: NumericHealthValue(numericValue: 180),
            type: HealthDataType.ACTIVE_ENERGY_BURNED,
            unit: HealthDataUnit.KILOCALORIE,
            dateFrom: DateTime(2026, 12, 25, 8, 0),
            dateTo: DateTime(2026, 12, 25, 8, 30),
            sourcePlatform: HealthPlatformType.googleHealthConnect,
            sourceDeviceId: 'd1',
            sourceId: 's1',
            sourceName: 'Mi Fitness',
          ),
          // Duplicate UUID must not double-count.
          HealthDataPoint(
            uuid: 'kcal-1',
            value: NumericHealthValue(numericValue: 180),
            type: HealthDataType.ACTIVE_ENERGY_BURNED,
            unit: HealthDataUnit.KILOCALORIE,
            dateFrom: DateTime(2026, 12, 25, 8, 0),
            dateTo: DateTime(2026, 12, 25, 8, 30),
            sourcePlatform: HealthPlatformType.googleHealthConnect,
            sourceDeviceId: 'd1',
            sourceId: 's1',
            sourceName: 'Mi Fitness',
          ),
          HealthDataPoint(
            uuid: 'kcal-2',
            value: NumericHealthValue(numericValue: 145),
            type: HealthDataType.ACTIVE_ENERGY_BURNED,
            unit: HealthDataUnit.KILOCALORIE,
            dateFrom: DateTime(2026, 12, 25, 17, 0),
            dateTo: DateTime(2026, 12, 25, 17, 30),
            sourcePlatform: HealthPlatformType.googleHealthConnect,
            sourceDeviceId: 'd1',
            sourceId: 's1',
            sourceName: 'Mi Fitness',
          ),
          HealthDataPoint(
            uuid: 'wk-1',
            value: WorkoutHealthValue(
              workoutActivityType: HealthWorkoutActivityType.RUNNING,
              totalEnergyBurned: 260,
              totalDistance: 4500,
            ),
            type: HealthDataType.WORKOUT,
            unit: HealthDataUnit.MINUTE,
            dateFrom: DateTime(2026, 12, 25, 17, 0),
            dateTo: DateTime(2026, 12, 25, 17, 30),
            sourcePlatform: HealthPlatformType.googleHealthConnect,
            sourceDeviceId: 'd1',
            sourceId: 's1',
            sourceName: 'Mi Fitness',
          ),
        ];

      final svc = ActivityService(
        health: fakeHealth,
        pedometer: _FakePedometerBridge(),
      );
      final silent = await svc.readHealthActivity(
        days: 2,
        requestAccess: false,
        now: now,
      );
      expect(fakeHealth.requested, isNull);
      final today = silent.days.firstWhere((d) => d.date == '2026-12-25');
      expect(today.steps, 8340);
      expect(today.activeKcal, 325);
      expect(today.workouts.single.type, 'running');
      expect(today.workouts.single.kcal, 260);
    });

    test('Android partial permission skips workouts while keeping steps', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final fakeHealth = _FakeActivityHealth()
        ..allowed = {HealthDataType.STEPS}
        ..stepsByDate = {'2026-12-25': 7200};
      final svc = ActivityService(
        health: fakeHealth,
        pedometer: _FakePedometerBridge(),
      );
      final res = await svc.readHealthActivity(
        days: 1,
        requestAccess: false,
        now: DateTime(2026, 12, 25, 12),
      );
      expect(res.days.single.steps, 7200);
      expect(res.days.single.workouts, isEmpty);
      expect(res.notices, contains('锻炼记录未获读取授权'));
    });

    test('syncEnabledSources falls back to pedometer when Health Connect unavailable', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final fakeHealth = _FakeActivityHealth()..available = false;
      final fakePed = _FakePedometerBridge()
        ..permitted = true
        ..readings = const [
          PedometerDayReading(date: '2026-12-25', steps: 6432),
        ];
      final svc = ActivityService(health: fakeHealth, pedometer: fakePed);
      final res = await svc.syncEnabledSources(
        settings: const ActivitySettings(
          healthAutoSync: true,
          healthConnected: true,
          pedometerEnabled: true,
          syncDays: 7,
        ),
        now: DateTime(2026, 12, 25, 12),
      );
      expect(res.days.single.steps, 6432);
      expect(res.days.single.source, ActivitySource.pedometer);
    });
  });

  group('Activity UI & integration', () {
    testWidgets('ActivityPage enables pedometer, syncs Health, updates goal, and clears', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final todayKey = dateLabel(dayOf(DateTime.now()));
      final fakePed = _FakePedometerBridge()
        ..readings = [PedometerDayReading(date: todayKey, steps: 5210)];
      final fakeHealth = _FakeActivityHealth()
        ..stepsByDate = {todayKey: 8890};
      final svc = ActivityService(health: fakeHealth, pedometer: fakePed);
      var current = ActivityData();

      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ActivityPage(
            initial: current,
            referenceWeightKg: 70,
            service: svc,
            onSave: (next) async {
              current = next;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable pedometer (Layer 2).
      final pedSwitch = find.byKey(const ValueKey('activity-pedometer-switch'));
      await tester.scrollUntilVisible(
        pedSwitch,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(pedSwitch);
      await tester.pumpAndSettle();
      await tester.tap(pedSwitch);
      await tester.pumpAndSettle();
      expect(current.day(todayKey).steps, 5210);
      expect(current.day(todayKey).source, ActivitySource.pedometer);

      // Sync Health Connect (Layer 1 overrides Layer 2 steps).
      final syncBtn = find.byKey(const ValueKey('activity-sync-health-btn'));
      await tester.scrollUntilVisible(
        syncBtn,
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(syncBtn);
      await tester.pumpAndSettle();
      await tester.tap(syncBtn);
      await tester.pumpAndSettle();
      expect(current.day(todayKey).steps, 8890);
      expect(current.day(todayKey).source, ActivitySource.healthConnect);

      // Edit daily step goal.
      final goalBtn = find.byKey(const ValueKey('activity-goal-btn'));
      await tester.scrollUntilVisible(
        goalBtn,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(goalBtn);
      await tester.pumpAndSettle();
      await tester.tap(goalBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('10,000'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(current.stepGoal, 10000);

      // Clear local activity cache.
      final clearBtn = find.text('清空本地运动记录');
      await tester.scrollUntilVisible(
        clearBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();
      expect(current.hasAnyData, isFalse);
      expect(current.stepGoal, 10000);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('FoodPage auto-fills synced burn and respects manual override', (
      tester,
    ) async {
      final today = dayOf(DateTime.now());
      final todayKey = dateLabel(today);
      final ai = GeminiBodyService(vault: _MemAiVault(null));
      addTearDown(ai.dispose);
      final body = BodyData(height: 175, goal: 70, records: [
        Measurement(id: 'm1', time: today, kg: 70),
      ]);
      final foodSynced = FoodData(
        days: {
          todayKey: FoodDayLog(
            date: todayKey,
            entries: [
              FoodEntry(
                id: 'f1',
                name: 'Lunch',
                meal: MealType.lunch,
                kcal: 600,
              ),
            ],
          ),
        },
      );
      final activity = ActivityData(
        days: {
          todayKey: ActivityDayLog(
            date: todayKey,
            steps: 8000,
            activeKcal: 340,
            source: ActivitySource.healthKit,
          ),
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: FoodPage(
              bodyData: body,
              foodData: foodSynced,
              activityData: activity,
              autoFillActivityBurn: true,
              aiService: ai,
              onSave: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('运动消耗 340 · 同步'), findsOneWidget);
      expect(find.text('8,000 步'), findsOneWidget);
      expect(find.text('净摄入 260'), findsOneWidget);

      // Manual activityKcal takes precedence over synced burn.
      final foodManual = FoodData(
        days: {
          todayKey: foodSynced.day(todayKey).copyWith(activityKcal: 500),
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: FoodPage(
              bodyData: body,
              foodData: foodManual,
              activityData: activity,
              autoFillActivityBurn: true,
              aiService: ai,
              onSave: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('运动消耗 500'), findsOneWidget);
      expect(find.text('净摄入 100'), findsOneWidget);
    });

    for (final locale in ['zh', 'en']) {
      testWidgets(
        '$locale Today activity card and Trends steps chart fit 320px @ 1.3x',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(320, 740);
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final now = dayOf(DateTime.now());
          final activity = buildDemoActivityData(now: now);
          final body = BodyData(
            height: 175,
            goal: 70,
            records: [Measurement(id: 'w1', time: now, kg: 72.4)],
          );
          SharedPreferences.setMockInitialValues({
            LanguageStore.key: locale,
            BodyStore.key: body.encode(),
            ActivityStore.dataKey: activity.encode(),
            ActivitySettings.pedometerEnabledKey: true,
          });
          final ai = GeminiBodyService(vault: _MemAiVault(null));
          addTearDown(ai.dispose);

          await tester.pumpWidget(
            BodyApp(
              aiService: ai,
              activityService: ActivityService(
                health: _FakeActivityHealth()..available = false,
                pedometer: _FakePedometerBridge()..available = false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final card = find.byKey(const ValueKey('today-activity-card'));
          await tester.scrollUntilVisible(
            card,
            180,
            scrollable: find.byType(Scrollable).last,
          );
          expect(card, findsOneWidget);
          expect(tester.takeException(), isNull);

          // Open Trends -> switch to Steps metric.
          await tester.tap(find.byKey(const ValueKey('nav-tab-趋势')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(locale == 'zh' ? '步数' : 'Steps'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          if (locale == 'en') {
            final texts = tester
                .widgetList<Text>(find.byType(Text))
                .map((w) => w.data ?? '')
                .join('\n');
            expect(
              RegExp(r'[\u4e00-\u9fff]').hasMatch(texts),
              isFalse,
              reason: 'Unexpected Han text in EN Trends Steps:\n$texts',
            );
          }

          // Switch across ranges to verify buckets render cleanly.
          for (final label in [
            locale == 'zh' ? '近 7 天' : '7d',
            locale == 'zh' ? '近 90 天' : '90d',
            locale == 'zh' ? '近一年' : '1y',
          ]) {
            final finder = find.text(label);
            if (finder.evaluate().isNotEmpty) {
              await tester.tap(finder.first);
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  });
}
