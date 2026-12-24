import 'dart:typed_data';
import 'package:bodylog/ai_actions.dart';
import 'package:bodylog/ai_scheduler.dart';
import 'package:bodylog/calendar_export.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/language.dart';
import 'package:bodylog/main.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/nutrition_core.dart';
import 'package:bodylog/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCalendarExportScheduler implements AiScheduler {
  final List<(Uint8List bytes, String fileName)> savedImages = [];
  final List<(Uint8List bytes, String fileName, String? title)> sharedImages = [];
  final List<(String content, String fileName, String mimeType)> sharedFiles = [];

  @override
  Future<AiScheduleExecutionResult> addCalendarEvents(
    List<AiScheduleAction> events, {
    DateTime? now,
  }) async =>
      const AiScheduleExecutionResult(outcome: AiScheduleOutcome.added);

  @override
  Future<AiScheduleExecutionResult> openCalendarEvent(
    AiScheduleAction event, {
    DateTime? now,
  }) async =>
      const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.openedSystemUi,
      );

  @override
  Future<AiScheduleExecutionResult> setAlarm(AiScheduleAction alarm) async =>
      const AiScheduleExecutionResult(outcome: AiScheduleOutcome.added);

  @override
  Future<AiScheduleExecutionResult> saveChartImage(
    Uint8List pngBytes,
    String fileName,
  ) async {
    savedImages.add((pngBytes, fileName));
    return const AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.added,
      succeededCount: 1,
    );
  }

  @override
  Future<AiScheduleExecutionResult> shareChartImage(
    Uint8List pngBytes,
    String fileName, {
    String? title,
    String? text,
  }) async {
    sharedImages.add((pngBytes, fileName, title));
    return const AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.openedSystemUi,
      succeededCount: 1,
    );
  }

  @override
  Future<AiScheduleExecutionResult> shareChartImages(
    List<({Uint8List bytes, String fileName})> images, {
    String? title,
    String? text,
  }) async =>
      AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.openedSystemUi,
        succeededCount: images.length,
      );

  @override
  Future<AiScheduleExecutionResult> shareTextFile(
    String content,
    String fileName, {
    String mimeType = 'text/csv',
    String? title,
  }) async {
    sharedFiles.add((content, fileName, mimeType));
    return const AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.openedSystemUi,
      succeededCount: 1,
    );
  }
}

