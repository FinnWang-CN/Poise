import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bodylog/ai_chat_page.dart';
import 'package:bodylog/ai_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/food_page.dart';
import 'package:bodylog/language.dart';
import 'package:bodylog/main.dart';
import 'package:bodylog/meal_photo_store.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/nutrition_core.dart';
import 'package:bodylog/photo_compress.dart';
import 'package:bodylog/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemVault implements AiKeyVault {
  String? value;
  _MemVault(this.value);
  @override
  Future<void> delete() async => value = null;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
}

Widget _wrap(Widget child, {required bool english}) => MaterialApp(
  locale: Locale(english ? 'en' : 'zh'),
  supportedLocales: const [Locale('zh'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: appleTheme(),
  home: Scaffold(body: child),
);

void main() {
  for (final english in [false, true]) {
    testWidgets(
      'FoodPage (${english ? 'en' : 'zh'}) fits 320px @ 1.3x and adds manual food',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 900);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        SharedPreferences.setMockInitialValues({});
        var food = FoodData();
        final ai = GeminiBodyService(vault: _MemVault('test-key'));
        addTearDown(ai.dispose);
        final body = BodyData(
          height: 175,
          goal: 70,
          isMale: true,
          birthYear: 1995,
          bodyMode: BodyGoalMode.fatLoss,
          activityLevel: ActivityLevel.light,
          records: [Measurement(id: 'r1', time: DateTime.now(), kg: 74)],
        );

        await tester.pumpWidget(
          StatefulBuilder(
            builder:
                (_, setState) => _wrap(
                  FoodPage(
                    bodyData: body,
                    foodData: food,
                    aiService: ai,
                    onSave: (next) async => setState(() => food = next),
                  ),
                  english: english,
                ),
          ),
        );
        await tester.pumpAndSettle();
        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? err.toStringDeep() : err?.toString(),
        );
        expect(find.byKey(const ValueKey('food-total-kcal')), findsOneWidget);

        if (english) {
          final texts = tester
              .widgetList<Text>(find.byType(Text))
              .map((w) => w.data ?? '')
              .join('\n');
          expect(
            RegExp(r'[\u4e00-\u9fff]').hasMatch(texts),
            isFalse,
            reason: 'Found unexpected Chinese text in en FoodPage:\n$texts',
          );
        }

        await tester.tap(find.byKey(const ValueKey('food-quick-add')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('food-entry-name')),
          english ? 'Boiled egg' : '水煮蛋',
        );
        await tester.enterText(
          find.byKey(const ValueKey('food-entry-kcal')),
          '156',
        );
        await tester.tap(find.byKey(const ValueKey('food-entry-save')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(food.totalEntries, 1);
        expect(find.text('156 kcal'), findsWidgets);
        final err2 = tester.takeException();
        expect(
          err2,
          isNull,
          reason: err2 is FlutterError ? err2.toStringDeep() : err2?.toString(),
        );
      },
    );
  }

  testWidgets('AI food sheet reviews draft before saving', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final mockClient = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'items': [
                        {
                          'name': '鸡胸肉沙拉',
                          'amount': 1,
                          'unit': '份',
                          'kcal': 380,
                          'protein': 36,
                          'carbs': 20,
                          'fat': 14,
                          'fiber': null,
                          'confidence': 'medium',
                          'note': '酱汁按半份估算',
                        },
                      ],
                      'notes': '请核对沙拉酱份量。',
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
    final ai = GeminiBodyService(
      client: mockClient,
      vault: _MemVault('test-key'),
    );
    addTearDown(ai.dispose);
    var saved = FoodData();

    await tester.pumpWidget(
      StatefulBuilder(
        builder:
            (_, setState) => _wrap(
              FoodPage(
                bodyData: BodyData(),
                foodData: saved,
                aiService: ai,
                onSave: (next) async => setState(() => saved = next),
              ),
              english: false,
            ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('food-quick-ai')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ai-food-description')),
      '一份鸡胸肉沙拉',
    );
    await tester.tap(find.byKey(const ValueKey('ai-food-estimate-submit')));
    await tester.pumpAndSettle();

    // Still in review step — nothing saved yet.
    expect(saved.totalEntries, 0);
    expect(find.text('核对并保存'), findsOneWidget);
    expect(find.text('请核对沙拉酱份量。'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('ai-food-draft-kcal-0')),
      '420',
    );
    await tester.tap(find.byKey(const ValueKey('ai-food-confirm-save')));
    await tester.pumpAndSettle();
    expect(saved.totalEntries, 1);
    final entry = saved.day(dateLabel(DateTime.now())).entries.single;
    expect(entry.kcal, 420);
    expect(entry.fiber, isNull);
    expect(entry.fromAi, isTrue);
  });

  testWidgets('Settings toggles Food tab and manual editor saves weigh state', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LanguageStore.key: 'zh',
      BodyStore.key: BodyData(
        height: 175,
        goal: 70,
        isMale: true,
        birthYear: 1995,
      ).encode(),
    });
    final ai = GeminiBodyService(vault: _MemVault(null));
    addTearDown(ai.dispose);
    await tester.pumpWidget(BodyApp(aiService: ai));
    await tester.pumpAndSettle();

    // Food tab is OFF by default.
    expect(find.byKey(const ValueKey('nav-tab-饮食')), findsNothing);

    // Record a weight with weigh state tag.
    final addWeightBtn = find.byKey(const ValueKey('day-records-add-weight'));
    await tester.scrollUntilVisible(
      addWeightBtn,
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(addWeightBtn);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('manual-weight')), '72.5');
    final fastingChip = find.byKey(const ValueKey('editor-weigh-state-fasting'));
    await tester.ensureVisible(fastingChip);
    await tester.tap(fastingChip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('form-submit')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    final loaded = await BodyStore().load();
    expect(loaded.records.single.extras[kWeighStateExtraKey], '空腹');

    // Enable Food tab in Settings.
    await tester.tap(find.byKey(const ValueKey('nav-tab-设置')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('settings-food-enable-switch'));
    await tester.scrollUntilVisible(
      toggle,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav-tab-饮食')), findsOneWidget);
    expect(await FoodStore().loadEnabled(), isTrue);

    // Tap Food tab when AI tab is NOT pinned — must render FoodPage, not blank.
    await tester.tap(find.byKey(const ValueKey('nav-tab-饮食')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('food-total-kcal')), findsOneWidget);

    // Also enable pinned AI tab and verify both Food and AI tabs render properly.
    await tester.tap(find.byKey(const ValueKey('nav-tab-设置')));
    await tester.pumpAndSettle();
    final pinAi = find.byKey(const ValueKey('settings-ai-pin-switch'));
    await tester.scrollUntilVisible(
      pinAi,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(pinAi);
    await tester.pumpAndSettle();
    await tester.tap(pinAi);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-tab-饮食')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('food-total-kcal')), findsOneWidget);

    // Navigate to Trends and check calibration card shows up.
    await tester.tap(find.byKey(const ValueKey('nav-tab-趋势')));
    await tester.pumpAndSettle();
    final calTitle = find.text('热量趋势校准');
    await tester.scrollUntilVisible(
      calTitle,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    expect(calTitle, findsOneWidget);
  });

  for (final locale in ['zh', 'en']) {
    testWidgets(
      '$locale Calendar calorie mode and Trends calorie charts fit 320px @ 1.3x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 740);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final now = dayOf(DateTime.now());
        final yesterday = DateTime(now.year, now.month, now.day - 1);
        final body = BodyData(
          height: 175,
          goal: 70,
          isMale: true,
          birthYear: 1995,
          bodyMode: BodyGoalMode.fatLoss,
          activityLevel: ActivityLevel.light,
          records: [
            Measurement(id: 'w1', time: now, kg: 73.2),
            Measurement(id: 'w2', time: yesterday, kg: 73.5),
          ],
        );
        final food = buildDemoFoodData(now: now);
        SharedPreferences.setMockInitialValues({
          LanguageStore.key: locale,
          BodyStore.key: body.encode(),
          FoodStore.dataKey: food.encode(),
          FoodStore.enabledKey: true,
        });
        final ai = GeminiBodyService(vault: _MemVault(null));
        addTearDown(ai.dispose);

        await tester.pumpWidget(BodyApp(aiService: ai));
        await tester.pumpAndSettle();

        // Today Dashboard shows meal macro ratio card, then open Month Calendar.
        final foodBar = find.byKey(const ValueKey('calendar-day-food-bar'));
        await tester.scrollUntilVisible(
          foodBar,
          180,
          scrollable: find.byType(Scrollable).last,
        );
        expect(foodBar, findsOneWidget);
        expect(tester.takeException(), isNull);
        final monthBtn = find.byKey(const ValueKey('calendar-open-month-btn'));
        await tester.scrollUntilVisible(
          monthBtn,
          -180,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(monthBtn);
        await tester.pumpAndSettle();

        // Toggle Month Calendar into Calorie mode.
        expect(find.byKey(const ValueKey('calendar-mode-toggle')), findsOneWidget);
        await tester.tap(find.text(locale == 'zh' ? '热量' : 'Calories'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-month-calorie-summary')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-calorie-day-card')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        if (locale == 'en') {
          final calTexts = tester
              .widgetList<Text>(find.byType(Text))
              .map((w) => w.data ?? '')
              .join('\n');
          expect(
            RegExp(r'[\u4e00-\u9fff]').hasMatch(calTexts),
            isFalse,
            reason: 'Unexpected Han text in EN Calendar calorie mode:\n$calTexts',
          );
        }

        // Open Food page from Calendar day card.
        await tester.tap(find.byKey(const ValueKey('calendar-calorie-open-food')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('food-total-kcal')), findsOneWidget);

        // Open Trends and switch to Calories metric across 7 / 30 / 90 / 365 days.
        await tester.tap(
          find.byKey(ValueKey('nav-tab-趋势')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(locale == 'zh' ? '热量' : 'Calories'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final rangeLabel in [
          locale == 'zh' ? '近 7 天' : '7d',
          locale == 'zh' ? '近 90 天' : '90d',
          locale == 'zh' ? '近一年' : '1y',
        ]) {
          final finder = find.text(rangeLabel);
          if (finder.evaluate().isNotEmpty) {
            await tester.tap(finder.first);
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        }

        if (locale == 'en') {
          final trendTexts = tester
              .widgetList<Text>(find.byType(Text))
              .map((w) => w.data ?? '')
              .join('\n');
          expect(
            RegExp(r'[\u4e00-\u9fff]').hasMatch(trendTexts),
            isFalse,
            reason: 'Unexpected Han text in EN Trends calorie view:\n$trendTexts',
          );
        }
      },
    );
  }

  test('preparePhotoForAi auto-compresses images exceeding threshold', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 200, 200));
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 200, 200),
      Paint()..color = const Color(0xFF00B578),
    );
    final img = await recorder.endRecording().toImage(200, 200);
    final pngData = (await img.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    img.dispose();

    final prepared = await preparePhotoForAi(
      bytes: pngData,
      extension: 'png',
      compressThresholdBytes: 10,
      maxOutputBytes: 1024 * 1024,
    );
    expect(prepared.compressed, isTrue);
    expect(prepared.mimeType, 'image/png');
    expect(prepared.bytes.isNotEmpty, isTrue);
    expect(base64Encode(prepared.bytes).isNotEmpty, isTrue);
  });

  testWidgets(
    'Home day-records card exposes direct Log weight and Log meal buttons on 320px',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues({
        LanguageStore.key: 'zh',
        BodyStore.key: BodyData(height: 170, goal: 65).encode(),
      });
      final ai = GeminiBodyService(vault: _MemVault(null));
      addTearDown(ai.dispose);

      await tester.pumpWidget(BodyApp(aiService: ai));
      await tester.pumpAndSettle();

      final addMealBtn = find.byKey(const ValueKey('day-records-add-food'));
      await tester.scrollUntilVisible(
        addMealBtn,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.byKey(const ValueKey('day-records-add-weight')),
        findsOneWidget,
      );
      expect(addMealBtn, findsOneWidget);
      expect(find.text('这一天还没有记录'), findsOneWidget);

      await tester.tap(addMealBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-food-quick-ai')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-food-quick-manual')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('home-food-quick-open-day')),
        findsOneWidget,
      );

      // Save a meal via direct manual entry and verify Home reflects it.
      await tester.tap(find.byKey(const ValueKey('home-food-quick-manual')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('food-entry-name')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('food-entry-name')),
        '瑞幸加浓美式',
      );
      await tester.enterText(
        find.byKey(const ValueKey('food-entry-kcal')),
        '40',
      );
      await tester.tap(find.byKey(const ValueKey('food-entry-save')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('40'), findsWidgets);

      final addWeightBtn = find.byKey(const ValueKey('day-records-add-weight'));
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -240));
      await tester.pumpAndSettle();
      await tester.tap(addWeightBtn);
      await tester.pumpAndSettle();
      expect(find.text('记录身体变化'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  // Valid 1x1 PNG bytes — instant in FakeAsync widget tests (avoids toByteData hang).
  final testPngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );
  Future<Uint8List> makeTestPng({int size = 64}) async => testPngBytes;

  test('FoodEntry JSON round-trip preserves photoId and favorite clears it', () {
    const withPhoto = FoodEntry(
      id: 'f-1',
      name: '拿铁咖啡',
      meal: MealType.breakfast,
      kcal: 120,
      photoId: 'mp-123.img',
    );
    final restored = FoodEntry.fromJson(withPhoto.toJson());
    expect(restored.photoId, 'mp-123.img');

    const withoutPhoto = FoodEntry(
      id: 'f-2',
      name: '水煮蛋',
      meal: MealType.breakfast,
      kcal: 70,
    );
    expect(withoutPhoto.toJson().containsKey('photoId'), isFalse);
    expect(FoodEntry.fromJson(withoutPhoto.toJson()).photoId, isNull);

    final favData = FoodData().withFavorite(withPhoto);
    expect(favData.favorites.single.photoId, isNull);
  });

  test('MealPhotoStore save, peek, load, and delete lifecycle', () async {
    SharedPreferences.setMockInitialValues({});
    MealPhotoStore.instance.resetForTest();
    final png = await makeTestPng(size: 48);

    final id = await MealPhotoStore.instance.savePhoto(png);
    expect(id, isNotNull);
    expect(MealPhotoStore.instance.peekCached(id), isNotNull);

    MealPhotoStore.instance.resetForTest();
    final reloaded = await MealPhotoStore.instance.loadPhoto(id);
    expect(reloaded, equals(png));

    await MealPhotoStore.instance.deletePhotos([id!]);
    expect(MealPhotoStore.instance.peekCached(id), isNull);
    expect(await MealPhotoStore.instance.loadPhoto(id), isNull);
  });

  testWidgets(
    'Manual meal entry attaches photo, shows thumb, opens viewer, and deletes photo',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      MealPhotoStore.instance.resetForTest();
      final png = await makeTestPng(size: 64);
      var foodData = FoodData();

      final ai = GeminiBodyService(vault: _MemVault(null));
      addTearDown(ai.dispose);

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              theme: appleTheme(),
              locale: const Locale('zh'),
              supportedLocales: const [Locale('zh'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Scaffold(
                body: FoodPage(
                  bodyData: BodyData(height: 170, goal: 65),
                  foodData: foodData,
                  aiService: ai,
                  onSave: (next) async {
                    final prev = foodData;
                    setState(() => foodData = next);
                    final removed = collectReferencedMealPhotoIds(
                      prev,
                    ).difference(collectReferencedMealPhotoIds(next));
                    if (removed.isNotEmpty) {
                      await MealPhotoStore.instance.deletePhotos(removed);
                    }
                  },
                  pickPhotoOverride:
                      () async => (
                        bytes: png,
                        name: 'breakfast.png',
                        extension: 'png',
                      ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('手动添加'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('food-entry-pick-photo')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('food-entry-name')),
        '燕麦拿铁',
      );
      await tester.enterText(
        find.byKey(const ValueKey('food-entry-kcal')),
        '180',
      );
      await tester.tap(find.byKey(const ValueKey('food-entry-save')));
      await tester.pumpAndSettle();

      final savedEntry = foodData.days.values.single.entries.single;
      final savedPhotoId = savedEntry.photoId;
      expect(savedPhotoId, isNotNull);

      final thumbFinder = find.byKey(
        ValueKey('meal-photo-thumb-$savedPhotoId'),
      );
      await tester.scrollUntilVisible(
        thumbFinder,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(thumbFinder, findsOneWidget);
      await tester.ensureVisible(thumbFinder);
      await tester.pumpAndSettle();

      // Tap thumbnail -> opens full-screen viewer.
      await tester.tap(thumbFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('meal-photo-viewer-close')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('meal-photo-viewer-close')));
      await tester.pumpAndSettle();

      // Edit & delete meal -> removes photo from MealPhotoStore.
      await tester.tap(find.text('燕麦拿铁'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(foodData.totalEntries, 0);
      expect(await MealPhotoStore.instance.loadPhoto(savedPhotoId), isNull);
    },
  );

  testWidgets(
    'AI chat photo meal confirmation attaches photoId to saved entries',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      MealPhotoStore.instance.resetForTest();
      final png = await makeTestPng(size: 64);

      final client = MockClient((req) async {
        final sse = [
          'data: ${jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text':
                          '已识别：\n```poise-food\n{"meal":"breakfast","items":[{"name":"加浓美式","amount":1,"unit":"杯","kcal":40,"protein":2,"carbs":3,"fat":2,"confidence":"medium"}]}\n```',
                    },
                  ],
                },
              },
            ],
          })}',
          'data: [DONE]',
        ].join('\n\n');
        return http.Response(
          sse,
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });
      final ai = GeminiBodyService(
        client: client,
        vault: _MemVault('demo-key'),
      );
      addTearDown(ai.dispose);
      await ai.saveConfig(
        const AiConfig(
          provider: AiProvider.gemini,
          model: 'gemini-2.5-flash',
        ),
      );

      final savedEntries = <FoodEntry>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: AiChatPage(
            data: BodyData(height: 170, goal: 65),
            service: ai,
            pickPhotoOverride:
                () async => (
                  bytes: png,
                  name: 'coffee.png',
                  extension: 'png',
                ),
            onSaveFoodEntries: (day, entries) async {
              savedEntries.addAll(entries);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ai-chat-pick-photo')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-chat-input')),
        '记录这杯咖啡',
      );
      await tester.tap(find.byKey(const ValueKey('ai-chat-send')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));

      final confirmBtn = find.text('确认写入饮食记录');
      expect(confirmBtn, findsOneWidget);
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(savedEntries, hasLength(1));
      expect(savedEntries.single.name, '加浓美式');
      expect(savedEntries.single.photoId, isNotNull);
      expect(
        await MealPhotoStore.instance.loadPhoto(savedEntries.single.photoId),
        equals(png),
      );
    },
  );

  test('FoodEntry photoIds caps at 4, deduplicates, and reads legacy photoId', () {
    final legacy = FoodEntry.fromJson({
      'id': 'f-legacy',
      'name': '豆浆',
      'meal': 'breakfast',
      'photoId': 'old-1.img',
    });
    expect(legacy.photoId, 'old-1.img');
    expect(legacy.photoIds, ['old-1.img']);

    final multi = FoodEntry.fromJson({
      'id': 'f-multi',
      'name': '牛肉面',
      'meal': 'lunch',
      'photoIds': ['p1', 'p2', 'p2', 'p3', 'p4', 'p5'],
    });
    expect(multi.photoIds, ['p1', 'p2', 'p3', 'p4']);
    final roundTrip = FoodEntry.fromJson(multi.toJson());
    expect(roundTrip.photoIds, ['p1', 'p2', 'p3', 'p4']);
    expect(roundTrip.photoId, 'p1');
    expect(multi.toJson().containsKey('photoId'), isFalse);

    final data = FoodData(
      days: {
        '2026-12-25': FoodDayLog(date: '2026-12-25', entries: [multi]),
      },
    );
    expect(collectReferencedMealPhotoIds(data), {'p1', 'p2', 'p3', 'p4'});
  });

  test('estimateFoodDraft and chat send multiple ordered images with before/after prompt', () async {
    Map<String, dynamic>? geminiBody;
    Map<String, dynamic>? openaiBody;
    final client = MockClient((req) async {
      final decoded = jsonDecode(req.body) as Map<String, dynamic>;
      if (req.url.path.contains('generateContent')) {
        geminiBody = decoded;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'items': [
                          {
                            'name': '牛肉面（约吃7成）',
                            'amount': 0.7,
                            'unit': '碗',
                            'kcal': 380,
                            'protein': 18,
                            'carbs': 48,
                            'fat': 12,
                            'confidence': 'medium',
                            'note': '扣除图2剩余约3成',
                          },
                        ],
                        'notes': '按吃前吃后对比估算实际摄入。',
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
      }
      openaiBody = decoded;
      final sse = [
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': '已对比前后照片'},
            },
          ],
        })}',
        'data: [DONE]',
      ].join('\n\n');
      return http.Response(
        sse,
        200,
        headers: {'content-type': 'text/event-stream; charset=utf-8'},
      );
    });
    final ai = GeminiBodyService(client: client, vault: _MemVault('demo-key'));
    addTearDown(ai.dispose);

    await ai.estimateFoodDraft(
      meal: MealType.lunch,
      description: '第一张吃前整碗面，第二张吃完剩下的',
      english: false,
      images: const [
        (base64: 'SU1HMQ==', mimeType: 'image/png'),
        (base64: 'SU1HMg==', mimeType: 'image/jpeg'),
      ],
      configOverride: const AiConfig(
        provider: AiProvider.gemini,
        model: 'gemini-2.5-flash',
      ),
    );
    final gParts = ((geminiBody!['contents'] as List).single as Map)['parts'] as List;
    final gImages = gParts.where((p) => p is Map && p.containsKey('inlineData')).toList();
    expect(gImages, hasLength(2));
    expect((gImages[0]['inlineData'] as Map)['data'], 'SU1HMQ==');
    expect((gImages[1]['inlineData'] as Map)['data'], 'SU1HMg==');
    final gSys = ((geminiBody!['systemInstruction'] as Map)['parts'] as List).first['text'] as String;
    expect(gSys, contains('BEFORE / AFTER COMPARISON'));

    await ai
        .sendChatMessageStream(
          data: BodyData(height: 170, goal: 65),
          rangeDays: 30,
          english: false,
          history: const [],
          userMessage: '第一张吃前，第二张吃完',
          images: const [
            (base64: 'SU1HMQ==', mimeType: 'image/png'),
            (base64: 'SU1HMg==', mimeType: 'image/jpeg'),
          ],
          apiKeyOverride: 'demo-key',
          configOverride: const AiConfig(
            provider: AiProvider.deepseek,
            model: 'gpt-4o-mini',
            baseUrl: 'https://api.example.com/v1',
          ),
        )
        .toList();
    final oMsgs = openaiBody!['messages'] as List;
    final oSys = (oMsgs.first as Map)['content'] as String;
    expect(oSys, contains('BEFORE / AFTER COMPARISON'));
    final oUserContent = (oMsgs.last as Map)['content'] as List;
    final oImages = oUserContent.where((p) => p is Map && p['type'] == 'image_url').toList();
    expect(oImages, hasLength(2));
    expect((oImages[0]['image_url'] as Map)['url'], 'data:image/png;base64,SU1HMQ==');
    expect((oImages[1]['image_url'] as Map)['url'], 'data:image/jpeg;base64,SU1HMg==');
  });

  testWidgets(
    'AiChatPage attaches 2 before/after photos, saves both photoIds, and viewer pages 1/2 -> 2/2',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      MealPhotoStore.instance.resetForTest();
      final png1 = await makeTestPng(size: 32);
      final png2 = Uint8List.fromList(png1);
      var pickCount = 0;
      Map<String, dynamic>? capturedBody;

      final client = MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        final sse = [
          'data: ${jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text':
                          '按吃前吃后对比：\n```poise-food\n{"meal":"lunch","items":[{"name":"牛肉面（约吃7成）","amount":0.7,"unit":"碗","kcal":380,"protein":18,"carbs":48,"fat":12,"confidence":"medium"}]}\n```',
                    },
                  ],
                },
              },
            ],
          })}',
          'data: [DONE]',
        ].join('\n\n');
        return http.Response(
          sse,
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });
      final ai = GeminiBodyService(client: client, vault: _MemVault('demo-key'));
      addTearDown(ai.dispose);
      await ai.saveConfig(
        const AiConfig(
          provider: AiProvider.gemini,
          model: 'gemini-2.5-flash',
        ),
      );

      final savedEntries = <FoodEntry>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: AiChatPage(
            data: BodyData(height: 170, goal: 65),
            service: ai,
            pickPhotoOverride: () async {
              pickCount++;
              return (
                bytes: pickCount == 1 ? png1 : png2,
                name: pickCount == 1 ? 'before.png' : 'after.png',
                extension: 'png',
              );
            },
            onSaveFoodEntries: (day, entries) async {
              savedEntries.addAll(entries);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ai-chat-pick-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-chat-pick-photo')));
      await tester.pumpAndSettle();
      expect(find.textContaining('2/4'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('ai-chat-input')),
        '图1吃前整碗面，图2吃完剩下的',
      );
      await tester.tap(find.byKey(const ValueKey('ai-chat-send')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));

      final parts =
          ((capturedBody!['contents'] as List).last as Map)['parts'] as List;
      expect(
        parts.where((p) => p is Map && p.containsKey('inlineData')),
        hasLength(2),
      );

      final confirmBtn = find.text('确认写入饮食记录');
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(savedEntries, hasLength(1));
      expect(savedEntries.single.photoIds, hasLength(2));

      // Verify thumbnail badge + multi-photo viewer navigation.
      final ids = savedEntries.single.photoIds;
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder:
                  (ctx) => MealPhotoThumb(
                    photoId: ids.first,
                    badgeCount: ids.length,
                    onTap: () => showMealPhotoViewer(ctx, photoIds: ids),
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('meal-photo-thumb-${ids.first}')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('meal-photo-viewer-close')));
      await tester.pumpAndSettle();
    },
  );
}
