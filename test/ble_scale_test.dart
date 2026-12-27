import 'dart:async';

import 'package:bodylog/ble_scale_auto_sheet.dart';
import 'package:bodylog/ble_scale_page.dart';
import 'package:bodylog/ble_scale_protocols.dart';
import 'package:bodylog/ble_scale_service.dart';
import 'package:bodylog/design.dart';
import 'package:bodylog/language.dart';
import 'package:bodylog/main.dart';
import 'package:bodylog/model.dart';
import 'package:bodylog/scale_bia.dart';
import 'package:bodylog/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBleScaleTransport implements BleScaleTransport {
  final List<BleDiscoveredScale> devicesToEmit;
  final List<String> diagLinesToEmit;
  final bool allowAutoWatch;
  final bool permissionsGranted;
  final StreamController<ScaleReading> _readingsController =
      StreamController<ScaleReading>.broadcast();
  final StreamController<BleDiscoveredScale> _watchController =
      StreamController<BleDiscoveredScale>.broadcast();
  bool isConnected = false;
  bool disconnected = false;
  bool stoppedScan = false;
  bool watchStarted = false;
  int requestPermissionCalls = 0;

  _FakeBleScaleTransport({
    required this.devicesToEmit,
    this.allowAutoWatch = true,
    this.permissionsGranted = true,
  }) : diagLinesToEmit = const ['SVC ffb0', 'RX ffb2 AC 02 1A 04 00 00 CA 00'];

  void emitReading(ScaleReading reading) {
    if (!_readingsController.isClosed) _readingsController.add(reading);
  }

  void emitWatchedDevice(BleDiscoveredScale device) {
    if (!_watchController.isClosed) _watchController.add(device);
  }

  Future<void> dispose() async {
    await _readingsController.close();
    await _watchController.close();
  }

  @override
  bool get supported => true;

  @override
  bool get supportsAutoWatch => allowAutoWatch;

  @override
  Future<bool> hasPermissions() async => permissionsGranted;

  @override
  Future<bool> requestPermissions() async {
    requestPermissionCalls++;
    return permissionsGranted;
  }

  @override
  Future<bool> isBluetoothOn() async => true;

  @override
  Stream<List<BleDiscoveredScale>> scan({
    Duration timeout = const Duration(seconds: 20),
  }) => Stream<List<BleDiscoveredScale>>.value(devicesToEmit);

  @override
  Stream<BleDiscoveredScale> watchForDevice(
    String deviceId, {
    BleScaleFamily? fallbackFamily,
    String? fallbackName,
  }) {
    watchStarted = true;
    return _watchController.stream;
  }

  @override
  Future<void> stopScan() async {
    stoppedScan = true;
  }

  @override
  Stream<ScaleReading> connectAndListen(
    BleDiscoveredScale device, {
    required BiaUserProfile profile,
    void Function()? onReady,
    void Function(String hexLine)? onDiagnosticPacket,
  }) {
    isConnected = true;
    for (final line in diagLinesToEmit) {
      onDiagnosticPacket?.call(line);
    }
    onReady?.call();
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
        name: 'JZ_Fitdays',
        serviceUuids: ['ffb0'],
        manufacturerData: {
          0x27AC: [0xB5, 0x15, 0xBA, 0xF0, 0xF2, 0xF8, 0x01],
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

    // 3b. Real captured JZ_Fitdays 20-byte AC 29 frames on 0xFFB2.
    final jzLive = parseFitdaysIcomonPacket(
      [
        0xAC, 0x29, 0x00, 0x69, 0x06, 0xE4, 0x02, 0x00, 0x05, 0x01,
        0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x73,
      ],
      now: now,
    );
    expect(jzLive?.kg, 67.3);
    expect(jzLive?.stabilized, isFalse);

    final jzLocked = parseFitdaysIcomonPacket(
      [
        0xAC, 0x29, 0x80, 0x69, 0x06, 0xB2, 0x02, 0x00, 0x05, 0x01,
        0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x61,
      ],
      now: now,
    );
    expect(jzLocked?.kg, 67.25);
    expect(jzLocked?.stabilized, isTrue);

    final jzSteppedOff = parseFitdaysIcomonPacket(
      [
        0xAC, 0x29, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x05, 0x01,
        0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD6, 0x62,
      ],
      now: now,
    );
    expect(jzSteppedOff, isNull);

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
    expect(
      extras.keys,
      containsAll([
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
        '标准体重',
        '肥胖等级',
        '体型',
      ]),
    );

    final female = estimateBodyComposition(
      weightKg: 55.0,
      heightCm: 165.0,
      impedanceOhm: 620,
      age: 28,
      isMale: false,
    );
    expect(female, isNotNull);
    expect(female!.fatPercent, inInclusiveRange(18.0, 34.0));

    // Real-world Fitdays calibration point (66.3 kg / 168 cm / 31y / male / 436 ohm)
    // should stay close to Fitdays' ~18.6% rather than under-estimating near 11%.
    final fitdaysRef = estimateBodyComposition(
      weightKg: 66.3,
      heightCm: 168.0,
      impedanceOhm: 436,
      age: 31,
      isMale: true,
    );
    expect(fitdaysRef, isNotNull);
    expect(fitdaysRef!.fatPercent, inInclusiveRange(17.5, 20.5));

    // Higher impedance monotonically increases estimated body fat without wild jumps.
    final higherImp = estimateBodyComposition(
      weightKg: 66.3,
      heightCm: 168.0,
      impedanceOhm: 520,
      age: 31,
      isMale: true,
    )!;
    expect(higherImp.fatPercent, greaterThan(fitdaysRef.fatPercent));
    expect(higherImp.fatPercent - fitdaysRef.fatPercent, lessThan(2.5));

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

  test('Fitdays AC 27/29 config packet checksum and stateful D5/D6/D7 session', () async {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final cfg = buildFitdaysAc27ConfigPacket(
      const BiaUserProfile(
        heightCm: 175,
        birthYear: 1994,
        isMale: true,
        currentWeightKg: 66.45,
        goalWeightKg: 65.0,
      ),
      now,
    );
    expect(cfg.length, 20);
    expect(cfg[0], 0xAC);
    expect(cfg[1], 0x27);
    expect(cfg[18], 0xD0);
    var sum = 0;
    for (var i = 2; i <= 16; i++) {
      sum = (sum + cfg[i]) & 0xff;
    }
    expect(cfg[19], sum);

    // Raw ADC 4266 at 66.45 kg -> ~500 Ω via legacy correction.
    expect(decodeFitdaysAc27Impedance(rawAdc: 4266, weightKg: 66.45), 500);
    expect(decodeFitdaysAc27Impedance(rawAdc: 0, weightKg: 66.45), isNull);

    final events = <ScaleReading>[];
    final session = FitdaysAc27Session(
      onReading: events.add,
      biaWaitTimeout: const Duration(milliseconds: 120),
    );
    addTearDown(session.dispose);

    // Live D5 (67.30 kg)
    session.handlePacket([
      0xAC, 0x29, 0x00, 0x69, 0x06, 0xE4, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x73,
    ]);
    expect(events.last.kg, 67.3);
    expect(events.last.stabilized, isFalse);
    expect(events.last.measuringImpedance, isFalse);

    // Locked D5 (66.45 kg = 0x010395 grams) -> waits for D6 impedance.
    session.handlePacket([
      0xAC, 0x29, 0x80, 0x01, 0x03, 0x95, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x00,
    ]);
    expect(events.last.kg, 66.45);
    expect(events.last.stabilized, isFalse);
    expect(events.last.measuringImpedance, isTrue);

    // D6 with raw ADC 4266 (0x10AA BE) -> ~500 Ω and stabilized = true.
    session.handlePacket([
      0xAC, 0x29, 0x01, 0x00, 0x10, 0xAA, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0xD6, 0x00,
    ]);
    expect(events.last.kg, 66.45);
    expect(events.last.stabilized, isTrue);
    expect(events.last.measuringImpedance, isFalse);
    expect(events.last.impedanceOhm, 500);
    expect(events.last.impedanceFailed, isFalse);

    // D7 heart rate enriches reading.
    session.handlePacket([
      0xAC, 0x29, 0x00, 0x48, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xD7, 0x00,
    ]);
    expect(events.last.heartRateBpm, 72);

    // Socks / no impedance D6 packet.
    events.clear();
    session.handlePacket([
      0xAC, 0x29, 0x00, 0x01, 0x03, 0x95, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x00,
    ]);
    session.handlePacket([
      0xAC, 0x29, 0x80, 0x01, 0x03, 0x95, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x00,
    ]);
    session.handlePacket([
      0xAC, 0x29, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xD6, 0x00,
    ]);
    expect(events.last.stabilized, isTrue);
    expect(events.last.impedanceOhm, isNull);
    expect(events.last.impedanceFailed, isTrue);

    // Timeout fallback emits stabilized weight-only if no D6 arrives.
    events.clear();
    session.handlePacket([
      0xAC, 0x29, 0x00, 0x01, 0x03, 0x95, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x00,
    ]);
    session.handlePacket([
      0xAC, 0x29, 0x80, 0x01, 0x03, 0x95, 0x02, 0x00, 0x05, 0x01,
      0x00, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x24, 0xD5, 0x00,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(events.last.stabilized, isTrue);
    expect(events.last.kg, 66.45);
    expect(events.last.impedanceOhm, isNull);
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

  test('BleScaleAutoController stays silent when unbound, disabled, or lacking permission', () async {
    SharedPreferences.setMockInitialValues({});
    var opened = false;
    final t1 = _FakeBleScaleTransport(devicesToEmit: const []);
    addTearDown(t1.dispose);
    final c1 = BleScaleAutoController(
      transport: t1,
      getBodyData: () => BodyData(height: 168),
      onSaveBodyData: (_) async => true,
      onOpenSheet: () => opened = true,
    );
    addTearDown(c1.dispose);
    await c1.startIfEligible();
    expect(t1.watchStarted, isFalse);
    expect(t1.requestPermissionCalls, 0);
    expect(opened, isFalse);

    // Bound scale, but autoWatchOnOpen = false.
    await const BleScaleSettings(
      savedDeviceId: 'F8:F2:F0:BA:15:B5',
      savedDeviceName: 'JZ_Fitdays',
      savedFamily: BleScaleFamily.fitdaysIcomon,
      autoWatchOnOpen: false,
    ).save();
    await c1.startIfEligible();
    expect(t1.watchStarted, isFalse);
    expect(t1.requestPermissionCalls, 0);

    // Bound scale + autoWatchOnOpen = true, but permission missing -> never prompts!
    await const BleScaleSettings(
      savedDeviceId: 'F8:F2:F0:BA:15:B5',
      savedDeviceName: 'JZ_Fitdays',
      savedFamily: BleScaleFamily.fitdaysIcomon,
      autoWatchOnOpen: true,
    ).save();
    final tNoPerm = _FakeBleScaleTransport(
      devicesToEmit: const [],
      permissionsGranted: false,
    );
    addTearDown(tNoPerm.dispose);
    final cNoPerm = BleScaleAutoController(
      transport: tNoPerm,
      getBodyData: () => BodyData(height: 168),
      onSaveBodyData: (_) async => true,
      onOpenSheet: () => opened = true,
    );
    addTearDown(cNoPerm.dispose);
    await cNoPerm.startIfEligible();
    expect(tNoPerm.watchStarted, isFalse);
    expect(tNoPerm.requestPermissionCalls, 0);
    expect(opened, isFalse);

    // Web/unsupported auto-watch platform -> never starts silent scan.
    final tNoAuto = _FakeBleScaleTransport(
      devicesToEmit: const [],
      allowAutoWatch: false,
    );
    addTearDown(tNoAuto.dispose);
    final cNoAuto = BleScaleAutoController(
      transport: tNoAuto,
      getBodyData: () => BodyData(height: 168),
      onSaveBodyData: (_) async => true,
      onOpenSheet: () => opened = true,
    );
    addTearDown(cNoAuto.dispose);
    await cNoAuto.startIfEligible();
    expect(tNoAuto.watchStarted, isFalse);
    expect(tNoAuto.requestPermissionCalls, 0);
    expect(opened, isFalse);
  });

  for (final locale in [const Locale('zh'), const Locale('en')]) {
    testWidgets(
      'BodyApp auto-connects bound JZ_Fitdays, animates weighing sheet, saves & closes on 320px (${locale.languageCode})',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1.0;

        SharedPreferences.setMockInitialValues({
          'bodylog.language': locale.languageCode,
        });
        await const BleScaleSettings(
          savedDeviceId: 'F8:F2:F0:BA:15:B5',
          savedDeviceName: 'JZ_Fitdays',
          savedFamily: BleScaleFamily.fitdaysIcomon,
          isMale: true,
          birthYear: 1994,
          autoSaveOnLock: false,
          autoWatchOnOpen: true,
        ).save();
        await BodyStore().save(
          BodyData(
            jin: true,
            height: 168,
            goal: 65.0,
            records: [
              Measurement(
                id: 'prev-1',
                time: DateTime(2026, 12, 18, 8, 0),
                kg: 67.6,
              ),
            ],
          ),
        );

        final device = const BleDiscoveredScale(
          id: 'F8:F2:F0:BA:15:B5',
          name: 'JZ_Fitdays',
          rssi: -54,
          match: ScaleDeviceMatch(
            family: BleScaleFamily.fitdaysIcomon,
            brandLabel: 'Fitdays / 沃莱',
          ),
          serviceUuids: ['ffb0'],
        );
        final transport = _FakeBleScaleTransport(devicesToEmit: [device]);
        addTearDown(transport.dispose);

        await tester.pumpWidget(BodyApp(bleScaleTransport: transport));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(transport.watchStarted, isTrue);
        expect(transport.requestPermissionCalls, 0);

        // Scale wakes up and connects silently — sheet stays closed until kg > 0.
        transport.emitWatchedDevice(device);
        await tester.pump(const Duration(milliseconds: 100));
        expect(transport.isConnected, isTrue);
        expect(
          find.byKey(const ValueKey('ble-auto-weight-value')),
          findsNothing,
        );

        // First live reading pops up the animated weighing sheet.
        transport.emitReading(
          ScaleReading(
            kg: 67.35,
            stabilized: false,
            timestamp: DateTime(2026, 12, 19, 8, 0),
            family: BleScaleFamily.fitdaysIcomon,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('ble-auto-weight-value')))
              .data,
          locale.languageCode == 'en' ? '67.35' : '134.70',
        );

        // Locked reading with impedance settles ring & reveals delta + BIA chips.
        transport.emitReading(
          ScaleReading(
            kg: 67.25,
            impedanceOhm: 495,
            stabilized: true,
            timestamp: DateTime(2026, 12, 19, 8, 0),
            family: BleScaleFamily.fitdaysIcomon,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('ble-auto-weight-value')))
              .data,
          locale.languageCode == 'en' ? '67.25' : '134.50',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('ble-auto-delta-badge')))
              .data,
          locale.languageCode == 'en' ? '-0.3 kg vs last' : '较上次 -0.7 斤',
        );

        if (locale.languageCode == 'en') {
          final han = RegExp(r'[\u4e00-\u9fff]');
          for (final t in tester.widgetList<Text>(
            find.descendant(
              of: find.byType(BleWeighingSheet),
              matching: find.byType(Text),
            ),
          )) {
            final text = t.data ?? '';
            expect(
              han.hasMatch(text),
              isFalse,
              reason: 'Unexpected Han text in EN BleWeighingSheet: $text',
            );
          }
        }

        await tester.tap(find.byKey(const ValueKey('ble-auto-save-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ble-auto-done-btn')),
          findsOneWidget,
        );
        final savedData = await BodyStore().load();
        expect(savedData.records.length, 2);
        expect(savedData.records.last.kg, 67.25);

        await tester.tap(find.byKey(const ValueKey('ble-auto-done-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ble-auto-weight-value')),
          findsNothing,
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

  testWidgets('autoSaveOnLock saves immediately and Undo removes the record', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await const BleScaleSettings(
      savedDeviceId: 'F8:F2:F0:BA:15:B5',
      savedDeviceName: 'JZ_Fitdays',
      savedFamily: BleScaleFamily.fitdaysIcomon,
      autoSaveOnLock: true,
      autoWatchOnOpen: true,
    ).save();

    final device = const BleDiscoveredScale(
      id: 'F8:F2:F0:BA:15:B5',
      name: 'JZ_Fitdays',
      rssi: -50,
      match: ScaleDeviceMatch(
        family: BleScaleFamily.fitdaysIcomon,
        brandLabel: 'Fitdays / 沃莱',
      ),
    );
    final transport = _FakeBleScaleTransport(devicesToEmit: [device]);
    addTearDown(transport.dispose);

    BodyData storeData = BodyData(height: 168, jin: true);
    late final BleScaleAutoController ctrl;
    ctrl = BleScaleAutoController(
      transport: transport,
      getBodyData: () => storeData,
      onSaveBodyData: (next) async {
        storeData = next;
        return true;
      },
      onOpenSheet: () {},
    );
    addTearDown(ctrl.dispose);

    await ctrl.startIfEligible();
    transport.emitWatchedDevice(device);
    await tester.pump();
    transport.emitReading(
      ScaleReading(
        kg: 67.25,
        stabilized: true,
        timestamp: DateTime(2026, 12, 19, 8, 5),
        family: BleScaleFamily.fitdaysIcomon,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(ctrl.phase, BleScaleAutoPhase.saved);
    expect(storeData.records.length, 1);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: appleTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: BleWeighingSheet(
            controller: ctrl,
            getBodyData: () => storeData,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ble-auto-undo-btn')));
    await tester.pumpAndSettle();
    expect(storeData.records, isEmpty);
    expect(ctrl.phase, BleScaleAutoPhase.locked);
  });

  testWidgets('BleScalePage toggles auto-watch and unbinds saved scale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await const BleScaleSettings(
      savedDeviceId: 'F8:F2:F0:BA:15:B5',
      savedDeviceName: 'JZ_Fitdays',
      savedFamily: BleScaleFamily.fitdaysIcomon,
      autoWatchOnOpen: true,
    ).save();

    final transport = _FakeBleScaleTransport(devicesToEmit: const []);
    addTearDown(transport.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: appleTheme(brightness: Brightness.dark),
        home: BleScalePage(
          initial: BodyData(height: 168, jin: true),
          onSave: (_) async => true,
          transport: transport,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ble-scale-autowatch-switch')));
    await tester.pumpAndSettle();
    final afterToggle = await BleScaleSettings.load();
    expect(afterToggle.autoWatchOnOpen, isFalse);

    await tester.tap(find.byKey(const ValueKey('ble-scale-unbind-btn')));
    await tester.pumpAndSettle();
    final afterUnbind = await BleScaleSettings.load();
    expect(afterUnbind.savedDeviceId, isNull);
    expect(find.byKey(const ValueKey('ble-scale-unbind-btn')), findsNothing);
  });

  for (final locale in ['zh', 'en']) {
    testWidgets(
      '$locale body profile syncs bidirectionally between Settings and BleScalePage',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final currentYear = DateTime.now().year;
        SharedPreferences.setMockInitialValues({LanguageStore.key: locale});
        final transport = _FakeBleScaleTransport(
          devicesToEmit: const [],
          allowAutoWatch: false,
        );
        addTearDown(transport.dispose);

        await tester.pumpWidget(BodyApp(bleScaleTransport: transport));
        await tester.pumpAndSettle();

        // Open Settings tab and edit body profile.
        await tester.tap(find.text(locale == 'zh' ? '设置' : 'Settings'));
        await tester.pumpAndSettle();

        final profileTile = find.text(
          locale == 'zh' ? '身高与目标体重' : 'Height and goal weight',
        );
        await tester.scrollUntilVisible(
          profileTile,
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(profileTile);
        await tester.pumpAndSettle();
        await tester.tap(profileTile);
        await tester.pumpAndSettle();

        final formFields = find.byType(TextFormField);
        await tester.enterText(formFields.first, '178');
        await tester.enterText(formFields.last, '70');
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('profile-sex-segment')),
            matching: find.text(locale == 'zh' ? '男' : 'Male'),
          ),
        );
        await tester.enterText(
          find.byKey(const ValueKey('profile-birthyear')),
          '1994',
        );
        await tester.tap(find.byKey(const ValueKey('form-submit')));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));

        final afterSettingsBody = await BodyStore().load();
        final afterSettingsBle = await BleScaleSettings.load();
        expect(afterSettingsBody.height, 178);
        expect(afterSettingsBody.isMale, isTrue);
        expect(afterSettingsBody.birthYear, 1994);
        expect(afterSettingsBle.isMale, isTrue);
        expect(afterSettingsBle.birthYear, 1994);

        final age1994 = currentYear - 1994;
        expect(
          find.text(
            locale == 'zh'
                ? '178 cm · 70.0 kg · 男 · $age1994 岁'
                : '178 cm · 70.0 kg · Male · $age1994 years',
          ),
          findsOneWidget,
        );

        // Open BleScalePage and verify it reflects Settings profile.
        final bleEntry = find.text(
          locale == 'zh' ? '蓝牙体脂秤' : 'Bluetooth Smart Scale',
        );
        await tester.scrollUntilVisible(
          bleEntry,
          -160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(bleEntry);
        await tester.pumpAndSettle();
        await tester.tap(bleEntry);
        await tester.pumpAndSettle();

        final bleProfileTile = find.byKey(const ValueKey('ble-profile-tile'));
        await tester.dragUntilVisible(
          bleProfileTile,
          find.byType(ListView),
          const Offset(0, -200),
        );
        await tester.ensureVisible(bleProfileTile);
        await tester.pumpAndSettle();

        expect(
          find.text(
            locale == 'zh'
                ? '178 cm · 男 · $age1994 岁'
                : '178 cm · Male · $age1994 years',
          ),
          findsOneWidget,
        );

        if (locale == 'en') {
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

        // Edit in BleScalePage: change height, switch sex to female, clear birthYear.
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ble-profile-tile')),
          find.byType(ListView),
          const Offset(0, -200),
        );
        await tester.tap(find.byKey(const ValueKey('ble-profile-tile')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('ble-profile-height')),
          '165',
        );
        await tester.tap(find.text(locale == 'zh' ? '女' : 'Female'));
        await tester.enterText(
          find.byKey(const ValueKey('ble-profile-birthyear')),
          '',
        );
        await tester.tap(find.byKey(const ValueKey('ble-profile-save-btn')));
        await tester.pumpAndSettle();

        final afterBleBody = await BodyStore().load();
        final afterBleSettings = await BleScaleSettings.load();
        expect(afterBleBody.height, 165);
        expect(afterBleBody.isMale, isFalse);
        expect(afterBleBody.birthYear, isNull);
        expect(afterBleSettings.isMale, isFalse);
        expect(afterBleSettings.birthYear, isNull);

        // Pop back to Settings and verify UI immediately synced.
        await tester.tap(find.byTooltip(locale == 'zh' ? '返回' : 'Back'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          profileTile,
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(profileTile);
        await tester.pumpAndSettle();
        expect(
          find.text(
            locale == 'zh'
                ? '165 cm · 70.0 kg · 女'
                : '165 cm · 70.0 kg · Female',
          ),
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

  testWidgets('BodyApp migrates legacy BleScaleSettings sex and birthYear into BodyData', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({LanguageStore.key: 'zh'});
    await const BleScaleSettings(isMale: false, birthYear: 1996).save();
    final transport = _FakeBleScaleTransport(
      devicesToEmit: const [],
      allowAutoWatch: false,
    );
    addTearDown(transport.dispose);

    await tester.pumpWidget(BodyApp(bleScaleTransport: transport));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));

    final migrated = await BodyStore().load();
    expect(migrated.isMale, isFalse);
    expect(migrated.birthYear, 1996);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final profileTile = find.text('身高与目标体重');
    await tester.scrollUntilVisible(
      profileTile,
      160,
      scrollable: find.byType(Scrollable).last,
    );
    final age1996 = DateTime.now().year - 1996;
    expect(find.text('170 cm · 65.0 kg · 女 · $age1996 岁'), findsOneWidget);
  });
}
