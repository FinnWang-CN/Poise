import 'dart:convert';
import 'dart:typed_data';
import 'package:bodylog/ai_actions.dart';
import 'package:bodylog/ai_chart.dart';
import 'package:bodylog/ai_chat_page.dart';
import 'package:bodylog/ai_scheduler.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/annual_report.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/main.dart' show Home, activeAnnualPromoYear;
import 'package:bodylog/model.dart';
import 'package:bodylog/poise_charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKeyVault implements AiKeyVault {
  String? value;
  _FakeKeyVault([this.value]);
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class _FakeAnnualScheduler implements AiScheduler {
  final List<(Uint8List bytes, String fileName)> savedImages = [];
  final List<(Uint8List bytes, String fileName, String? title)> sharedImages = [];
  final List<List<(Uint8List bytes, String fileName, String? title)>>
  sharedImageBatches = [];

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
  }) async {
    sharedImageBatches.add([
      for (final item in images) (item.bytes, item.fileName, title),
    ]);
    return AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.openedSystemUi,
      succeededCount: images.length,
    );
  }

  @override
  Future<AiScheduleExecutionResult> shareTextFile(
    String content,
    String fileName, {
    String mimeType = 'text/csv',
    String? title,
  }) async =>
      const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.openedSystemUi,
        succeededCount: 1,
      );
}

