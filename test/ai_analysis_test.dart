import 'dart:convert';
import 'package:bodylog/ai_chat_page.dart';
import 'package:bodylog/ai_floating_button.dart';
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
    'buildBodyAnalysisPrompt and buildBodyChatContext format stats, extra metrics, jin unit and downsample >60 days',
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
          extras:
              i == 79
                  ? const {'肌肉率': '42.5%', '基础代谢率': '1620 kcal'}
                  : const {},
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

      final chatCtx = buildBodyChatContext(
        data: data,
        rangeDays: 30,
        english: true,
        now: anchor,
      );
      expect(chatCtx.systemInstruction, contains('English'));
      expect(chatCtx.systemInstruction, contains('Markdown'));
      expect(chatCtx.systemInstruction, contains('(kg)'));
      expect(chatCtx.userPrompt, contains('Goal weight: 65.0 kg'));
    },
  );

  test(
    'AiConfig migrates deprecated 2.5 presets and GeminiBodyService isolates keys per provider',
    () async {
      expect(
        AiConfig.fromJson(const {'model': 'gemini-2.5-flash'}).model,
        'gemini-4-hydrogen',
      );
      expect(
        AiConfig.fromJson(const {
          'provider': 'deepseek',
          'model': 'deepseek-chat',
        }).model,
        'deepseek-flash',
      );
      expect(
        AiConfig.fromJson(const {
          'provider': 'deepseek',
          'model': 'deepseek-v4-pro',
        }).model,
        'deepseek-v4-pro',
      );

      // Legacy single-string Gemini key migrates automatically under AiProvider.gemini.
      final vault = FakeAiKeyVault('AQ.LegacyGeminiKey');
      final service = GeminiBodyService(
        client: MockClient((_) async => http.Response('{}', 200)),
        vault: vault,
      );
      expect(
        await service.loadApiKey(provider: AiProvider.gemini),
        'AQ.LegacyGeminiKey',
      );
      expect(
        await service.loadApiKey(provider: AiProvider.deepseek),
        isNull,
      );

      await service.saveApiKey(
        'sk-deepseek-123',
        provider: AiProvider.deepseek,
      );
      expect(
        await service.loadApiKey(provider: AiProvider.gemini),
        'AQ.LegacyGeminiKey',
      );
      expect(
        await service.loadApiKey(provider: AiProvider.deepseek),
        'sk-deepseek-123',
      );
    },
  );

  test(
    'GeminiBodyService.testConnection supports Gemini and OpenAI-compatible providers',
    () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      var status = 200;
      var body = jsonEncode({'displayName': 'Gemini 4 Hydrogen'});

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        if (request.url.path.endsWith('/models') &&
            request.headers['Authorization'] != null) {
          return http.Response('Not found', 404);
        }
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

      // DeepSeek fallback from 404 /models -> POST /chat/completions
      body = jsonEncode({
        'choices': [
          {
            'message': {'content': 'hi'},
          },
        ],
      });
      final deepseekModel = await service.testConnection(
        apiKey: 'sk-ds-999',
        config: const AiConfig(
          provider: AiProvider.deepseek,
          model: 'deepseek-flash',
          baseUrl: 'https://api.deepseek.com/v1',
        ),
      );
      expect(deepseekModel, 'deepseek-flash');
      expect(capturedUri.toString(), 'https://api.deepseek.com/v1/chat/completions');
      expect(capturedHeaders!['Authorization'], 'Bearer sk-ds-999');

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
    },
  );

  test(
    'GeminiBodyService.sendChatMessageStream parses Gemini and DeepSeek SSE and caps history at 50',
    () async {
      SharedPreferences.setMockInitialValues({});
      final vault = FakeAiKeyVault();
      final client = MockClient((request) async {
        if (request.url.host == 'generativelanguage.googleapis.com') {
          expect(request.url.path, '/v1beta/models/gemini-4-hydrogen:streamGenerateContent');
          expect(request.url.queryParameters['alt'], 'sse');
          final sse = [
            'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'thought': true, 'text': 'secret thought'}]}}]})}',
            '',
            'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': '体重整体'}]}}]})}',
            'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': '稳步下降。'}]}}]})}',
            '',
          ].join('\n');
          return http.Response(
            sse,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        }
        expect(request.url.toString(), 'https://api.deepseek.com/v1/chat/completions');
        expect(request.headers['Authorization'], 'Bearer sk-ds-test');
        final sse = [
          'data: ${jsonEncode({'choices': [{'delta': {'reasoning_content': 'thinking...'}}]})}',
          'data: ${jsonEncode({'choices': [{'delta': {'content': '建议每天'}}]})}',
          'data: ${jsonEncode({'choices': [{'delta': {'content': '保证蛋白质摄入。'}}]})}',
          'data: [DONE]',
          '',
        ].join('\n');
        return http.Response(
          sse,
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });

      final service = GeminiBodyService(client: client, vault: vault);
      final now = DateTime(2026, 12, 17, 9, 0);
      final data = BodyData(
        records: [Measurement(id: 'm1', time: now, kg: 69.2, fat: 21.4)],
      );

      final geminiChunks =
          await service
              .sendChatMessageStream(
                data: data,
                rangeDays: 30,
                english: false,
                history: const [],
                userMessage: '分析趋势',
                apiKeyOverride: 'AQ.Key',
                configOverride: const AiConfig(),
                now: now,
              )
              .toList();
      expect(geminiChunks.join(), '体重整体稳步下降。');

      final deepseekChunks =
          await service
              .sendChatMessageStream(
                data: data,
                rangeDays: 30,
                english: false,
                history: [
                  AiChatMessage(
                    id: 'u1',
                    role: 'user',
                    text: '分析趋势',
                    createdAt: now,
                    rangeDays: 30,
                    model: 'gemini-4-hydrogen',
                  ),
                ],
                userMessage: '饮食怎么调？',
                apiKeyOverride: 'sk-ds-test',
                configOverride: const AiConfig(
                  provider: AiProvider.deepseek,
                  model: 'deepseek-flash',
                  baseUrl: 'https://api.deepseek.com/v1',
                ),
                now: now,
              )
              .toList();
      expect(deepseekChunks.join(), '建议每天保证蛋白质摄入。');

      final many = List.generate(
        60,
        (i) => AiChatMessage(
          id: 'h-$i',
          role: i.isEven ? 'user' : 'model',
          text: 'msg-$i',
          createdAt: now.add(Duration(minutes: i)),
          rangeDays: 30,
          model: 'deepseek-flash',
        ),
      );
      await service.saveChatHistory(many);
      final loaded = await service.loadChatHistory();
      expect(loaded, hasLength(50));
      expect(loaded.first.id, 'h-10');
      expect(loaded.last.id, 'h-59');
    },
  );

  for (final locale in [const Locale('zh'), const Locale('en')]) {
    testWidgets(
      'AiChatPage configures DeepSeek, sends starter prompt and follow-up on 320px (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});

        final vault = FakeAiKeyVault();
        var turn = 0;
        final client = MockClient((request) async {
          turn++;
          final reply =
              turn == 1
                  ? '**Trend**: Steady downward progress.'
                  : 'Try adding 20g protein at breakfast.';
          final sse =
              'data: ${jsonEncode({'choices': [{'delta': {'content': reply}}]})}\ndata: [DONE]\n';
          return http.Response(
            sse,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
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
            home: AiChatPage(data: data, service: service),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-configure-btn')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ai-provider-deepseek')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('ai-key-input')),
          'sk-widget-deepseek',
        );
        await tester.tap(find.byKey(const ValueKey('ai-config-save')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(
          await service.loadApiKey(provider: AiProvider.deepseek),
          'sk-widget-deepseek',
        );

        await tester.tap(find.byKey(const ValueKey('ai-starter-0')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Steady downward progress.', findRichText: true),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('ai-chat-input')),
          'What about breakfast?',
        );
        await tester.tap(find.byKey(const ValueKey('ai-chat-send')));
        await tester.pumpAndSettle();
        expect(
          find.text('Try adding 20g protein at breakfast.'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('ai-chat-clear')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(locale.languageCode == 'en' ? 'Clear' : '清空'),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ai-starter-0')), findsOneWidget);
        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
      },
    );
  }

  testWidgets(
    'Calendar FAB and Trends open AiChatPage; Settings opens only AI config sheet',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final data = BodyData(
        records: [Measurement(id: 'n1', time: DateTime.now(), kg: 68.0)],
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

      // 1. Calendar home floating button enters AiChatPage
      final fab = find.byKey(const ValueKey('calendar-ai-fab'));
      expect(fab, findsOneWidget);
      await tester.tap(fab);
      await tester.pumpAndSettle();
      expect(find.text('Poise AI'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 2. Trends header icon button enters AiChatPage (when AI tab is not docked)
      await tester.tap(find.text('趋势'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trends-ai-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Poise AI'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 3. Settings opens ONLY the AI model/key config sheet and stays on Settings
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      final aiTile = find.byKey(const ValueKey('settings-ai-config'));
      await tester.scrollUntilVisible(
        aiTile,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(aiTile);
      await tester.pumpAndSettle();
      await tester.tap(aiTile);
      await tester.pumpAndSettle();

      expect(find.byType(AiChatPage), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ai-provider-deepseek')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-key-input')),
        'sk-settings-test',
      );
      await tester.tap(find.byKey(const ValueKey('ai-config-save')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Still on Settings, subtitle updated
      expect(find.byKey(const ValueKey('settings-ai-config')), findsOneWidget);
      expect(find.byType(AiChatPage), findsNothing);
      expect(find.text('已配置 · DeepSeek · deepseek-flash'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in ['zh', 'en']) {
    testWidgets(
      '$locale pinned AI chat tab toggles, persists, stays docked beside Trends, and hides FAB on 320px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        SharedPreferences.setMockInitialValues({LanguageStore.key: locale});
        await BodyStore().save(
          BodyData(
            records: [
              Measurement(
                id: 'p1',
                time: DateTime(2026, 12, 18, 8, 0),
                kg: 68.0,
              ),
            ],
          ),
        );
        final service = GeminiBodyService(vault: FakeAiKeyVault());
        addTearDown(service.dispose);

        await tester.pumpWidget(BodyApp(aiService: service));
        await tester.pumpAndSettle();

        // 1. Default: 3 tabs, floating button visible.
        expect(find.byKey(const ValueKey('nav-tab-AI')), findsNothing);
        expect(find.byType(AiFloatingButton), findsOneWidget);

        // 2. Open Settings and toggle pinned AI chat ON.
        await tester.tap(find.byKey(const ValueKey('nav-tab-设置')));
        await tester.pumpAndSettle();

        final pinSwitch = find.byKey(const ValueKey('settings-ai-pin-switch'));
        await tester.scrollUntilVisible(
          pinSwitch,
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(pinSwitch);
        await tester.pumpAndSettle();
        await tester.tap(pinSwitch);
        await tester.pumpAndSettle();

        // Stayed on Settings, persisted in SharedPreferences.
        expect(find.byKey(const ValueKey('settings-ai-pin-switch')), findsOneWidget);
        expect(await service.loadPinnedTab(), isTrue);

        // 3. 4 tabs: AI sits strictly between Trends and Settings.
        final trendsX = tester.getCenter(find.byKey(const ValueKey('nav-tab-趋势'))).dx;
        final aiX = tester.getCenter(find.byKey(const ValueKey('nav-tab-AI'))).dx;
        final settingsX = tester.getCenter(find.byKey(const ValueKey('nav-tab-设置'))).dx;
        expect(aiX, greaterThan(trendsX));
        expect(aiX, lessThan(settingsX));

        if (locale == 'en') {
          final han = RegExp(r'[\u4e00-\u9fff]');
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            final text = t.data ?? '';
            expect(
              han.hasMatch(text),
              isFalse,
              reason: 'Unexpected Han text in EN Settings: $text',
            );
          }
        }

        // 4. Calendar hides AiFloatingButton when pinned.
        await tester.tap(find.byKey(const ValueKey('nav-tab-今日')));
        await tester.pumpAndSettle();
        expect(find.byType(AiFloatingButton), findsNothing);

        // 5. Switch to AI tab -> embedded AiChatPage (no duplicate AppBar BackButton).
        await tester.tap(find.byKey(const ValueKey('nav-tab-AI')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('docked-ai-chat')), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byKey(const ValueKey('ai-config-open')), findsOneWidget);

        if (locale == 'en') {
          final han = RegExp(r'[\u4e00-\u9fff]');
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            final text = t.data ?? '';
            expect(
              han.hasMatch(text),
              isFalse,
              reason: 'Unexpected Han text in EN embedded AI chat: $text',
            );
          }
        }

        // 6. State stays alive across tab switches (true docked chat).
        await tester.enterText(
          find.byKey(const ValueKey('ai-chat-input')),
          'Keep draft alive',
        );
        await tester.tap(find.byKey(const ValueKey('nav-tab-趋势')));
        await tester.pumpAndSettle();

        // Trends hides the duplicate Poise AI header button when AI is docked in bottom nav.
        expect(find.byKey(const ValueKey('trends-ai-btn')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('nav-tab-AI')));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsNothing);
        expect(find.byKey(const ValueKey('docked-ai-chat')), findsOneWidget);
        final input = tester.widget<TextField>(
          find.byKey(const ValueKey('ai-chat-input')),
        );
        expect(input.controller?.text, 'Keep draft alive');

        // 7. Toggle back OFF from Settings restores 3 tabs and FAB.
        await tester.tap(find.byKey(const ValueKey('nav-tab-设置')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          pinSwitch,
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(pinSwitch);
        await tester.pumpAndSettle();
        await tester.tap(pinSwitch);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('settings-ai-pin-switch')), findsOneWidget);
        expect(find.byKey(const ValueKey('nav-tab-AI')), findsNothing);
        expect(await service.loadPinnedTab(), isFalse);

        await tester.tap(find.byKey(const ValueKey('nav-tab-今日')));
        await tester.pumpAndSettle();
        expect(find.byType(AiFloatingButton), findsOneWidget);

        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
      },
    );
  }

  testWidgets('BodyApp restores persisted pinned AI tab on restart and wide sidebar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({
      LanguageStore.key: 'zh',
      AiConfigStore.pinnedTabKey: true,
    });
    final service = GeminiBodyService(vault: FakeAiKeyVault());
    addTearDown(service.dispose);

    await tester.pumpWidget(BodyApp(aiService: service));
    await tester.pumpAndSettle();

    final trendsY = tester.getCenter(find.byKey(const ValueKey('sidebar-tab-趋势'))).dy;
    final aiY = tester.getCenter(find.byKey(const ValueKey('sidebar-tab-AI'))).dy;
    final settingsY = tester.getCenter(find.byKey(const ValueKey('sidebar-tab-设置'))).dy;
    expect(aiY, greaterThan(trendsY));
    expect(aiY, lessThan(settingsY));

    await tester.tap(find.byKey(const ValueKey('sidebar-tab-AI')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('docked-ai-chat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