void main() {
  test(
    'computeMonthlyCalendarStats computes logged days, streak, lowest day, delta and avg',
    () {
      final data = BodyData(
        jin: true,
        height: 168,
        goal: 65.0,
        records: [
          Measurement(
            id: 'r1',
            time: DateTime(2026, 12, 1, 7, 30),
            kg: 70.0, // 140.0 jin
            fat: 22.0,
          ),
          Measurement(
            id: 'r2',
            time: DateTime(2026, 12, 2, 7, 30),
            kg: 69.0, // 138.0 jin
            fat: 21.0,
          ),
          Measurement(
            id: 'r3',
            time: DateTime(2026, 12, 3, 7, 30),
            kg: 66.5, // 133.0 jin
          ),
          Measurement(
            id: 'r4',
            time: DateTime(2026, 12, 10, 7, 30),
            kg: 67.5, // 135.0 jin
            fat: 20.0,
          ),
          Measurement(
            id: 'other-month',
            time: DateTime(2026, 11, 20, 7, 30),
            kg: 75.0,
          ),
        ],
      );

      final stats = computeMonthlyCalendarStats(
        data: data,
        month: DateTime(2026, 12),
      );
      expect(stats.totalDaysInMonth, 31);
      expect(stats.loggedDays, 4);
      expect(stats.recordCount, 4);
      expect(stats.longestStreak, 3);
      expect(stats.lowestDay, DateTime(2026, 12, 3));
      expect(stats.lowestWeight, closeTo(133.0, 0.01));
      expect(stats.monthDelta, closeTo(-5.0, 0.01)); // 135.0 - 140.0
      expect(stats.avgWeight, closeTo(136.5, 0.01));
      expect(stats.avgFat, closeTo(21.0, 0.01));
    },
  );

  test(
    'buildBodyRecordsCsv outputs UTF-8 BOM, RFC4180 quotes, formula guard and month filter',
    () {
      final data = BodyData(
        jin: true,
        height: 170,
        records: [
          Measurement(
            id: 'm-nov',
            time: DateTime(2026, 11, 15, 8, 5),
            kg: 71.0,
            fat: 23.0,
            note: '=SUM(A1), "test"',
            extras: {'骨骼肌': '30.5 kg', '脂肪量': '25.0 斤'},
          ),
          Measurement(
            id: 'm-dec',
            time: DateTime(2026, 12, 18, 7, 40),
            kg: 66.6,
            fat: 18.8,
            dateOnly: false,
            note: '正常打卡',
          ),
        ],
      );

      final monthCsv = buildBodyRecordsCsv(
        data: data,
        month: DateTime(2026, 12),
        english: false,
      );
      expect(monthCsv.startsWith('\uFEFF'), isTrue);
      expect(monthCsv, contains('日期,时间,时段,体重 (斤),BMI,体脂率 (%),来源,备注'));
      expect(monthCsv, contains('2026-12-18,07:40,早上,133.20'));
      expect(monthCsv, isNot(contains('2026-11-15')));

      final allZhCsv = buildBodyRecordsCsv(data: data, english: false);
      expect(allZhCsv, contains('骨骼肌,脂肪量'));
      expect(allZhCsv, contains('30.5 kg,25.0 斤'));

      final allCsv = buildBodyRecordsCsv(data: data, english: true);
      expect(
        allCsv,
        contains(
          'Date,Time,Period,Weight (kg),BMI,Body Fat (%),Source,Note,Skeletal muscle,Fat mass',
        ),
      );
      expect(allCsv, contains('"\'=SUM(A1), ""test"""'));
      expect(allCsv, contains('2026-11-15,08:05,Morning,71.00'));
      expect(allCsv, contains('30.5 kg,12.5 kg'));
      expect(allCsv, contains('2026-12-18,07:40,Morning,66.60'));
      expect(allCsv, isNot(contains('斤')));
      expect(allCsv, isNot(contains('jin')));
    },
  );

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'Calendar export opens monthly poster (share & save PNG) and exports month & all CSV on 320px (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime.now();
        final firstDay = DateTime(now.year, now.month, 1, 7, 30);
        final prevMonth = DateTime(now.year, now.month - 1, 15, 8, 0);
        final data = BodyData(
          jin: true,
          height: 168,
          goal: 65.0,
          records: [
            Measurement(
              id: 'r0',
              time: prevMonth,
              kg: 72.0,
              fat: 23.0,
            ),
            Measurement(
              id: 'r1',
              time: firstDay,
              kg: 69.0,
              fat: 21.0,
            ),
            Measurement(
              id: 'r2',
              time: now,
              kg: 66.6,
              fat: 18.8,
              note: '今天状态很好',
            ),
          ],
        );
        SharedPreferences.setMockInitialValues({
          BodyStore.key: data.encode(),
        });

        final scheduler = _FakeCalendarExportScheduler();
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(brightness: Brightness.dark),
            home: Home(
              aiScheduler: scheduler,
              language:
                  locale.languageCode == 'en'
                      ? AppLanguage.en
                      : AppLanguage.zh,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open export sheet -> Monthly Calendar Poster
        await tester.tap(find.byKey(const ValueKey('calendar-export-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('calendar-export-poster')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-export-month-csv')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-export-all-csv')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('calendar-export-poster')));
        await tester.pumpAndSettle();

        expect(find.byType(PoiseCalendarPoster), findsOneWidget);
        expect(
          find.byKey(const ValueKey('calendar-poster-website-qr')),
          findsOneWidget,
        );
        expect(find.text('poise.onepeak.cn'), findsOneWidget);
        if (locale.languageCode == 'en') {
          expect(find.textContaining('kg'), findsWidgets);
          expect(find.textContaining('斤'), findsNothing);
          expect(find.textContaining('jin'), findsNothing);
        }

        // Share PNG
        await tester.tap(
          find.byKey(const ValueKey('calendar-poster-share-btn')),
        );
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.sharedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.sharedImages.length, 1);
        expect(scheduler.sharedImages.first.$2, startsWith('poise_calendar_'));
        expect(scheduler.sharedImages.first.$2, endsWith('.png'));
        expect(
          scheduler.sharedImages.first.$1.sublist(0, 4),
          [0x89, 0x50, 0x4E, 0x47],
        );

        // Save PNG
        await tester.tap(
          find.byKey(const ValueKey('calendar-poster-save-btn')),
        );
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.savedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.savedImages.length, 1);
        expect(
          scheduler.savedImages.first.$1.sublist(0, 4),
          [0x89, 0x50, 0x4E, 0x47],
        );

        // Clear snackbars
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // 2. Export Current Month CSV
        await tester.tap(find.byKey(const ValueKey('calendar-export-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('calendar-export-month-csv')),
        );
        await tester.pumpAndSettle();

        expect(scheduler.sharedFiles.length, 1);
        expect(scheduler.sharedFiles.first.$2, endsWith('.csv'));
        expect(scheduler.sharedFiles.first.$3, 'text/csv');
        expect(scheduler.sharedFiles.first.$1, startsWith('\uFEFF'));
        expect(
          scheduler.sharedFiles.first.$1,
          contains(locale.languageCode == 'en' ? '66.60' : '133.20'),
        );

        // 3. Export All CSV
        await tester.tap(find.byKey(const ValueKey('calendar-export-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('calendar-export-all-csv')),
        );
        await tester.pumpAndSettle();

        expect(scheduler.sharedFiles.length, 2);
        expect(scheduler.sharedFiles.last.$2, startsWith('poise_all_records_'));
        expect(
          scheduler.sharedFiles.last.$1,
          contains(locale.languageCode == 'en' ? '72.00' : '144.00'),
        );

        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
      },
    );
  }

  for (final locale in const [Locale('zh'), Locale('en')]) {
    for (final dark in const [false, true]) {
      for (final calorieMode in const [false, true]) {
        testWidgets(
          'PoiseCalendarPoster renders cleanly (${locale.languageCode}, dark=$dark, calorie=$calorieMode) at 320px',
          (tester) async {
            await tester.binding.setSurfaceSize(const Size(320, 844));
            addTearDown(() => tester.binding.setSurfaceSize(null));

            final data = BodyData(
              jin: true,
              height: 168,
              goal: 65.0,
              records: [
                Measurement(
                  id: 'p1',
                  time: DateTime(2026, 12, 2, 7, 30),
                  kg: 69.5,
                  fat: 22.4,
                ),
                Measurement(
                  id: 'p2',
                  time: DateTime(2026, 12, 9, 7, 30),
                  kg: 68.1,
                  fat: 21.8,
                ),
                Measurement(
                  id: 'p3',
                  time: DateTime(2026, 12, 18, 7, 30),
                  kg: 67.2,
                  fat: 21.1,
                ),
                Measurement(
                  id: 'p4',
                  time: DateTime(2026, 12, 24, 7, 30),
                  kg: 67.6,
                  fat: 21.3,
                ),
              ],
            );
            final foodStats = FoodPeriodStats(
              daily: [
                FoodDailyPoint(
                  date: DateTime(2026, 12, 2),
                  kcal: 1750,
                  protein: 112,
                  carbs: 170,
                  fat: 58,
                  status: NutrientStatus.ideal,
                ),
                FoodDailyPoint(
                  date: DateTime(2026, 12, 9),
                  kcal: 2150,
                  protein: 96,
                  carbs: 230,
                  fat: 74,
                  status: NutrientStatus.high,
                ),
                FoodDailyPoint(
                  date: DateTime(2026, 12, 18),
                  kcal: 2680,
                  protein: 88,
                  carbs: 290,
                  fat: 98,
                  status: NutrientStatus.severeHigh,
                ),
              ],
              loggedDays: 3,
              totalDays: 31,
              avgKcal: 2193,
              avgProtein: 99,
              idealDays: 1,
              targetHitPercent: 33,
            );
            const target = NutrientBand(1650, 1950);
            final stats = computeMonthlyCalendarStats(
              data: data,
              month: DateTime(2026, 12),
              english: locale.languageCode == 'en',
            );

            await tester.pumpWidget(
              MaterialApp(
                locale: locale,
                supportedLocales: const [Locale('zh'), Locale('en')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                theme: appleTheme(
                  brightness: dark ? Brightness.dark : Brightness.light,
                ),
                home: Scaffold(
                  body: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: PoiseCalendarPoster(
                        data: data,
                        stats: stats,
                        dark: dark,
                        foodStats: foodStats,
                        calorieTarget: target,
                        calorieMode: calorieMode,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              find.byKey(const ValueKey('calendar-poster-website-qr')),
              findsOneWidget,
            );
            expect(find.text('poise.onepeak.cn'), findsOneWidget);

            if (locale.languageCode == 'en') {
              final zhRe = RegExp(r'[\u4e00-\u9fff]');
              final textWidgets = tester.widgetList<Text>(find.byType(Text));
              for (final tw in textWidgets) {
                final str = tw.data ?? tw.textSpan?.toPlainText() ?? '';
                expect(
                  zhRe.hasMatch(str),
                  isFalse,
                  reason: 'Unexpected Chinese text in en poster: "$str"',
                );
              }
            }

            final err = tester.takeException();
            expect(
              err,
              isNull,
              reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
            );
          },
        );
      }
    }
  }
}