void main() {
  test(
    'computeAnnualReportStats computes streak, time slot, rice equivalence, BMI tiers and extras',
    () {
      final now = DateTime(2026, 12, 18, 9, 0);
      final data = BodyData(
        jin: true,
        height: 168,
        goal: 65.0,
        records: [
          Measurement(
            id: 'a1',
            time: DateTime(2026, 5, 1, 7, 15),
            kg: 106.1, // 212.2 jin, BMI ~37.6
            fat: 34.5,
            extras: {'脂肪量': '36.6 kg', '内脏脂肪': '19.0'},
          ),
          Measurement(
            id: 'a2',
            time: DateTime(2026, 5, 2, 7, 30),
            kg: 105.0,
            fat: 34.0,
            extras: {'脂肪量': '35.7 kg', '内脏脂肪': '18.5'},
          ),
          Measurement(
            id: 'a3',
            time: DateTime(2026, 5, 3, 7, 45),
            kg: 104.2,
            fat: 33.5,
            extras: {'脂肪量': '34.9 kg', '内脏脂肪': '18.0'},
          ),
          Measurement(
            id: 'a4',
            time: DateTime(2026, 9, 15, 8, 10),
            kg: 80.0,
            fat: 25.0,
            extras: {'脂肪量': '20.0 kg', '内脏脂肪': '10.0'},
          ),
          Measurement(
            id: 'a5',
            time: DateTime(2026, 12, 17, 7, 20),
            kg: 66.6, // 133.2 jin, BMI ~23.6
            fat: 18.8,
            extras: {'脂肪量': '12.5 kg', '内脏脂肪': '5.0'},
          ),
        ],
      );

      expect(availableAnnualYears(data), [2026]);
      final stats = computeAnnualReportStats(
        data: data,
        year: 2026,
        english: false,
        now: now,
      );

      expect(stats.totalLoggedDays, 5);
      expect(stats.longestStreak, 3);
      expect(stats.favoriteSlotLabel, '清晨 05–10点');
      expect(stats.favoriteSlotPercent, 100);
      expect(stats.earliestTimeLabel, '07:15');
      expect(stats.weightDelta, closeTo(-79.0, 0.1));
      expect(stats.funEquivalence, contains('7.9 袋 10 斤大米'));
      expect(stats.bmiStagesImproved, 2); // Obese (3) -> Healthy (1)
      expect(stats.extraHighlights.map((e) => e.label), ['脂肪量', '内脏脂肪']);
      expect(stats.personaTitle, '长期主义破壁者');
    },
  );

  test('computeAnnualReportStats handles sparse single-record data safely', () {
    final now = DateTime(2026, 12, 18, 9, 0);
    final data = BodyData(
      records: [
        Measurement(
          id: 's1',
          time: DateTime(2026, 12, 17),
          dateOnly: true,
          kg: 68.0,
        ),
      ],
    );
    final stats = computeAnnualReportStats(
      data: data,
      year: 2026,
      english: true,
      now: now,
    );
    expect(stats.totalLoggedDays, 1);
    expect(stats.longestStreak, 1);
    expect(stats.weightDelta, isNull);
    expect(stats.favoriteSlotLabel, isNull);
    expect(stats.extraHighlights, isEmpty);
  });

  test(
    'computeAnnualReportStats unifies kg and eliminates Chinese labels in English mode',
    () {
      final han = RegExp(r'[\u4e00-\u9fff]');
      final now = DateTime(2026, 12, 18, 9, 0);
      final data = BodyData(
        jin: true,
        height: 168,
        goal: 65.0,
        records: [
          Measurement(
            id: 'e1',
            time: DateTime(2026, 4, 15, 7, 15),
            kg: 106.1,
            fat: 34.5,
            extras: {'脂肪量': '36.6 kg', '肌肉率': '62.0%', '肌肉量': '130.0 斤'},
          ),
          Measurement(
            id: 'e2',
            time: DateTime(2026, 5, 20, 7, 30),
            kg: 87.7,
            fat: 27.0,
            extras: {'脂肪量': '23.7 kg', '肌肉率': '69.0%', '肌肉量': '110.0 斤'},
          ),
          Measurement(
            id: 'e3',
            time: DateTime(2026, 12, 17, 7, 20),
            kg: 66.6,
            fat: 18.8,
            extras: {'脂肪量': '12.5 kg', '肌肉率': '77.6%', '肌肉量': '103.4 斤'},
          ),
        ],
      );

      final stats = computeAnnualReportStats(
        data: data,
        year: 2026,
        english: true,
        now: now,
      );

      expect(stats.weightUnit, 'kg');
      expect(stats.weightFirst, closeTo(106.1, 0.01));
      expect(stats.weightLatest, closeTo(66.6, 0.01));
      expect(stats.weightDelta, closeTo(-39.5, 0.1));
      expect(stats.goalDisplay, closeTo(65.0, 0.01));
      expect(stats.bestMonthSummary, endsWith('kg'));
      expect(stats.funEquivalence, 'About 7.9 5kg rice bags lighter');
      expect(stats.extraHighlights.map((e) => e.label).toList(), [
        'Fat mass',
        'Muscle %',
        'Muscle mass',
      ]);
      expect(stats.extraHighlights.map((e) => e.unit).toList(), [
        'kg',
        '%',
        'kg',
      ]);
      expect(stats.extraHighlights[2].latest, closeTo(51.7, 0.1));

      for (final text in [
        stats.weightUnit,
        stats.bestMonthLabel ?? '',
        stats.bestMonthSummary ?? '',
        stats.funEquivalence ?? '',
        stats.favoriteSlotLabel ?? '',
        stats.bmiStartStage ?? '',
        stats.bmiLatestStage ?? '',
        stats.personaTitle,
        stats.personaBadge,
        stats.defaultReflection,
        for (final ex in stats.extraHighlights) ...[ex.label, ex.unit],
      ]) {
        expect(han.hasMatch(text), isFalse, reason: 'Unexpected Han in "$text"');
        expect(text.toLowerCase(), isNot(contains('jin')));
      }
    },
  );

  test('parseChartsJson parses annual_summary with year and reflection', () {
    const raw = '''
{"charts":[{"type":"annual_summary","title":"2026 年度身体总结","year":2026,"reflection":"稳步前行的一年。"}]}
''';
    final parsed = parseChartsJson(raw);
    expect(parsed.length, 1);
    expect(parsed.first.type, AiChartType.annualSummary);
    expect(parsed.first.year, 2026);
    expect(parsed.first.reflection, '稳步前行的一年。');
  });

  test('poiseWebsiteQrImage generates ISO/IEC 18004 matrix for website URL', () {
    final n = poiseWebsiteQrImage.moduleCount;
    expect(n, 25);

    void expectFinderAt(int top, int left) {
      for (var r = 0; r < 7; r++) {
        for (var c = 0; c < 7; c++) {
          final isOuterBorder = r == 0 || r == 6 || c == 0 || c == 6;
          final isInnerSquare = r >= 2 && r <= 4 && c >= 2 && c <= 4;
          expect(
            poiseWebsiteQrImage.isDark(top + r, left + c),
            isOuterBorder || isInnerSquare,
            reason: 'Finder mismatch at (${top + r}, ${left + c})',
          );
        }
      }
    }

    expectFinderAt(0, 0);
    expectFinderAt(0, n - 7);
    expectFinderAt(n - 7, 0);

    for (var i = 8; i <= n - 9; i++) {
      expect(poiseWebsiteQrImage.isDark(6, i), i.isEven);
      expect(poiseWebsiteQrImage.isDark(i, 6), i.isEven);
    }

    expect(poiseWebsiteQrImage.isDark(n - 8, 8), isTrue);
  });

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'AiChatPage opens annual long poster, switches to obsidianGold and exports PNG on 320px (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});

        const reply = '''
已为你准备好 2026 年度身体总结海报，点击下方按钮即可查看完整长图并保存。

```poise-charts
{"charts":[{"type":"annual_summary","title":"2026 年度身体总结","year":2026,"reflection":"这一年每一步都算数。"}]}
```
''';

        final vault = _FakeKeyVault(
          jsonEncode({
            'keys': {'gemini': 'AQ.test-annual-key'},
          }),
        );
        final client = MockClient((_) async {
          final sse =
              'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': reply}]}}]})}\n\n';
          return http.Response(
            sse,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        });
        final service = GeminiBodyService(client: client, vault: vault);
        final scheduler = _FakeAnnualScheduler();
        final data = BodyData(
          jin: true,
          goal: 65.0,
          records: [
            Measurement(
              id: 'r1',
              time: DateTime(2026, 4, 15, 7, 30),
              kg: 90.0,
              fat: 28.5,
              extras: {'脂肪量': '25.6 kg'},
            ),
            Measurement(
              id: 'r2',
              time: DateTime(2026, 8, 20, 7, 45),
              kg: 76.0,
              fat: 22.0,
              extras: {'脂肪量': '16.7 kg'},
            ),
            Measurement(
              id: 'r3',
              time: DateTime(2026, 12, 17, 7, 25),
              kg: 66.6,
              fat: 18.8,
              extras: {'脂肪量': '12.5 kg'},
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(brightness: Brightness.dark),
            home: AiChatPage(
              data: data,
              initialRange: 365,
              service: service,
              scheduler: scheduler,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-starter-0')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('ai-chart-card-chart-0')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ai-chart-save-chart-0')));
        await tester.pumpAndSettle();

        expect(find.byType(PoiseAnnualLongPoster), findsOneWidget);
        expect(
          find.byKey(const ValueKey('annual-poster-website-qr')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('annual-theme-obsidianGold')));
        await tester.pumpAndSettle();

        final shareBtn = find.byKey(const ValueKey('annual-poster-share-btn'));
        final saveBtn = find.byKey(const ValueKey('annual-poster-save-btn'));
        expect(shareBtn, findsOneWidget);
        expect(saveBtn, findsOneWidget);

        await tester.tap(shareBtn);
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.sharedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.sharedImages.length, 1);
        final shared = scheduler.sharedImages.first;
        expect(shared.$2, startsWith('poise_annual_2026_'));
        expect(shared.$2, endsWith('.png'));
        expect(shared.$1.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        // Modal remains open after direct sharing so user can also save.
        expect(find.byType(PoiseAnnualLongPoster), findsOneWidget);

        await tester.tap(saveBtn);
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.savedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.savedImages.length, 1);
        final saved = scheduler.savedImages.first;
        expect(saved.$2, startsWith('poise_annual_2026_'));
        expect(saved.$2, endsWith('.png'));
        expect(saved.$1.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
      },
    );
  }

  test(
    'annualDeckSlides builds 6 chapters for rich data and omits empty composition',
    () {
      final richData = BodyData(
        jin: true,
        height: 170,
        goal: 65.0,
        records: [
          Measurement(
            id: 'r1',
            time: DateTime(2026, 2, 10, 7, 15),
            kg: 82.0,
            fat: 26.0,
            extras: {'肌肉量': '31.0 kg', '水分': '52.0 %'},
          ),
          Measurement(
            id: 'r2',
            time: DateTime(2026, 11, 20, 7, 25),
            kg: 68.0,
            fat: 19.2,
            extras: {'肌肉量': '33.5 kg', '水分': '56.4 %'},
          ),
        ],
      );
      final richStatsEn = computeAnnualReportStats(
        data: richData,
        year: 2026,
        english: true,
      );
      expect(richStatsEn.weightUnit, 'kg');
      expect(
        annualDeckSlides(richStatsEn),
        const [
          AnnualDeckSlideKind.cover,
          AnnualDeckSlideKind.weightJourney,
          AnnualDeckSlideKind.rhythmHeatmap,
          AnnualDeckSlideKind.bodyComposition,
          AnnualDeckSlideKind.weighInHabits,
          AnnualDeckSlideKind.closingMedal,
        ],
      );

      final sparseData = BodyData(
        jin: false,
        height: 0,
        goal: 60.0,
        records: [
          Measurement(id: 's1', time: DateTime(2026, 3, 1, 8, 0), kg: 64.0),
          Measurement(id: 's2', time: DateTime(2026, 9, 1, 8, 0), kg: 61.5),
        ],
      );
      final emptyYearStats = computeAnnualReportStats(
        data: sparseData,
        year: 2025,
        english: false,
      );
      expect(
        annualDeckSlides(emptyYearStats),
        const [
          AnnualDeckSlideKind.cover,
          AnnualDeckSlideKind.closingMedal,
        ],
      );

      final weightOnlyStats = AnnualReportStats(
        year: 2026,
        windowStart: richStatsEn.windowStart,
        windowEnd: richStatsEn.windowEnd,
        firstRecordDate: richStatsEn.firstRecordDate,
        lastRecordDate: richStatsEn.lastRecordDate,
        weightPoints: richStatsEn.weightPoints,
        fatPoints: const [],
        bmiPoints: const [],
        monthlyBars: richStatsEn.monthlyBars,
        totalLoggedDays: 12,
        spanDays: 90,
        longestStreak: 4,
        recordedDayCounts: richStatsEn.recordedDayCounts,
        favoriteSlotLabel: 'Morning',
        favoriteSlotPercent: 80,
        timeSlotCounts: const [10, 2, 0, 0],
        earliestTimeLabel: '07:20',
        bestMonthLabel: 'Nov',
        bestMonthSummary: '2 logs',
        weightFirst: 82.0,
        weightLatest: 68.0,
        weightLowest: 68.0,
        weightDelta: -14.0,
        goalDisplay: 65.0,
        weightUnit: 'kg',
        funEquivalence: 'About 2.8 rice bags',
        fatFirst: null,
        fatLatest: null,
        fatDelta: null,
        bmiStart: null,
        bmiLatest: null,
        bmiStartStage: null,
        bmiLatestStage: null,
        bmiStagesImproved: 0,
        extraHighlights: const [],
        personaTitle: 'Steady',
        personaBadge: 'STEADY',
        defaultReflection: 'Keep going.',
      );
      expect(
        annualDeckSlides(weightOnlyStats),
        const [
          AnnualDeckSlideKind.cover,
          AnnualDeckSlideKind.weightJourney,
          AnnualDeckSlideKind.rhythmHeatmap,
          AnnualDeckSlideKind.weighInHabits,
          AnnualDeckSlideKind.closingMedal,
        ],
      );
    },
  );

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'AiChatPage annual 3:4 deck flow (${locale.languageCode}) pages, saves single & batch, and shares batch on 320px',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1.0;
        SharedPreferences.setMockInitialValues({});

        const reply = '''
已为你准备好 2026 年度身体总结，支持长海报和短图套卡。

```poise-charts
{"charts":[{"type":"annual_summary","title":"2026 年度身体总结","year":2026,"reflection":"Calm consistency beats short bursts every time."}]}
```
''';

        final vault = _FakeKeyVault(
          jsonEncode({
            'keys': {'gemini': 'AQ.test-annual-deck-key'},
          }),
        );
        final client = MockClient((_) async {
          final sse =
              'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': reply}]}}]})}\n\n';
          return http.Response(
            sse,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        });
        final service = GeminiBodyService(client: client, vault: vault);
        final scheduler = _FakeAnnualScheduler();
        final data = BodyData(
          jin: true,
          height: 168,
          goal: 65.0,
          records: [
            Measurement(
              id: 'r1',
              time: DateTime(2026, 4, 15, 7, 30),
              kg: 90.0,
              fat: 28.5,
              extras: {'脂肪量': '25.6 kg'},
            ),
            Measurement(
              id: 'r2',
              time: DateTime(2026, 8, 20, 7, 45),
              kg: 76.0,
              fat: 22.0,
              extras: {'脂肪量': '16.7 kg'},
            ),
            Measurement(
              id: 'r3',
              time: DateTime(2026, 12, 17, 7, 25),
              kg: 66.6,
              fat: 18.8,
              extras: {'脂肪量': '12.5 kg'},
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(brightness: Brightness.dark),
            home: AiChatPage(
              data: data,
              initialRange: 365,
              service: service,
              scheduler: scheduler,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-starter-0')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-chart-save-chart-0')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('annual-format-deck')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('annual-deck-pageview')),
          findsOneWidget,
        );
        expect(find.text('1/6'), findsOneWidget);

        // Page through slides 1..6 and verify localization + closing QR.
        for (var idx = 0; idx < 6; idx++) {
          expect(find.text('${idx + 1}/6'), findsOneWidget);
          if (locale == const Locale('en')) {
            final han = RegExp(r'[\u4e00-\u9fff]');
            final cardTexts = tester.widgetList<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('annual-deck-pageview')),
                matching: find.byType(Text),
              ),
            );
            for (final t in cardTexts) {
              expect(
                han.hasMatch(t.data ?? ''),
                isFalse,
                reason: 'Unexpected Han text in EN card ${idx + 1}: ${t.data}',
              );
            }
          }
          if (idx == 5) {
            expect(
              find.byKey(const ValueKey('annual-poster-website-qr')),
              findsOneWidget,
            );
          } else {
            await tester.tap(find.byKey(const ValueKey('annual-deck-next-btn')));
            await tester.pumpAndSettle();
          }
        }

        // Batch share all 6 cards (keeps modal open).
        await tester.tap(find.byKey(const ValueKey('annual-poster-share-btn')));
        for (
          var i = 0;
          i < 120 && scheduler.sharedImageBatches.isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
        await tester.pumpAndSettle();

        expect(scheduler.sharedImageBatches.length, 1);
        final batch = scheduler.sharedImageBatches.first;
        expect(batch.length, 6);
        for (var i = 0; i < batch.length; i++) {
          expect(batch[i].$2, contains('card0${i + 1}_'));
          expect(batch[i].$1.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        }

        // Batch save all 6 cards (saves 6 PNGs and closes modal).
        await tester.tap(find.byKey(const ValueKey('annual-poster-save-btn')));
        for (var i = 0; i < 120 && scheduler.savedImages.length < 6; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
        await tester.pumpAndSettle();
        expect(scheduler.savedImages.length, 6);

        // Reopen modal, switch to deck, and save single card (#1).
        await tester.tap(find.byKey(const ValueKey('ai-chart-save-chart-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('annual-format-deck')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('annual-deck-save-single-btn')),
        );
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.savedImages.length < 7; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();
        expect(scheduler.savedImages.length, 7);
        expect(scheduler.savedImages.last.$2, contains('card01_'));
        expect(
          scheduler.savedImages.last.$1.sublist(0, 4),
          [0x89, 0x50, 0x4E, 0x47],
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
      },
    );
  }

  test('activeAnnualPromoYear only activates during Dec 15 - Jan 15', () {
    expect(activeAnnualPromoYear(DateTime(2026, 12, 14)), isNull);
    expect(activeAnnualPromoYear(DateTime(2026, 12, 15)), 2026);
    expect(activeAnnualPromoYear(DateTime(2026, 12, 30)), 2026);
    expect(activeAnnualPromoYear(DateTime(2027, 1, 1)), 2026);
    expect(activeAnnualPromoYear(DateTime(2027, 1, 15)), 2026);
    expect(activeAnnualPromoYear(DateTime(2027, 1, 16)), isNull);
  });

  testWidgets(
    'Home shows year-end annual report banner, opens deck story, and persists dismiss',
    (tester) async {
      final now = DateTime.now();
      final expectedPromoYear = activeAnnualPromoYear(now);
      if (expectedPromoYear == null) {
        return;
      }
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appleTheme(brightness: Brightness.dark),
          home: const Home(autoLoadDemo: true),
        ),
      );
      await tester.pumpAndSettle();

      final banner = find.byKey(const ValueKey('home-annual-report-banner'));
      expect(banner, findsOneWidget);
      expect(find.text('$expectedPromoYear 年度身体报告已生成'), findsOneWidget);

      await tester.tap(banner);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('annual-deck-pageview')),
        findsOneWidget,
      );
      expect(find.text('1/6'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('annual-story-close-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('home-annual-report-dismiss')));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getInt('poise.annual_promo_dismissed_year'),
        expectedPromoYear,
      );
    },
  );

  test(
    'computeAnnualReportStats attaches YoY comparison when prior year exists',
    () {
      final data = BodyData(
        jin: false,
        height: 175,
        goal: 68.0,
        records: [
          Measurement(id: 'p1', time: DateTime(2025, 3, 1, 8, 0), kg: 78.0),
          Measurement(id: 'p2', time: DateTime(2025, 12, 20, 8, 0), kg: 75.0),
          Measurement(id: 'c1', time: DateTime(2026, 2, 1, 8, 0), kg: 74.5),
          Measurement(id: 'c2', time: DateTime(2026, 12, 20, 8, 0), kg: 70.0),
        ],
      );
      final stats2026 = computeAnnualReportStats(
        data: data,
        year: 2026,
        english: false,
        now: DateTime(2026, 12, 30),
      );
      expect(stats2026.yoy, isNotNull);
      expect(stats2026.yoy!.prevYear, 2025);
      expect(stats2026.yoy!.currYear, 2026);
      expect(stats2026.yoy!.prevLoggedDays, 2);
      expect(stats2026.yoy!.currLoggedDays, 2);
      expect(
        annualDeckSlides(stats2026),
        contains(AnnualDeckSlideKind.yoyComparison),
      );
    },
  );

  testWidgets('Home annual report privacy toggle hides absolute weight', (
    tester,
  ) async {
    final now = DateTime.now();
    if (activeAnnualPromoYear(now) == null) return;
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: appleTheme(brightness: Brightness.dark),
        home: const Home(autoLoadDemo: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-annual-report-banner')));
    await tester.pumpAndSettle();

    expect(find.text('已隐藏真实体重'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('annual-privacy-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('已隐藏真实体重'), findsWidgets);
  });
}
