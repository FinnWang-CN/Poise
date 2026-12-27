import 'package:bodylog/comparison.dart';
import 'package:bodylog/comparison_page.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final a = Measurement(
    id: 'a',
    time: DateTime(2026, 11, 17, 6),
    kg: 67.75,
    fat: 19.6,
    extras: {'肌肉量': '52 kg', 'BMI': '24.0', '体型': '标准', '含水量': '55 %'},
  );
  final b = Measurement(
    id: 'b',
    time: DateTime(2026, 11, 18, 20),
    kg: 69.15,
    extras: {
      '肌肉量': '106 斤',
      'BMI': '24.5',
      '体型': '健壮',
      '含水量': '30 kg',
      '骨量': '2.8 kg',
    },
  );
  final data = BodyData(records: [a, b], jin: true);
  test(
    'normalize mass units; use imported BMI; missing and mismatched units never become zero',
    () {
      final rows = compareRecords(data, a, b);
      expect(rows.first.difference, closeTo(2.8, .0001));
      expect(rows.first.left, '135.50 斤');
      expect(rows.firstWhere((r) => r.name == 'BMI').difference, .5);
      expect(rows.firstWhere((r) => r.name == '肌肉量').difference, 2);
      expect(rows.firstWhere((r) => r.name == '体脂率').right, '—');
      expect(rows.firstWhere((r) => r.name == '体脂率').difference, isNull);
      expect(rows.firstWhere((r) => r.name == '含水量').difference, isNull);
      expect(rows.firstWhere((r) => r.name == '骨量').left, '—');
      expect(rows.firstWhere((r) => r.name == '体型').right, '健壮');
      expect(compareRecords(data, b, a).first.difference, closeTo(-2.8, .0001));
    },
  );
  for (final locale in ['zh', 'en']) {
    testWidgets('comparison and record picker fit narrow $locale screen', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: Locale(locale),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ComparisonPage(data: data),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byTooltip(locale == 'zh' ? '交换记录' : 'Swap records'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.text(locale == 'zh' ? '点击更换' : 'Tap to change').first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(locale == 'zh' ? '选择基准记录' : 'Choose baseline'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'includeDerived produces all 17 canonical Fitdays metrics in order, preserves explicit extras, and never fabricates for weight-only records',
    () {
      final r1 = Measurement(
        id: 'hc1',
        time: DateTime(2026, 12, 26, 9, 18),
        kg: 66.35,
        fat: 18.6,
        healthKey: 'hc-1',
      );
      final r2 = Measurement(
        id: 'hc2',
        time: DateTime(2026, 12, 27, 8, 49),
        kg: 66.15,
        fat: 18.7,
        healthKey: 'hc-2',
      );
      final profileData = BodyData(
        records: [r1, r2],
        height: 168,
        jin: true,
        isMale: true,
        birthYear: 1995,
      );

      final rows = compareRecords(profileData, r1, r2, includeDerived: true);
      expect(rows.map((r) => r.name).toList(), [
        '体重',
        'BMI',
        '体脂率',
        '脂肪量',
        '肌肉率',
        '肌肉量',
        '骨骼肌率',
        '骨量',
        '蛋白质',
        '蛋白量',
        '体水分',
        '含水量',
        '皮下脂肪',
        '内脏脂肪',
        '身体年龄',
        '基础代谢率',
        '去脂体重',
      ]);

      final weightRow = rows.first;
      expect(weightRow.leftValue, '132.70');
      expect(weightRow.rightValue, '132.30');
      expect(weightRow.headerUnit, '斤');
      expect(weightRow.difference, closeTo(-0.4, 0.001));
      expect(weightRow.derived, isFalse);

      final bmrRow = rows.firstWhere((r) => r.name == '基础代谢率');
      expect(bmrRow.headerUnit, 'kcal');
      expect(bmrRow.decimals, 0);
      expect(bmrRow.derived, isTrue);
      expect(bmrRow.difference, isNotNull);

      final ageRow = rows.firstWhere((r) => r.name == '身体年龄');
      expect(ageRow.headerUnit, '');
      expect(ageRow.decimals, 0);
      expect(int.tryParse(ageRow.leftValue), inInclusiveRange(25, 40));
      expect(int.tryParse(ageRow.rightValue), inInclusiveRange(25, 40));

      // Explicit extras must never be overridden by derived values.
      final explicit1 = Measurement(
        id: 'ex1',
        time: DateTime(2026, 12, 26, 9, 18),
        kg: 66.35,
        fat: 18.6,
        extras: {'肌肉量': '51.6 kg'},
      );
      final explicit2 = Measurement(
        id: 'ex2',
        time: DateTime(2026, 12, 27, 8, 49),
        kg: 66.15,
        fat: 18.7,
        extras: {'肌肉量': '51.3 kg'},
      );
      final explicitRows = compareRecords(
        profileData,
        explicit1,
        explicit2,
        includeDerived: true,
      );
      final muscleRow = explicitRows.firstWhere((r) => r.name == '肌肉量');
      expect(muscleRow.leftValue, '103.2');
      expect(muscleRow.rightValue, '102.6');
      expect(muscleRow.difference, closeTo(-0.6, 0.001));
      expect(muscleRow.derived, isFalse);

      // Weight-only records must not fabricate fat-derived metrics.
      final weightOnly1 = Measurement(
        id: 'w1',
        time: DateTime(2026, 12, 26, 9, 0),
        kg: 66.35,
      );
      final weightOnly2 = Measurement(
        id: 'w2',
        time: DateTime(2026, 12, 27, 9, 0),
        kg: 66.15,
      );
      final weightOnlyRows = compareRecords(
        profileData,
        weightOnly1,
        weightOnly2,
        includeDerived: true,
      );
      expect(weightOnlyRows.map((r) => r.name).toList(), ['体重', 'BMI', '体脂率']);
      expect(weightOnlyRows.last.leftValue, '—');
      expect(weightOnlyRows.last.rightValue, '—');
      expect(weightOnlyRows.last.difference, isNull);
    },
  );

  testWidgets(
    'ComparisonPage renders 17 rows, day-span pill, share button, and zero Han/overflow in EN 320px @ 1.3x',
    (tester) async {
      final r1 = Measurement(
        id: 'hc1',
        time: DateTime(2026, 12, 26, 9, 18),
        kg: 66.35,
        fat: 18.6,
        healthKey: 'hc-1',
      );
      final r2 = Measurement(
        id: 'hc2',
        time: DateTime(2026, 12, 27, 8, 49),
        kg: 66.15,
        fat: 18.7,
        healthKey: 'hc-2',
      );
      final profileData = BodyData(
        records: [r1, r2],
        height: 168,
        jin: true,
        isMale: true,
        birthYear: 1995,
      );

      // 1) zh: day-span pill, share button, and bottom 17th row
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme(),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ComparisonPage(
            data: profileData,
            initialDay: DateTime(2026, 12, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('comparison-day-span')), findsOneWidget);
      expect(find.text('1 天'), findsOneWidget);
      final shareBtn = tester.widget<IconButton>(
        find.byKey(const ValueKey('comparison-share-btn')),
      );
      expect(shareBtn.onPressed, isNotNull);
      await tester.scrollUntilVisible(
        find.text('去脂体重(斤)'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('去脂体重(斤)'), findsOneWidget);

      // 2) en at 320px @ 1.3x text scale: zero Han characters and zero overflow
      await tester.binding.setSurfaceSize(const Size(320, 640));
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('en-comparison-app'),
          theme: appleTheme(),
          locale: const Locale('en'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
          home: ComparisonPage(
            data: profileData,
            initialDay: DateTime(2026, 12, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1d'), findsOneWidget);

      final hanRe = RegExp(r'[\u4E00-\u9FFF]');
      void assertNoHanVisible() {
        for (final element in find.byType(Text).evaluate()) {
          final text = element.widget as Text;
          final dataStr = text.data ?? text.textSpan?.toPlainText() ?? '';
          expect(
            hanRe.hasMatch(dataStr),
            isFalse,
            reason: 'Unexpected Han text in EN comparison page: "$dataStr"',
          );
        }
      }

      assertNoHanVisible();
      await tester.scrollUntilVisible(
        find.textContaining('Fat-free mass'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      assertNoHanVisible();
    },
  );
}
