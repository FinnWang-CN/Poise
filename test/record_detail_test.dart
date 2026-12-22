import 'package:bodylog/design.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/record_detail_page.dart';
import 'package:bodylog/scale_bia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'RecordDetailPage (${locale.languageCode}) renders 20 body metrics without overflow on 320px at 1.3x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final comp = estimateBodyComposition(
          weightKg: 66.45,
          heightCm: 168,
          impedanceOhm: 485,
          age: 31,
          isMale: true,
        )!;
        final rec = Measurement(
          id: 'ble-1',
          time: DateTime(2026, 12, 22, 7, 15),
          kg: 66.45,
          fat: comp.fatPercent,
          note: '蓝牙体脂秤 · JZ_Fitdays',
          extras: {...comp.toExtrasMap(), '电阻抗': '485 Ω', '心率': '72 bpm'},
        );
        final prev = Measurement(
          id: 'prev-1',
          time: DateTime(2026, 12, 21, 7, 20),
          kg: 66.60,
          fat: comp.fatPercent + 0.2,
        );
        final data = BodyData(
          height: 168,
          goal: 65.0,
          jin: true,
          isMale: true,
          birthYear: 1995,
          records: [prev, rec],
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(
              brightness:
                  locale.languageCode == 'en'
                      ? Brightness.dark
                      : Brightness.light,
            ),
            home: RecordDetailPage(
              record: rec,
              data: data,
              onEdit: (c) async => c,
              onDelete: (_) async => true,
              onCompare: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('record-detail-weight')))
              .data,
          locale.languageCode == 'en' ? '66.45' : '132.90',
        );
        expect(
          find.text(locale.languageCode == 'en' ? 'Measurement details' : '测量详情'),
          findsOneWidget,
        );
        final recLabel =
            locale.languageCode == 'en' ? 'Recommended weight' : '推荐目标体重';
        await tester.dragUntilVisible(
          find.text(recLabel),
          find.byType(ListView),
          const Offset(0, -250),
        );
        expect(find.text(recLabel), findsOneWidget);

        if (locale.languageCode == 'en') {
          final han = RegExp(r'[\u4e00-\u9fff]');
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            final text = t.data ?? '';
            expect(
              han.hasMatch(text),
              isFalse,
              reason: 'Unexpected Han text in EN RecordDetailPage: $text',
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

  testWidgets('RecordDetailPage handles weight-only records cleanly without bogus zeros', (
    tester,
  ) async {
    final rec = Measurement(
      id: 'w-only',
      time: DateTime(2026, 12, 22, 8, 0),
      kg: 68.0,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: appleTheme(),
        home: RecordDetailPage(
          record: rec,
          data: BodyData(height: 175, goal: 65, records: [rec]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('补充体脂率或赤脚使用蓝牙体脂秤可查看全部 20 项体成分指标'),
      find.byType(ListView),
      const Offset(0, -250),
    );
    expect(find.text('补充体脂率或赤脚使用蓝牙体脂秤可查看全部 20 项体成分指标'), findsOneWidget);
    expect(find.text('推荐目标体重'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
