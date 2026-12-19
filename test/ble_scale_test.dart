import 'dart:async';

import 'package:bodylog/ble_scale_page.dart';
import 'package:bodylog/ble_scale_protocols.dart';
import 'package:bodylog/ble_scale_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/scale_bia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBleScaleTransport implements BleScaleTransport {
  final List<BleDiscoveredScale> devicesToEmit;
  final List<String> diagLinesToEmit;
  final StreamController<ScaleReading> _readingsController =
      StreamController<ScaleReading>.broadcast();
  bool isConnected = false;
  bool disconnected = false;
  bool stoppedScan = false;

  _FakeBleScaleTransport({required this.devicesToEmit})
    : diagLinesToEmit = const ['SVC ffb0', 'RX ffb2 AC 02 1A 04 00 00 CA 00'];

  void emitReading(ScaleReading reading) {
    if (!_readingsController.isClosed) _readingsController.add(reading);
  }

  Future<void> dispose() => _readingsController.close();

  @override
  bool get supported => true;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<bool> isBluetoothOn() async => true;

  @override
  Stream<List<BleDiscoveredScale>> scan({
    Duration timeout = const Duration(seconds: 20),
  }) => Stream<List<BleDiscoveredScale>>.value(devicesToEmit);

  @override
  Future<void> stopScan() async {
    stoppedScan = true;
  }

  @override
  Stream<ScaleReading> connectAndListen(
    BleDiscoveredScale device, {
    required BiaUserProfile profile,
    void Function(String hexLine)? onDiagnosticPacket,
  }) {
    isConnected = true;
    for (final line in diagLinesToEmit) {
      onDiagnosticPacket?.call(line);
    }
    return _readingsController.stream;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    disconnected = true;
  }
}

List<int> _withYunmaiXor(List<int> frameWithoutChecksum) {
  var xor = 0;
  for (var i = 1; i < frameWithoutChecksum.length; i++) {
    xor ^= frameWithoutChecksum[i];
  }
  return [...frameWithoutChecksum, xor];
}

