import 'dart:convert';
import 'package:bodylog/ai_analysis_page.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/language.dart';
import 'package:bodylog/main.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAiKeyVault implements AiKeyVault {
  String? value;
  FakeAiKeyVault([this.value]);

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String v) async {
    value = v;
  }

  @override
  Future<void> delete() async {
    value = null;
  }
}

void main() {
  test(
    'buildBodyAnalysisPrompt formats stats, extra metrics, jin unit and downsamples >60 days',
    () {
      final anchor = DateTime(2026, 12, 17, 8, 0);
      final records = List.generate(
        80,
        (i) => Measurement(
          id: 'r-$i',
          time: DateTime(2026, 9, 28, 7, 30).add(Duration(days: i)),
          kg: 72.0 - i * 0.05,
          fat: 23.0 - i * 0.03,
          note: i == 79 ? '晨起空腹' : '',
          extras: i == 79 ? const {'肌肉率': '42.5%', '基础代谢率': '1620 kcal'} : const {},
        ),
      );
      final data = BodyData(
        records: records,
        height: 175,
        goal: 65,
        jin: true,
      );

      final payload = buildBodyAnalysisPrompt(
        data: data,
        rangeDays: 90,
        english: false,
        profileNote: '每周慢跑 3 次',
        now: anchor,
      );

      expect(payload.dayCount, 80);
      expect(payload.extraMetricCount, 2);
      expect(payload.hasBodyFat, isTrue);
      expect(payload.userPrompt, contains('Height: 175 cm'));
      expect(payload.userPrompt, contains('Goal weight: 130.0 jin'));
      expect(payload.userPrompt, contains('User profile context: 每周慢跑 3 次'));
      expect(payload.userPrompt, contains('肌肉率: 42.5 %'));
      expect(payload.userPrompt, contains('60 of 80 days shown'));
      expect(payload.userPrompt, contains('2026-09-28'));
      expect(payload.userPrompt, contains('2026-12-16'));
      expect(payload.systemInstruction, contains('Simplified Chinese'));
      expect(payload.systemInstruction, contains('斤'));
    },
  );

  test(
    'AiBodyReport.fromModelText parses clean JSON, fenced JSON, and plain text fallback',
    () {
      final now = DateTime(2026, 12, 17);
      final fenced = AiBodyReport.fromModelText(
        '''```json
{
  "summary": "稳步下降中。",
  "trendInsights": ["近两周均值下行 0.4 kg"],
  "dietSuggestions": ["保证每餐优质蛋白"],
  "exerciseSuggestions": ["每周两次力量训练"],
  "focusWatchouts": ["固定晨起空腹称重"],
  "disclaimer": "仅供参考。"
}
```''',
        rangeDays: 30,
        model: defaultGeminiModel,
        now: now,
      );
      expect(fenced.summary, '稳步下降中。');
      expect(fenced.trendInsights, ['近两周均值下行 0.4 kg']);
      expect(fenced.dietSuggestions, ['保证每餐优质蛋白']);
      expect(fenced.exerciseSuggestions, ['每周两次力量训练']);
      expect(fenced.focusWatchouts, ['固定晨起空腹称重']);
      expect(fenced.disclaimer, '仅供参考。');

      final fallback = AiBodyReport.fromModelText(
        '整体趋势平稳，建议继续保持。',
        rangeDays: 7,
        model: defaultGeminiModel,
        now: now,
      );
      expect(fallback.summary, '整体趋势平稳，建议继续保持。');
      expect(fallback.trendInsights, isEmpty);
    },
  );

  test(
    'AiConfig.fromJson migrates deprecated 2.5 presets to gemini-4-hydrogen and keeps custom models',
    () {
      expect(
        AiConfig.fromJson(const {'model': 'gemini-2.5-flash'}).model,
        'gemini-4-hydrogen',
      );
      expect(
        AiConfig.fromJson(const {'model': 'gemini-2.5-pro'}).model,
        'gemini-4-hydrogen',
      );
      expect(
        AiConfig.fromJson(const {'model': 'gemini-3-flash'}).model,
        'gemini-3-flash',
      );
    },
  );

  test(
    'GeminiBodyService.testConnection sends x-goog-api-key header and maps HTTP errors',
    () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      var status = 200;
      var body = jsonEncode({'displayName': 'Gemini 4 Hydrogen'});

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response(body, status);
      });

      final service = GeminiBodyService(
        client: client,
        vault: FakeAiKeyVault(),
      );
      final name = await service.testConnection(
        apiKey: 'AQ.TestKey12345',
        config: const AiConfig(),
      );
      expect(name, 'Gemini 4 Hydrogen');
      expect(
        capturedUri.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen',
      );
      expect(capturedUri!.queryParameters.containsKey('key'), isFalse);
      expect(capturedHeaders!['x-goog-api-key'], 'AQ.TestKey12345');

      status = 401;
      body = jsonEncode({'error': {'message': 'API key not valid'}});
      await expectLater(
        () => service.testConnection(apiKey: 'bad', config: const AiConfig()),
        throwsA(
          isA<AiException>()
              .having((e) => e.message, 'message', contains('无效或无权限'))
              .having((e) => e.message, 'message', contains('API key not valid')),
        ),
      );

      status = 404;
      body = '{}';
      await expectLater(
        () => service.testConnection(apiKey: 'k', config: const AiConfig()),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('模型不可用'))),
      );

      status = 429;
      body = '{}';
      await expectLater(
        () => service.testConnection(apiKey: 'k', config: const AiConfig()),
        throwsA(isA<AiException>().having((e) => e.message, 'message', contains('额度不足'))),
      );
    },
  );

  test(
    'GeminiBodyService.analyze skips thought parts, persists report, and rejects invalid baseUrl',
    () async {
      SharedPreferences.setMockInitialValues({});
      final vault = FakeAiKeyVault('AQ.ValidSecret999');
      final client = MockClient((request) async {
        expect(request.headers['x-goog-api-key'], 'AQ.ValidSecret999');
        expect(request.url.path, '/v1beta/models/gemini-4-hydrogen:generateContent');
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'thought': true, 'text': '{"summary": "internal thought"}'},
                    {
                      'text': jsonEncode({
                        'summary': '体重较月初下降 0.8 kg，接近目标。',
                        'trendInsights': ['整体波动较小'],
                        'dietSuggestions': ['晚餐减少精制碳水'],
                        'exerciseSuggestions': ['保持每日 8000 步'],
                        'focusWatchouts': ['留意补水'],
                        'disclaimer': '仅供个人记录参考。',
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = GeminiBodyService(client: client, vault: vault);
      final now = DateTime(2026, 12, 17, 9, 0);
      final data = BodyData(
        records: [
          Measurement(
            id: 'm1',
            time: now.subtract(const Duration(days: 3)),
            kg: 70.0,
          ),
          Measurement(id: 'm2', time: now, kg: 69.2, fat: 21.4),
        ],
      );

      final report = await service.analyze(
        data: data,
        rangeDays: 30,
        english: false,
        now: now,
      );
      expect(report.summary, '体重较月初下降 0.8 kg，接近目标。');
      expect(report.trendInsights, ['整体波动较小']);

      final cached = await service.loadLastReport();
      expect(cached, isNotNull);
      expect(cached!.summary, '体重较月初下降 0.8 kg，接近目标。');

      await expectLater(
        () => service.analyze(
          data: data,
          rangeDays: 30,
          english: false,
          configOverride: const AiConfig(baseUrl: 'ftp://invalid.example.com'),
          now: now,
        ),
        throwsA(isA<AiException>()),
      );
    },
  );

  for (final locale in [const Locale('zh'), const Locale('en')]) {
    testWidgets(
      'AiAnalysisPage configures key and renders report on 320px width (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});

        final vault = FakeAiKeyVault();
        final client = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'summary': 'Steady progress toward your goal.',
                          'trendInsights': ['Weight decreased by 0.5 kg'],
                          'dietSuggestions': ['Keep protein intake consistent'],
                          'exerciseSuggestions': ['Add two brisk walks'],
                          'focusWatchouts': ['Weigh at the same time daily'],
                          'disclaimer': 'For wellness tracking only.',
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        });
        final service = GeminiBodyService(client: client, vault: vault);
        final data = BodyData(
          records: [
            Measurement(
              id: 'a1',
              time: DateTime.now().subtract(const Duration(hours: 2)),
              kg: 68.5,
              fat: 21.0,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(),
            home: AiAnalysisPage(data: data, service: service),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(locale.languageCode == 'en' ? 'Configure Gemini API Key' : '配置 Gemini API Key'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('ai-config-open')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('ai-key-input')),
          'AIzaWidgetTestKey1234',
        );
        await tester.tap(find.byKey(const ValueKey('ai-config-save')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(await vault.read(), 'AIzaWidgetTestKey1234');

        final analyzeButton = find.byKey(const ValueKey('ai-analyze-button'));
        await tester.ensureVisible(analyzeButton);
        await tester.tap(analyzeButton);
        await tester.pumpAndSettle();

        for (final expected in const [
          'Steady progress toward your goal.',
          'Weight decreased by 0.5 kg',
          'Keep protein intake consistent',
          'Add two brisk walks',
          'Weigh at the same time daily',
        ]) {
          final finder = find.text(expected);
          await tester.scrollUntilVisible(
            finder,
            160,
            scrollable: find.byType(Scrollable).first,
          );
          expect(finder, findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'BodyApp navigates to AiAnalysisPage from Trends and Settings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final data = BodyData(
        records: [
          Measurement(id: 'n1', time: DateTime.now(), kg: 68.0),
        ],
      );
      SharedPreferences.setMockInitialValues({
        BodyStore.key: data.encode(),
        LanguageStore.key: 'zh',
      });
      final service = GeminiBodyService(
        client: MockClient((_) async => http.Response('{}', 200)),
        vault: FakeAiKeyVault(),
      );

      await tester.pumpWidget(BodyApp(aiService: service));
      await tester.pumpAndSettle();

      await tester.tap(find.text('趋势'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI 分析'));
      await tester.pumpAndSettle();
      expect(find.text('配置你的 Gemini API Key'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      final aiTile = find.text('AI 身体分析');
      await tester.scrollUntilVisible(
        aiTile,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(aiTile);
      await tester.pumpAndSettle();
      expect(find.text('配置你的 Gemini API Key'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
