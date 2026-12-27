import 'dart:convert';
import 'package:bodylog/ai_actions.dart';
import 'package:bodylog/ai_chat_page.dart';
import 'package:bodylog/ai_scheduler.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/nutrition_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKeyVault implements AiKeyVault {
  String? value;
  _FakeKeyVault([this.value]);
  @override
  Future<void> delete() async => value = null;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
}

class _FakeAiScheduler implements AiScheduler {
  final List<List<AiScheduleAction>> addedCalendars = [];
  final List<AiScheduleAction> openedCalendars = [];
  final List<AiScheduleAction> setAlarms = [];
  final List<(Uint8List, String)> savedImages = [];
  final List<(Uint8List, String, String?)> sharedImages = [];
  AiScheduleOutcome calendarOutcome;

  _FakeAiScheduler({this.calendarOutcome = AiScheduleOutcome.added});

  @override
  Future<AiScheduleExecutionResult> addCalendarEvents(
    List<AiScheduleAction> events, {
    DateTime? now,
  }) async {
    addedCalendars.add(List<AiScheduleAction>.from(events));
    if (calendarOutcome == AiScheduleOutcome.exportedIcs) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.exportedIcs,
        succeededCount: events.length,
        icsContent: buildIcsCalendar(events, now: now),
      );
    }
    return AiScheduleExecutionResult(
      outcome: calendarOutcome,
      succeededCount:
          calendarOutcome == AiScheduleOutcome.added ? events.length : 0,
    );
  }

  @override
  Future<AiScheduleExecutionResult> openCalendarEvent(
    AiScheduleAction event, {
    DateTime? now,
  }) async {
    openedCalendars.add(event);
    return const AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.openedSystemUi,
      succeededCount: 1,
    );
  }

  @override
  Future<AiScheduleExecutionResult> setAlarm(AiScheduleAction alarm) async {
    setAlarms.add(alarm);
    return const AiScheduleExecutionResult(
      outcome: AiScheduleOutcome.added,
      succeededCount: 1,
    );
  }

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
    'parseAiMessageContent extracts actions, hides streaming fence and builds RRULE/ICS',
    () {
      const reply = '''
### 下周运动安排
按你的目标，建议周一、三、五晚上有氧，每天早上 7 点称重。

```poise-actions
{
  "actions": [
    {
      "type": "calendar_event",
      "title": "中等强度有氧",
      "date": "2026-12-21",
      "time": "19:00",
      "durationMinutes": 40,
      "repeatDays": ["Mon", "周三", 5],
      "repeatWeeks": 2,
      "reminderMinutes": 15,
      "note": "快走或慢跑，保持心率稳定"
    },
    {
      "type": "alarm",
      "title": "晨起称重",
      "time": "07:00",
      "repeatDays": "每天"
    }
  ]
}
```
''';

      final parsed = parseAiMessageContent(reply);
      expect(parsed.visibleText, contains('下周运动安排'));
      expect(parsed.visibleText, isNot(contains('poise-actions')));
      expect(parsed.visibleText, isNot(contains('calendar_event')));
      expect(parsed.hasPendingActionsBlock, isFalse);
      expect(parsed.actions.length, 2);

      final ev = parsed.actions[0];
      expect(ev.isCalendarEvent, isTrue);
      expect(ev.title, '中等强度有氧');
      expect(ev.hour, 19);
      expect(ev.minute, 0);
      expect(ev.durationMinutes, 40);
      expect(ev.repeatDays, [1, 3, 5]);
      expect(ev.buildRRule(), 'FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=6');

      final alarm = parsed.actions[1];
      expect(alarm.isAlarm, isTrue);
      expect(alarm.hour, 7);
      expect(alarm.minute, 0);
      expect(alarm.repeatDays, [1, 2, 3, 4, 5, 6, 7]);
      expect(alarm.repeatSummary(english: false), '每天');
      expect(alarm.repeatSummary(english: true), 'Every day');

      // Streaming partial fence is hidden
      const partial = '好的，为你安排如下：\n\n```poise-actions\n{"actions":[{"type":"alarm"';
      final streamingParsed = parseAiMessageContent(partial, isStreaming: true);
      expect(streamingParsed.visibleText, '好的，为你安排如下：');
      expect(streamingParsed.hasPendingActionsBlock, isTrue);
      expect(streamingParsed.actions, isEmpty);

      // ICS export includes calendar events and excludes alarms
      final ics = buildIcsCalendar(
        parsed.actions,
        now: DateTime(2026, 12, 17, 15, 0),
      );
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('SUMMARY:中等强度有氧'));
      expect(ics, contains('RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=6'));
      expect(ics, contains('TRIGGER:-PT15M'));
      expect(ics, isNot(contains('晨起称重')));
    },
  );

  test('buildBodyChatContext injects current date and poise-actions schema', () {
    final payload = buildBodyChatContext(
      data: BodyData(
        records: [
          Measurement(id: 'r1', time: DateTime(2026, 12, 17, 8, 0), kg: 68.0),
        ],
      ),
      rangeDays: 30,
      english: false,
      now: DateTime(2026, 12, 17, 15, 0),
    );
    expect(payload.systemInstruction, contains('2026-12-17'));
    expect(payload.systemInstruction, contains('poise-actions'));
    expect(payload.systemInstruction, contains('calendar_event'));
    expect(payload.systemInstruction, contains('alarm'));
  });

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'AiChatPage requires confirmation before adding calendar events or alarms on 320px (${locale.languageCode})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        SharedPreferences.setMockInitialValues({});

        const reply = '''
Here is your plan — review and confirm below.

```poise-actions
{
  "actions": [
    {
      "type": "calendar_event",
      "title": "Zone 2 Jog",
      "date": "2026-12-21",
      "time": "19:00",
      "durationMinutes": 40,
      "repeatDays": [1, 3, 5],
      "reminderMinutes": 15,
      "note": "Keep an easy conversational pace"
    },
    {
      "type": "calendar_event",
      "title": "Strength Core",
      "date": "2026-12-22",
      "time": "19:30",
      "durationMinutes": 30,
      "repeatDays": [2, 6]
    },
    {
      "type": "alarm",
      "title": "Morning Weigh-in",
      "time": "07:00",
      "repeatDays": [1, 2, 3, 4, 5, 6, 7]
    }
  ]
}
```
''';

        final vault = _FakeKeyVault(
          jsonEncode({
            'keys': {'gemini': 'AQ.test-key'},
          }),
        );
        final client = MockClient((request) async {
          final sse =
              'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': reply}]}}]})}\n\n';
          return http.Response(
            sse,
            200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'},
          );
        });
        final service = GeminiBodyService(client: client, vault: vault);
        final scheduler = _FakeAiScheduler();
        final data = BodyData(
          records: [
            Measurement(
              id: 'm1',
              time: DateTime.now().subtract(const Duration(hours: 1)),
              kg: 67.5,
            ),
          ],
        );

        Widget buildPage() => MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appleTheme(brightness: Brightness.dark),
          home: AiChatPage(data: data, service: service, scheduler: scheduler),
        );

        await tester.pumpWidget(buildPage());
        await tester.pumpAndSettle();

        final starter3 = find.byKey(const ValueKey('ai-starter-3'));
        await tester.scrollUntilVisible(
          starter3,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(starter3);
        await tester.pumpAndSettle();
        await tester.tap(starter3);
        await tester.pumpAndSettle();

        // Raw JSON must never be visible; cards must be rendered.
        expect(find.textContaining('poise-actions'), findsNothing);
        expect(
          find.textContaining('Zone 2 Jog', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('Strength Core', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('Morning Weigh-in', findRichText: true),
          findsOneWidget,
        );

        // Nothing added automatically before user confirmation!
        expect(scheduler.addedCalendars, isEmpty);
        expect(scheduler.setAlarms, isEmpty);

        // Deselect the second calendar event, then confirm the selected one.
        await tester.tap(
          find.textContaining('Strength Core', findRichText: true),
        );
        await tester.pumpAndSettle();

        final confirmCalBtn = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'ai-confirm-calendar-',
              ),
        );
        await tester.ensureVisible(confirmCalBtn);
        await tester.tap(confirmCalBtn);
        await tester.pumpAndSettle();

        expect(scheduler.addedCalendars.length, 1);
        expect(scheduler.addedCalendars.first.map((e) => e.title), [
          'Zone 2 Jog',
        ]);

        // Confirm alarm
        final confirmAlarmBtn = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'ai-confirm-alarm-',
              ),
        );
        await tester.ensureVisible(confirmAlarmBtn);
        await tester.tap(confirmAlarmBtn);
        await tester.pumpAndSettle();

        expect(scheduler.setAlarms.length, 1);
        expect(scheduler.setAlarms.first.title, 'Morning Weigh-in');
        expect(scheduler.setAlarms.first.hour, 7);
        expect(scheduler.setAlarms.first.minute, 0);

        // Clear snackbars
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Reload page and confirm persisted action status prevents re-setting alarm
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(buildPage());
        await tester.pumpAndSettle();

        expect(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'ai-confirm-alarm-',
                ),
          ),
          findsNothing,
        );
        expect(
          find.text(locale.languageCode == 'en' ? 'Alarm set' : '已设闹钟'),
          findsOneWidget,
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

  testWidgets(
    'Calendar permission denial reveals per-item fallback Open Calendar action',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});

      const reply = '''
已为你整理明天跑步日程：

```poise-actions
{"actions":[{"type":"calendar_event","title":"晨跑 30 分钟","date":"2026-12-18","time":"07:30","durationMinutes":30}]}
```
''';

      final vault = _FakeKeyVault(
        jsonEncode({
          'keys': {'gemini': 'AQ.test-key'},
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
      final scheduler = _FakeAiScheduler(
        calendarOutcome: AiScheduleOutcome.permissionDenied,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appleTheme(),
          home: AiChatPage(
            data: BodyData(),
            service: service,
            scheduler: scheduler,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ai-starter-3')));
      await tester.pumpAndSettle();

      final confirmBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'ai-confirm-calendar-',
            ),
      );
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      final openFallbackBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('ai-open-calendar-'),
      );
      expect(openFallbackBtn, findsOneWidget);

      await tester.tap(openFallbackBtn);
      await tester.pumpAndSettle();
      expect(scheduler.openedCalendars.length, 1);
      expect(scheduler.openedCalendars.first.title, '晨跑 30 分钟');
      expect(find.text('已打开日历'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'PlatformAiScheduler invokes native channel on iOS except system alarms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('com.qingheng.bodylog/scheduler');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'addCalendarEvents' => {'status': 'added', 'addedCount': 1},
              'saveImageToGallery' => {'status': 'saved'},
              'shareImage' || 'shareImages' || 'shareTextFile' => {
                'status': 'shared',
              },
              _ => {'status': 'failed'},
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      const scheduler = PlatformAiScheduler();
      final event = AiScheduleAction(
        id: 'ev1',
        type: AiScheduleActionType.calendarEvent,
        title: 'Morning Walk',
        date: '2026-12-20',
        hour: 7,
        minute: 30,
      );
      final alarm = AiScheduleAction(
        id: 'al1',
        type: AiScheduleActionType.alarm,
        title: 'Weigh in',
        hour: 7,
        minute: 0,
      );

      final calRes = await scheduler.addCalendarEvents([event]);
      expect(calRes.outcome, AiScheduleOutcome.added);
      expect(
        (await scheduler.saveChartImage(Uint8List.fromList([1, 2]), 'a.png'))
            .outcome,
        AiScheduleOutcome.added,
      );
      expect(
        (await scheduler.shareChartImage(Uint8List.fromList([1, 2]), 'a.png'))
            .outcome,
        AiScheduleOutcome.openedSystemUi,
      );
      expect(
        (await scheduler.shareChartImages([
          (bytes: Uint8List.fromList([1]), fileName: '1.png'),
          (bytes: Uint8List.fromList([2]), fileName: '2.png'),
        ])).outcome,
        AiScheduleOutcome.openedSystemUi,
      );
      expect(
        (await scheduler.shareTextFile('a,b\n1,2', 'export.csv')).outcome,
        AiScheduleOutcome.openedSystemUi,
      );
      // iOS has no public API for creating system alarms.
      expect(
        (await scheduler.setAlarm(alarm)).outcome,
        AiScheduleOutcome.unsupportedPlatform,
      );
      expect(calls, [
        'addCalendarEvents',
        'saveImageToGallery',
        'shareImage',
        'shareImages',
        'shareTextFile',
      ]);
    },
  );

  test('parseAiMessageContent parses closed and streaming poise-food blocks', () {
    const raw = '''我已识别出你的早餐杯贴，请确认下方餐食卡片：

```poise-food
{"date":"2026-12-24","meal":"breakfast","items":[{"name":"加浓美式（单份奶）","amount":1,"unit":"杯","kcal":40,"protein":null,"carbs":null,"fat":null,"confidence":"high","note":"不另外加糖"}],"notes":"来自杯贴标签"}
```''';
    final parsed = parseAiMessageContent(raw);
    expect(parsed.visibleText, '我已识别出你的早餐杯贴，请确认下方餐食卡片：');
    expect(parsed.foodLogs.length, 1);
    final batch = parsed.foodLogs.first;
    expect(batch.meal, MealType.breakfast);
    expect(batch.resolveDate(), DateTime(2026, 12, 24));
    expect(batch.items.single.name, '加浓美式（单份奶）');
    expect(batch.items.single.kcal, 40);
    expect(batch.items.single.protein, isNull);
    expect(batch.items.single.confidence, 'high');
    expect(batch.notes, '来自杯贴标签');

    const partial = '识别中…\n```poise-food\n{"meal":"breakfast","items":[';
    final streaming = parseAiMessageContent(partial, isStreaming: true);
    expect(streaming.visibleText, '识别中…');
    expect(streaming.hasPendingFoodBlock, isTrue);
    expect(streaming.foodLogs, isEmpty);
  });

  testWidgets(
    'AiChatPage attaches photo, sends multimodal request, and saves poise-food card',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tinyPng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
      );
      Map<String, dynamic>? capturedBody;
      final client = MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        const reply = '''这是杯贴上的热加浓美式（单份奶），确认后即可记入早餐。

```poise-food
{"date":"2026-12-24","meal":"breakfast","items":[{"name":"加浓美式（单份奶）","amount":1,"unit":"杯","kcal":40,"protein":null,"carbs":null,"fat":null,"confidence":"high","note":"不另外加糖"}],"notes":"标签标注约40大卡"}
```''';
        final sse =
            'data: ${jsonEncode({'candidates': [{'content': {'parts': [{'text': reply}]}}]})}\n\n';
        return http.Response(
          sse,
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });

      SharedPreferences.setMockInitialValues({});
      final service = GeminiBodyService(
        client: client,
        vault: _FakeKeyVault('test-key'),
      );
      addTearDown(service.dispose);
      await service.saveConfig(const AiConfig(provider: AiProvider.gemini));

      DateTime? savedDay;
      List<FoodEntry>? savedItems;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appleTheme(brightness: Brightness.light),
          home: AiChatPage(
            data: BodyData(height: 170, goal: 65),
            service: service,
            pickPhotoOverride:
                () async => (
                  bytes: tinyPng,
                  name: 'coffee.png',
                  extension: 'png',
                ),
            onSaveFoodEntries: (day, entries) async {
              savedDay = day;
              savedItems = entries;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ai-chat-pick-photo')));
      await tester.pumpAndSettle();
      expect(find.text('coffee.png'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ai-chat-send')));
      await tester.pumpAndSettle();

      final contents = capturedBody?['contents'] as List?;
      final parts = (contents?.last as Map?)?['parts'] as List?;
      expect(parts?.any((p) => p is Map && p.containsKey('inlineData')), isTrue);

      expect(find.text('AI 餐食记录'), findsOneWidget);
      expect(find.text('加浓美式（单份奶）'), findsOneWidget);

      final saveBtn = find.byKey(const ValueKey('ai-chat-food-save-food-0'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(savedDay, DateTime(2026, 12, 24));
      expect(savedItems?.single.name, '加浓美式（单份奶）');
      expect(savedItems?.single.meal, MealType.breakfast);
      expect(savedItems?.single.kcal, 40);
      expect(find.text('已写入饮食记录'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