void main() {
  test('identifyBleScale classifies all 6 scale families and encryption flags', () {
    expect(
      identifyBleScale(
        name: 'MIBCS',
        serviceUuids: ['0000181b-0000-1000-8000-00805f9b34fb'],
        manufacturerData: const {},
        serviceData: const {},
      ).family,
      BleScaleFamily.xiaomi,
    );

    final s400 = identifyBleScale(
      name: 'XMTZC05HM S400',
      serviceUuids: const [],
      manufacturerData: const {},
      serviceData: const {},
    );
    expect(s400.family, BleScaleFamily.xiaomi);
    expect(s400.requiresEncryptionKey, isTrue);

    expect(
      identifyBleScale(
        name: 'Swan',
        serviceUuids: ['0000ffb0-0000-1000-8000-00805f9b34fb'],
        manufacturerData: {
          0x02AC: [0x1A, 0x04, 0x00, 0x00],
        },
        serviceData: const {},
      ).family,
      BleScaleFamily.fitdaysIcomon,
    );

    expect(
      identifyBleScale(
        name: 'RENPHO ES-CS20M',
        serviceUuids: ['ffe0'],
        manufacturerData: const {},
        serviceData: const {},
      ).family,
      BleScaleFamily.qnScale,
    );

    expect(
      identifyBleScale(
        name: 'YUNMAI-ISM2-US',
        serviceUuids: ['ffe0', 'ffe5'],
        manufacturerData: const {},
        serviceData: const {},
      ).family,
      BleScaleFamily.yunmai,
    );

    final honorOld = identifyBleScale(
      name: 'CH100',
      serviceUuids: ['faa0'],
      manufacturerData: const {},
      serviceData: const {},
    );
    expect(honorOld.family, BleScaleFamily.huaweiHonor);
    expect(honorOld.requiresEncryptionKey, isFalse);

    final huawei3 = identifyBleScale(
      name: 'HUAWEI Scale 3 HEM-B19',
      serviceUuids: ['faa0'],
      manufacturerData: const {},
      serviceData: const {},
    );
    expect(huawei3.family, BleScaleFamily.huaweiHonor);
    expect(huawei3.requiresEncryptionKey, isTrue);

    expect(
      identifyBleScale(
        name: 'Generic Scale',
        serviceUuids: ['181d'],
        manufacturerData: const {},
        serviceData: const {},
      ).family,
      BleScaleFamily.standardGatt,
    );
  });

  test('protocol parsers decode binary weight, impedance and body fat accurately', () {
    final now = DateTime(2026, 12, 19, 7, 30);

    // 1. Standard 0x2A9D: metric 66.60 kg (raw 13320 = 0x3408 LE).
    final stdW = parseStandardWeightMeasurement([0x00, 0x08, 0x34], now: now);
    expect(stdW?.kg, 66.6);
    expect(stdW?.stabilized, isTrue);

    // Standard 0x2A9D imperial: 150.00 lb (raw 15000 = 0x3A98 LE) -> ~68.04 kg.
    final stdImp = parseStandardWeightMeasurement([0x01, 0x98, 0x3A], now: now);
    expect(stdImp?.kg, closeTo(68.04, 0.02));

    // Standard 0x2A9C: flags = 0x0200 (impedance) | 0x0400 (weight), fat = 18.8% (188 = 0x00BC).
    final stdBc = parseStandardBodyComposition(
      [0x00, 0x06, 0xBC, 0x00, 0xDC, 0x13, 0x08, 0x34],
      now: now,
    );
    expect(stdBc?.fatPercent, 18.8);
    expect(stdBc?.impedanceOhm, 508);
    expect(stdBc?.kg, 66.6);

    // 2. Xiaomi 0x181B 13-byte broadcast: ctrl0=0x02 (kg), ctrl1=0x22 (stable+imp), imp=500 (0x01F4 LE), w=66.60kg (13320 = 0x3408 LE).
    final mi2 = parseXiaomiAdvertisement(
      serviceData: {
        '181b': [0x02, 0x22, 0xEA, 0x07, 0x0C, 0x13, 0x07, 0x1E, 0x00, 0xF4, 0x01, 0x08, 0x34],
      },
      now: now,
    );
    expect(mi2?.kg, 66.6);
    expect(mi2?.impedanceOhm, 500);
    expect(mi2?.stabilized, isTrue);

    // Xiaomi removed flag (bit 0x80) returns null.
    expect(
      parseXiaomiAdvertisement(
        serviceData: {
          '181b': [0x02, 0xA2, 0xEA, 0x07, 0x0C, 0x13, 0x07, 0x1E, 0x00, 0xF4, 0x01, 0x08, 0x34],
        },
        now: now,
      ),
      isNull,
    );

    // 3. Fitdays / ICOMON AC 02 live (0xCE) and locked (0xCA), 66.60 kg = 6660 = 0x1A04 BE.
    final fdLive = parseFitdaysIcomonPacket(
      [0xAC, 0x02, 0x1A, 0x04, 0x00, 0x00, 0xCE, 0x00],
      now: now,
    );
    expect(fdLive?.kg, 66.6);
    expect(fdLive?.stabilized, isFalse);

    final fdLocked = parseFitdaysIcomonPacket(
      [0xAC, 0x02, 0x1A, 0x04, 0x00, 0x00, 0xCA, 0x00, 0x01, 0xF4],
      now: now,
    );
    expect(fdLocked?.kg, 66.6);
    expect(fdLocked?.stabilized, isTrue);
    expect(fdLocked?.impedanceOhm, 500);

    // Fitdays handshake length & checksum.
    final hs = buildFitdaysHandshakePacket(
      const BiaUserProfile(heightCm: 170, birthYear: 1994, isMale: true),
      now,
    );
    expect(hs.length, 8);
    expect(hs[0], 0xAC);

    // 4. QNScale 0x10 frame: byte 2 = 0x01 (stable), 66.60 kg = 0x1A04 BE, imp = 510 (0x01FE BE).
    final qn = parseQnScalePacket(
      [0x10, 0x0F, 0x01, 0x1A, 0x04, 0x00, 0x01, 0xFE, 0x01, 0xFE],
      now: now,
    );
    expect(qn?.kg, 66.6);
    expect(qn?.stabilized, isTrue);
    expect(qn?.impedanceOhm, 510);

    // 5. Yunmai 0x0D 0x02 finished packet with XOR checksum (66.60 kg = 0x1A04, imp = 500 = 0x01F4, fat = 18.80% = 0x0758).
    final ymFrame = _withYunmaiXor([
      0x0D, 0x1E, 0x14, 0x02, 0x00,
      0x00, 0x00, 0x00, 0x01,
      0x00, 0x00, 0x00, 0x01,
      0x1A, 0x04,
      0x01, 0xF4,
      0x07, 0x58,
    ]);
    final ym = parseYunmaiPacket(ymFrame, now: now);
    expect(ym?.kg, 66.6);
    expect(ym?.impedanceOhm, 500);
    expect(ym?.fatPercent, 18.8);
    expect(ym?.stabilized, isTrue);

    // Corrupted checksum is rejected.
    final badYm = [...ymFrame];
    badYm[badYm.length - 1] ^= 0xFF;
    expect(parseYunmaiPacket(badYm, now: now), isNull);

    // 6. Huawei / Honor 0xFAA0 unencrypted frame: 66.6 kg (666 = 0x029A LE), fat 18.8% (188 = 0x00BC LE).
    final hw = parseHuaweiHonorPacket([0x01, 0x9A, 0x02, 0xBC, 0x00], now: now);
    expect(hw?.kg, 66.6);
    expect(hw?.fatPercent, 18.8);
    expect(hw?.stabilized, isTrue);
  });

  test('estimateBodyComposition returns realistic metrics and canonical extras', () {
    final male = estimateBodyComposition(
      weightKg: 70.0,
      heightCm: 175.0,
      impedanceOhm: 500,
      age: 30,
      isMale: true,
    );
    expect(male, isNotNull);
    expect(male!.fatPercent, inInclusiveRange(12.0, 26.0));
    expect(male.waterPercent, inInclusiveRange(45.0, 70.0));
    expect(male.bmrKcal, inInclusiveRange(1400, 1900));
    final extras = male.toExtrasMap();
    expect(extras.keys, containsAll(['脂肪量', '肌肉量', '肌肉率', '水分', '骨量', '基础代谢', '身体年龄']));

    final female = estimateBodyComposition(
      weightKg: 55.0,
      heightCm: 165.0,
      impedanceOhm: 620,
      age: 28,
      isMale: false,
    );
    expect(female, isNotNull);
    expect(female!.fatPercent, inInclusiveRange(18.0, 34.0));

    // Invalid impedance returns null safely.
    expect(
      estimateBodyComposition(
        weightKg: 70.0,
        heightCm: 175.0,
        impedanceOhm: 50,
        age: 30,
        isMale: true,
      ),
      isNull,
    );
  });

  for (final locale in const [Locale('zh'), Locale('en')]) {
    testWidgets(
      'BleScalePage (${locale.languageCode}) scans, connects Fitdays, estimates BIA, saves, and shows diagnostics on 320px',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1.0;
        SharedPreferences.setMockInitialValues({});

        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final fitdays = const BleDiscoveredScale(
          id: 'AA:BB:CC:00:00:01',
          name: 'Fitdays-Swan',
          rssi: -52,
          match: ScaleDeviceMatch(
            family: BleScaleFamily.fitdaysIcomon,
            brandLabel: 'Fitdays / 沃莱',
          ),
          serviceUuids: ['ffb0'],
        );
        final huawei3 = const BleDiscoveredScale(
          id: 'AA:BB:CC:00:00:02',
          name: 'HUAWEI Scale 3 HEM-B19',
          rssi: -68,
          match: ScaleDeviceMatch(
            family: BleScaleFamily.huaweiHonor,
            brandLabel: '华为 / 荣耀',
            requiresEncryptionKey: true,
            encryptionNote:
                '该型号启用了 HiLink 加密握手，需配对密钥方可直读；建议通过系统健康同步。',
          ),
          serviceUuids: ['faa0'],
        );
        final transport = _FakeBleScaleTransport(
          devicesToEmit: [fitdays, huawei3],
        );
        addTearDown(transport.dispose);

        BodyData? saved;
        final initial = BodyData(jin: true, height: 170, goal: 65.0);

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: appleTheme(brightness: Brightness.dark),
            home: BleScalePage(
              initial: initial,
              transport: transport,
              onSave: (next) async {
                saved = next;
                return true;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Configure BIA profile first (male, 1994).
        await tester.tap(find.byKey(const ValueKey('ble-profile-tile')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(locale.languageCode == 'en' ? 'Male' : '男'),
        );
        await tester.enterText(
          find.byKey(const ValueKey('ble-profile-birthyear')),
          '1994',
        );
        await tester.tap(find.byKey(const ValueKey('ble-profile-save-btn')));
        await tester.pumpAndSettle();

        // Scan nearby scales.
        await tester.tap(find.byKey(const ValueKey('ble-scale-scan-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('ble-device-${fitdays.id}')), findsOneWidget);
        expect(find.byKey(ValueKey('ble-device-${huawei3.id}')), findsOneWidget);

        // Tap encrypted Huawei Scale 3 -> shows encryption note.
        await tester.tap(find.byKey(ValueKey('ble-device-${huawei3.id}')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            locale.languageCode == 'en'
                ? 'This model uses encrypted HiLink pairing. Use Health sync instead.'
                : '该型号启用了 HiLink 加密握手，需配对密钥方可直读；建议通过系统健康同步。',
          ),
          findsOneWidget,
        );

        // Connect Fitdays -> emit unstable then locked reading with impedance & BIA fat%.
        await tester.ensureVisible(
          find.byKey(ValueKey('ble-device-${fitdays.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('ble-device-${fitdays.id}')));
        await tester.pump();
        await tester.pump();
        expect(transport.isConnected, isTrue);

        transport.emitReading(
          ScaleReading(
            kg: 66.8,
            stabilized: false,
            timestamp: DateTime(2026, 12, 19, 7, 30),
            family: BleScaleFamily.fitdaysIcomon,
          ),
        );
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ble-scale-weight-value')),
          find.byType(ListView),
          const Offset(0, 300),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('ble-scale-weight-value')),
              )
              .data,
          locale.languageCode == 'en' ? '66.80' : '133.60',
        );

        transport.emitReading(
          ScaleReading(
            kg: 66.6,
            impedanceOhm: 495,
            stabilized: true,
            timestamp: DateTime(2026, 12, 19, 7, 30),
            family: BleScaleFamily.fitdaysIcomon,
            rawHex: 'AC 02 1A 04 00 00 CA 00 01 EF',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('ble-scale-weight-value')),
              )
              .data,
          locale.languageCode == 'en' ? '66.60' : '133.20',
        );

        // Verify zero Han text leaks in English mode.
        if (locale.languageCode == 'en') {
          final han = RegExp(r'[\u4e00-\u9fff]');
          for (final t in tester.widgetList<Text>(find.byType(Text))) {
            final text = t.data ?? '';
            expect(
              han.hasMatch(text),
              isFalse,
              reason: 'Unexpected Han text in EN BleScalePage: $text',
            );
          }
        }

        // Save measurement -> verify exact kg, fat, and BIA extras persisted.
        await tester.ensureVisible(
          find.byKey(const ValueKey('ble-scale-save-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('ble-scale-save-btn')));
        await tester.pumpAndSettle();
        expect(saved, isNotNull);
        expect(saved!.records.length, 1);
        final rec = saved!.records.first;
        expect(rec.kg, 66.6);
        expect(rec.fat, isNotNull);
        expect(rec.extras['电阻抗'], '495 Ω');
        expect(rec.extras.containsKey('脂肪量'), isTrue);

        // Dismiss the save SnackBar before tapping the bottom diagnostics toggle.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Open diagnostics and copy.
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ble-scale-diag-toggle')),
          find.byType(ListView),
          const Offset(0, -300),
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('ble-scale-diag-toggle')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('ble-scale-diag-toggle')));
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ble-scale-diag-copy')),
          find.byType(ListView),
          const Offset(0, -300),
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('ble-scale-diag-copy')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('ble-scale-diag-copy')));
        await tester.pumpAndSettle();
        expect(copiedText, contains('RX ffb2'));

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
