import 'dart:convert';
import 'dart:typed_data';
import 'package:bodylog/ai_actions.dart';
import 'package:bodylog/ai_chart.dart';
import 'package:bodylog/ai_chat_page.dart';
import 'package:bodylog/ai_scheduler.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/design.dart';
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

class _FakeChartScheduler implements AiScheduler {
  final List<(Uint8List bytes, String fileName)> savedImages = [];
  final List<(Uint8List bytes, String fileName, String? title)> sharedImages = [];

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
  }) async =>
      const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.openedSystemUi,
        succeededCount: 1,
      );
}

void main() {
  test(
    'parseAiMessageContent parses poise-charts + poise-actions and hides partial streaming fence',
    () {
      const reply = '''
### 年度体成分趋势分析
一年内你的体重稳步下降，体脂率同步降低。

```poise-charts
{
  "charts": [
    {
      "type": "line",
      "title": "年度体重变化曲线",
      "metric": "weight",
      "rangeDays": 365,
      "showGoal": true
    },
    {
      "type": "dual_line",
      "title": "体重与体脂联动",
      "metric": "体重",
      "secondaryMetric": "体脂率",
      "rangeDays": 365
    },
    {
      "type": "monthly_bar",
      "title": "月均体重对比",
      "metric": "weight",
      "rangeDays": 0
    }
  ]
}
```

```poise-actions
{
  "actions": [
    {"type": "alarm", "title": "晨起称重", "time": "07:00", "repeatDays": [1,2,3,4,5,6,7]}
  ]
}
```
''';

      final parsed = parseAiMessageContent(reply);
      expect(parsed.visibleText, contains('年度体成分趋势分析'));
      expect(parsed.visibleText, isNot(contains('poise-charts')));
      expect(parsed.visibleText, isNot(contains('poise-actions')));
      expect(parsed.charts.length, 3);
      expect(parsed.charts[0].type, AiChartType.line);
      expect(parsed.charts[0].metric, 'weight');
      expect(parsed.charts[0].rangeDays, 365);
      expect(parsed.charts[1].type, AiChartType.dualLine);
      expect(parsed.charts[1].metric, 'weight');
      expect(parsed.charts[1].secondaryMetric, 'fat');
      expect(parsed.charts[2].type, AiChartType.monthlyBar);
      expect(parsed.charts[2].rangeDays, 0);
      expect(parsed.actions.length, 1);

      const partialChart = '这就帮你画出来：\n\n```poise-charts\n{"charts":[{"type":"line"';
      final streaming = parseAiMessageContent(partialChart, isStreaming: true);
      expect(streaming.visibleText, '这就帮你画出来：');
      expect(streaming.hasPendingChartsBlock, isTrue);
      expect(streaming.charts, isEmpty);
    },
  );

  test(
    'resolveChartSeries computes exact local points, jin unit, extra metrics and monthly averages',
    () {
      final now = DateTime(2026, 12, 18, 9, 0);
      final data = BodyData(
        jin: true,
        goal: 65.0,
        records: [
          Measurement(
            id: 'r1',
            time: DateTime(2026, 10, 5, 8, 0),
            kg: 72.0,
            fat: 23.0,
            extras: {'骨骼肌': '30.5 kg'},
          ),
          Measurement(
            id: 'r2',
            time: DateTime(2026, 10, 20, 8, 0),
            kg: 70.0,
            fat: 22.0,
            extras: {'骨骼肌': '30.8 kg'},
          ),
          Measurement(
            id: 'r3',
            time: DateTime(2026, 11, 15, 8, 0),
            kg: 68.0,
            fat: 20.5,
            extras: {'骨骼肌': '31.0 kg'},
          ),
          Measurement(
            id: 'r4',
            time: DateTime(2026, 12, 17, 8, 0),
            kg: 66.6,
            fat: 18.8,
            extras: {'骨骼肌': '31.2 kg'},
          ),
        ],
      );

      final weightSpec = const AiChartSpec(
        id: 'c0',
        type: AiChartType.monthlyBar,
        title: 'Weight',
        metric: 'weight',
        rangeDays: 365,
      );
      final wSeries = resolveChartSeries(
        data: data,
        spec: weightSpec,
        metricKey: weightSpec.metric,
        fallbackRangeDays: 30,
        english: false,
        now: now,
      );
      expect(wSeries.unit, '斤');
      expect(wSeries.points.length, 4);
      expect(wSeries.first, closeTo(144.0, 0.01));
      expect(wSeries.latest, closeTo(133.2, 0.01));
      expect(wSeries.delta, closeTo(-10.8, 0.01));
      expect(wSeries.monthlyAverages.length, 3);
      expect(wSeries.monthlyAverages[0].fullLabel, '2026-10');
      expect(wSeries.monthlyAverages[0].avg, closeTo(142.0, 0.01));
      expect(wSeries.monthlyAverages[0].count, 2);
      expect(wSeries.monthlyAverages[2].fullLabel, '2026-12');
      expect(wSeries.monthlyAverages[2].avg, closeTo(133.2, 0.01));

      final extraSpec = const AiChartSpec(
        id: 'c1',
        type: AiChartType.line,
        title: '骨骼肌',
        metric: '骨骼肌',
        rangeDays: 0,
      );
      final extraSeries = resolveChartSeries(
        data: data,
        spec: extraSpec,
        metricKey: extraSpec.metric,
        fallbackRangeDays: 30,
        english: false,
        now: now,
      );
      expect(extraSeries.points.length, 4);
      expect(extraSeries.unit, '斤');
      expect(extraSeries.first, closeTo(61.0, 0.01));
      expect(extraSeries.latest, closeTo(62.4, 0.01));

      final ctx = buildBodyChatContext(
        data: data,
        rangeDays: 365,
        english: false,
        now: now,
      );
      expect(ctx.systemInstruction, contains('poise-charts'));
      expect(ctx.systemInstruction, contains('骨骼肌'));

      final enWeight = resolveChartSeries(
        data: data,
        spec: weightSpec,
        metricKey: weightSpec.metric,
        fallbackRangeDays: 30,
        english: true,
        now: now,
      );
      expect(enWeight.label, 'Weight');
      expect(enWeight.unit, 'kg');
      expect(enWeight.first, closeTo(72.0, 0.01));
      expect(enWeight.latest, closeTo(66.6, 0.01));

      final enExtra = resolveChartSeries(
        data: data,
        spec: extraSpec,
        metricKey: extraSpec.metric,
        fallbackRangeDays: 30,
        english: true,
        now: now,
      );
      expect(enExtra.label, 'Skeletal muscle');
      expect(enExtra.unit, 'kg');
      expect(enExtra.first, closeTo(30.5, 0.01));
      expect(enExtra.latest, closeTo(31.2, 0.01));
    },
  );

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'AiChatPage renders line, dual_line, and monthly_bar charts and saves PNG on 320px (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});

        const reply = '''
### 过去三个月体重与体脂趋势
以下图表直接基于你本地记录绘制：

```poise-charts
{
  "charts": [
    {"type": "line", "title": "体重趋势曲线", "metric": "weight", "rangeDays": 90, "showGoal": true},
    {"type": "dual_line", "title": "体重与体脂率对比", "metric": "weight", "secondaryMetric": "fat", "rangeDays": 90},
    {"type": "monthly_bar", "title": "月均体重柱状图", "metric": "weight", "rangeDays": 90}
  ]
}
```
''';

        final vault = _FakeKeyVault(
          jsonEncode({
            'keys': {'gemini': 'AQ.test-chart-key'},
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
        final scheduler = _FakeChartScheduler();
        final now = DateTime.now();
        final data = BodyData(
          jin: true,
          goal: 65.0,
          records: [
            Measurement(
              id: 'r1',
              time: now.subtract(const Duration(days: 60)),
              kg: 72.0,
              fat: 23.0,
            ),
            Measurement(
              id: 'r2',
              time: now.subtract(const Duration(days: 30)),
              kg: 69.5,
              fat: 21.0,
            ),
            Measurement(
              id: 'r3',
              time: now.subtract(const Duration(days: 1)),
              kg: 66.6,
              fat: 18.8,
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
              initialRange: 90,
              service: service,
              scheduler: scheduler,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-starter-0')));
        await tester.pumpAndSettle();

        expect(find.textContaining('poise-charts'), findsNothing);
        expect(find.byKey(const ValueKey('ai-chart-card-chart-0')), findsOneWidget);
        expect(find.byType(PoiseTrendCanvas), findsOneWidget);

        final dualCard = find.byKey(const ValueKey('ai-chart-card-chart-1'));
        await tester.scrollUntilVisible(
          dualCard,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byType(PoiseDualTrackCanvas), findsOneWidget);

        final barCard = find.byKey(const ValueKey('ai-chart-card-chart-2'));
        await tester.scrollUntilVisible(
          barCard,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(barCard, findsOneWidget);
        expect(find.byType(PoiseMonthlyBarCanvas), findsOneWidget);

        final saveBtn = find.byKey(const ValueKey('ai-chart-save-chart-2'));
        await tester.scrollUntilVisible(
          saveBtn,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        // 3:4 Share Poster preview modal opens cleanly on 320px
        expect(find.byType(PoiseSharePoster), findsOneWidget);
        final posterShareBtn = find.byKey(const ValueKey('ai-poster-share-btn'));
        final posterConfirmBtn = find.byKey(
          const ValueKey('ai-poster-save-confirm'),
        );
        expect(posterShareBtn, findsOneWidget);
        expect(posterConfirmBtn, findsOneWidget);

        await tester.tap(posterShareBtn);
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.sharedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.sharedImages.length, 1);
        final shared = scheduler.sharedImages.first;
        expect(shared.$2, endsWith('.png'));
        expect(shared.$1.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        // Modal remains open after direct sharing so user can also save.
        expect(find.byType(PoiseSharePoster), findsOneWidget);

        await tester.tap(posterConfirmBtn);
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 80 && scheduler.savedImages.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pumpAndSettle();

        expect(scheduler.savedImages.length, 1);
        final saved = scheduler.savedImages.first;
        expect(saved.$2, endsWith('.png'));
        // Valid PNG signature: 89 50 4E 47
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
}
