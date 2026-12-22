import 'dart:async';
import 'scale_bia.dart';

enum BleScaleFamily {
  standardGatt,
  xiaomi,
  fitdaysIcomon,
  qnScale,
  yunmai,
  huaweiHonor,
  unknown,
}

class ScaleReading {
  final double kg;
  final double? fatPercent;
  final int? impedanceOhm;
  final bool stabilized;
  final bool measuringImpedance;
  final bool impedanceFailed;
  final int? heartRateBpm;
  final DateTime timestamp;
  final BleScaleFamily family;
  final String? rawHex;

  const ScaleReading({
    required this.kg,
    this.fatPercent,
    this.impedanceOhm,
    required this.stabilized,
    this.measuringImpedance = false,
    this.impedanceFailed = false,
    this.heartRateBpm,
    required this.timestamp,
    required this.family,
    this.rawHex,
  });
}

class ScaleDeviceMatch {
  final BleScaleFamily family;
  final String brandLabel;
  final bool passiveAdvertisementOnly;
  final bool requiresEncryptionKey;
  final String? encryptionNote;

  const ScaleDeviceMatch({
    required this.family,
    required this.brandLabel,
    this.passiveAdvertisementOnly = false,
    this.requiresEncryptionKey = false,
    this.encryptionNote,
  });

  bool get isSupported => family != BleScaleFamily.unknown;
}

class BleScaleGattProfile {
  final List<String> serviceUuids;
  final List<String> notifyCharUuids;
  final List<String> writeCharUuids;

  const BleScaleGattProfile({
    required this.serviceUuids,
    required this.notifyCharUuids,
    this.writeCharUuids = const [],
  });
}

const gattProfilesByFamily = <BleScaleFamily, BleScaleGattProfile>{
  BleScaleFamily.standardGatt: BleScaleGattProfile(
    serviceUuids: ['181d', '181b'],
    notifyCharUuids: ['2a9d', '2a9c'],
  ),
  BleScaleFamily.fitdaysIcomon: BleScaleGattProfile(
    serviceUuids: ['ffb0', 'fff0', 'ffe0', '181d', '181b'],
    notifyCharUuids: ['ffb2', 'ffb3', 'fff1', 'ffe1', '2a9d', '2a9c'],
    writeCharUuids: ['ffb1', 'ffb4', 'fff2', 'ffe2'],
  ),
  BleScaleFamily.qnScale: BleScaleGattProfile(
    serviceUuids: ['ffe0', 'fff0', '181d', '181b'],
    notifyCharUuids: ['ffe1', 'fff1', '2a9d', '2a9c'],
    writeCharUuids: ['ffe3', 'fff2', 'fff3', 'ffe2'],
  ),
  BleScaleFamily.yunmai: BleScaleGattProfile(
    serviceUuids: ['ffe0', 'ffe5', '181d', '181b'],
    notifyCharUuids: ['ffe4', '2a9d', '2a9c'],
    writeCharUuids: ['ffe9'],
  ),
  BleScaleFamily.huaweiHonor: BleScaleGattProfile(
    serviceUuids: ['faa0', '181d', '181b'],
    notifyCharUuids: ['faa1', 'faa2', '2a9d', '2a9c'],
    writeCharUuids: ['faa1', 'faa3'],
  ),
};

String normalizeBleUuid(String uuid) {
  final lower = uuid.trim().toLowerCase();
  final match = RegExp(
    r'^0000([0-9a-f]{4})-0000-1000-8000-00805f9b34fb$',
  ).firstMatch(lower);
  if (match != null) return match.group(1)!;
  return lower;
}

String bytesToHex(List<int> bytes) => bytes
    .map((b) => (b & 0xff).toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(' ');

ScaleDeviceMatch identifyBleScale({
  required String name,
  required List<String> serviceUuids,
  required Map<int, List<int>> manufacturerData,
  required Map<String, List<int>> serviceData,
}) {
  final upper = name.trim().toUpperCase();
  final lower = name.trim().toLowerCase();
  final services = serviceUuids.map(normalizeBleUuid).toSet();
  final dataServices = serviceData.keys.map(normalizeBleUuid).toSet();
  final allServices = {...services, ...dataServices};

  // 1. Xiaomi (passive broadcast for Mi Scale 1/2 & Body Comp 2; encrypted S400).
  final isXiaomiS400 =
      upper.contains('S400') || upper.contains('XMTZC05HM');
  final isXiaomiName =
      upper.contains('MIBCS') ||
      upper.contains('MIBFS') ||
      upper.contains('MI_SCALE') ||
      upper.contains('MI SCALE') ||
      upper.contains('XMTZC') ||
      isXiaomiS400;
  final hasXiaomiServiceData =
      (dataServices.contains('181d') &&
          (serviceData.entries
                  .firstWhere(
                    (e) => normalizeBleUuid(e.key) == '181d',
                    orElse: () => const MapEntry('', []),
                  )
                  .value
                  .length ==
              10)) ||
      (dataServices.contains('181b') &&
          (serviceData.entries
                  .firstWhere(
                    (e) => normalizeBleUuid(e.key) == '181b',
                    orElse: () => const MapEntry('', []),
                  )
                  .value
                  .length ==
              13));
  if (isXiaomiName || hasXiaomiServiceData) {
    if (isXiaomiS400) {
      return const ScaleDeviceMatch(
        family: BleScaleFamily.xiaomi,
        brandLabel: '小米 S400',
        passiveAdvertisementOnly: true,
        requiresEncryptionKey: true,
        encryptionNote:
            '该型号广播已启用加密，暂无法直接明文读取；建议通过系统健康同步历史记录。',
      );
    }
    return const ScaleDeviceMatch(
      family: BleScaleFamily.xiaomi,
      brandLabel: '小米',
      passiveAdvertisementOnly: true,
    );
  }

  // 2. Huawei / Honor.
  final isHuaweiEncrypted =
      upper.contains('HEM-B19') ||
      upper.contains('HAG-B19') ||
      upper.contains('SCALE 3') ||
      upper.contains('CH18');
  final isHuaweiHonorName =
      isHuaweiEncrypted ||
      lower.contains('huawei') ||
      lower.contains('honor') ||
      upper.contains('AH100') ||
      upper.contains('CH100') ||
      lower.contains('body fat scale');
  if (allServices.contains('faa0') || isHuaweiHonorName) {
    if (isHuaweiEncrypted) {
      return const ScaleDeviceMatch(
        family: BleScaleFamily.huaweiHonor,
        brandLabel: '华为 / 荣耀',
        requiresEncryptionKey: true,
        encryptionNote:
            '该型号启用了 HiLink 加密握手，需配对密钥方可直读；建议通过系统健康同步。',
      );
    }
    return const ScaleDeviceMatch(
      family: BleScaleFamily.huaweiHonor,
      brandLabel: '华为 / 荣耀',
    );
  }

  // 3. Yunmai (M1301/M1302/M1303, 0xFFE5 + 0xFFE0).
  final isYunmaiName =
      lower.contains('yunmai') ||
      upper.contains('M1301') ||
      upper.contains('M1302') ||
      upper.contains('M1303') ||
      upper.startsWith('YM-');
  if (isYunmaiName ||
      (allServices.contains('ffe5') && allServices.contains('ffe0'))) {
    return const ScaleDeviceMatch(
      family: BleScaleFamily.yunmai,
      brandLabel: '云麦',
    );
  }

  // 4. QNScale / Renpho / FitIndex / Arboleaf / Kamtron.
  final isQnName =
      lower.contains('qn-scale') ||
      lower.contains('renpho') ||
      lower.contains('es-cs') ||
      lower.contains('es-26') ||
      lower.contains('es-30') ||
      lower.contains('fitindex') ||
      lower.contains('arboleaf') ||
      lower.contains('kamtron');
  if (isQnName) {
    return const ScaleDeviceMatch(
      family: BleScaleFamily.qnScale,
      brandLabel: '轻牛 / Renpho',
    );
  }

  // 5. Fitdays / ICOMON / Lefu / Chipsea / Ailink / Elink.
  final isFitdaysName =
      lower.contains('fitdays') ||
      lower.contains('icomon') ||
      lower.contains('swan') ||
      lower.contains('hutbit') ||
      lower.startsWith('if_') ||
      lower.contains('lefu') ||
      lower.contains('my_scale') ||
      lower.contains('chipsea') ||
      lower.contains('ailink') ||
      lower.contains('elink');
  if (allServices.contains('ffb0') ||
      manufacturerData.keys.any((id) => id == 0x02AC || (id & 0xff) == 0xAC) ||
      isFitdaysName) {
    return const ScaleDeviceMatch(
      family: BleScaleFamily.fitdaysIcomon,
      brandLabel: 'Fitdays / 沃莱',
    );
  }

  // 6. Standard BLE SIG GATT weight / body composition services.
  if (allServices.contains('181d') || allServices.contains('181b')) {
    return const ScaleDeviceMatch(
      family: BleScaleFamily.standardGatt,
      brandLabel: '标准蓝牙秤',
    );
  }

  // Generic vendor scale heuristics on FFE0 / FFF0 only when name suggests a scale.
  if ((allServices.contains('ffe0') || allServices.contains('fff0')) &&
      (lower.contains('scale') || lower.contains('weight') || lower.contains('fat'))) {
    return const ScaleDeviceMatch(
      family: BleScaleFamily.qnScale,
      brandLabel: '轻牛 / Renpho',
    );
  }

  return const ScaleDeviceMatch(
    family: BleScaleFamily.unknown,
    brandLabel: '未知设备',
  );
}

int _u16le(List<int> b, int offset) =>
    (b[offset] & 0xff) | ((b[offset + 1] & 0xff) << 8);

int _u16be(List<int> b, int offset) =>
    ((b[offset] & 0xff) << 8) | (b[offset + 1] & 0xff);

bool _plausibleKg(double kg) => kg.isFinite && kg >= 10.0 && kg <= 300.0;

/// Bluetooth SIG Weight Measurement (0x2A9D).
ScaleReading? parseStandardWeightMeasurement(
  List<int> bytes, {
  DateTime? now,
}) {
  if (bytes.length < 3) return null;
  final flags = bytes[0] & 0xff;
  final isImperial = (flags & 0x01) != 0;
  final raw = _u16le(bytes, 1);
  final kg = isImperial ? (raw * 0.01) * 0.45359237 : raw * 0.005;
  if (!_plausibleKg(kg)) return null;

  var offset = 3;
  DateTime timestamp = now ?? DateTime.now();
  if ((flags & 0x02) != 0 && bytes.length >= offset + 7) {
    final year = _u16le(bytes, offset);
    final month = bytes[offset + 2];
    final day = bytes[offset + 3];
    final hour = bytes[offset + 4];
    final minute = bytes[offset + 5];
    final second = bytes[offset + 6];
    if (year >= 2000 && year <= 2100 && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      timestamp = DateTime(year, month, day, hour.clamp(0, 23), minute.clamp(0, 59), second.clamp(0, 59));
    }
    offset += 7;
  }

  return ScaleReading(
    kg: double.parse(kg.toStringAsFixed(2)),
    stabilized: true,
    timestamp: timestamp,
    family: BleScaleFamily.standardGatt,
    rawHex: bytesToHex(bytes),
  );
}

/// Bluetooth SIG Body Composition Measurement (0x2A9C).
ScaleReading? parseStandardBodyComposition(
  List<int> bytes, {
  DateTime? now,
}) {
  if (bytes.length < 4) return null;
  final flags = _u16le(bytes, 0);
  final isImperial = (flags & 0x01) != 0;
  final rawFat = _u16le(bytes, 2);
  final fatPercent = rawFat * 0.1;
  var offset = 4;

  if ((flags & 0x02) != 0) offset += 7; // timestamp
  if ((flags & 0x04) != 0) offset += 1; // user id
  if ((flags & 0x08) != 0) offset += 2; // basal metabolism
  if ((flags & 0x10) != 0) offset += 2; // muscle percentage
  if ((flags & 0x20) != 0) offset += 2; // muscle mass
  if ((flags & 0x40) != 0) offset += 2; // fat free mass
  if ((flags & 0x80) != 0) offset += 2; // soft lean mass
  if ((flags & 0x100) != 0) offset += 2; // body water mass

  int? impedanceOhm;
  if ((flags & 0x200) != 0 && bytes.length >= offset + 2) {
    final imp = (_u16le(bytes, offset) * 0.1).round();
    if (imp >= 150 && imp <= 1800) impedanceOhm = imp;
    offset += 2;
  }

  double? kg;
  if ((flags & 0x400) != 0 && bytes.length >= offset + 2) {
    final rawWeight = _u16le(bytes, offset);
    final candidate = isImperial ? (rawWeight * 0.01) * 0.45359237 : rawWeight * 0.005;
    if (_plausibleKg(candidate)) kg = double.parse(candidate.toStringAsFixed(2));
  }
  if (kg == null) return null;

  return ScaleReading(
    kg: kg,
    fatPercent: fatPercent > 0 && fatPercent < 90 ? double.parse(fatPercent.toStringAsFixed(1)) : null,
    impedanceOhm: impedanceOhm,
    stabilized: true,
    timestamp: now ?? DateTime.now(),
    family: BleScaleFamily.standardGatt,
    rawHex: bytesToHex(bytes),
  );
}

/// Xiaomi Mi Scale v1/v2 (0x181D 10-byte) and Mi Body Composition 2 (0x181B 13-byte).
ScaleReading? parseXiaomiAdvertisement({
  required Map<String, List<int>> serviceData,
  Map<int, List<int>> manufacturerData = const {},
  DateTime? now,
}) {
  for (final entry in serviceData.entries) {
    final uuid = normalizeBleUuid(entry.key);
    final bytes = entry.value;
    if (uuid == '181b' && bytes.length >= 13) {
      final ctrl0 = bytes[0] & 0xff;
      final ctrl1 = bytes[1] & 0xff;
      final removed = (ctrl1 & 0x80) != 0;
      if (removed) return null;
      final stabilized = (ctrl1 & 0x20) != 0;
      final hasImpedance = (ctrl1 & 0x02) != 0;
      final isImperial = (ctrl0 & 0x01) != 0;
      final isJin = (ctrl0 & 0x10) != 0;

      final rawImp = _u16le(bytes, 9);
      final rawWeight = _u16le(bytes, 11);
      final kg =
          isImperial
              ? (rawWeight * 0.01) * 0.45359237
              : isJin
              ? (rawWeight * 0.01) * 0.5
              : rawWeight / 200.0;
      if (!_plausibleKg(kg)) return null;

      return ScaleReading(
        kg: double.parse(kg.toStringAsFixed(2)),
        impedanceOhm: hasImpedance && rawImp >= 150 && rawImp <= 1800 ? rawImp : null,
        stabilized: stabilized,
        timestamp: now ?? DateTime.now(),
        family: BleScaleFamily.xiaomi,
        rawHex: bytesToHex(bytes),
      );
    }

    if (uuid == '181d' && bytes.length >= 10) {
      final flags = bytes[0] & 0xff;
      final removed = (flags & 0x80) != 0;
      if (removed) return null;
      final stabilized = (flags & 0x20) != 0;
      final isImperial = (flags & 0x01) != 0;
      final isJin = (flags & 0x10) != 0;
      final rawWeight = _u16le(bytes, 1);
      final kg =
          isImperial
              ? (rawWeight * 0.01) * 0.45359237
              : isJin
              ? (rawWeight * 0.01) * 0.5
              : rawWeight / 200.0;
      if (!_plausibleKg(kg)) return null;

      return ScaleReading(
        kg: double.parse(kg.toStringAsFixed(2)),
        stabilized: stabilized,
        timestamp: now ?? DateTime.now(),
        family: BleScaleFamily.xiaomi,
        rawHex: bytesToHex(bytes),
      );
    }
  }
  return null;
}

/// Fitdays / ICOMON broadcast advertisement parser (company ID 0x02AC).
ScaleReading? parseFitdaysAdvertisement(
  Map<int, List<int>> manufacturerData, {
  DateTime? now,
}) {
  final bytes = manufacturerData[0x02AC];
  if (bytes == null || bytes.length < 4) return null;
  final rawBe = _u16be(bytes, 0);
  final rawLe = _u16le(bytes, 0);
  final candidates = [rawBe / 100.0, rawBe / 10.0, rawLe / 100.0, rawLe / 10.0];
  for (final kg in candidates) {
    if (_plausibleKg(kg)) {
      return ScaleReading(
        kg: double.parse(kg.toStringAsFixed(2)),
        stabilized: false,
        timestamp: now ?? DateTime.now(),
        family: BleScaleFamily.fitdaysIcomon,
        rawHex: bytesToHex(bytes),
      );
    }
  }
  return null;
}

/// Fitdays / ICOMON / Lefu GATT notification parser (0xFFB2 / 0xFFB3 / 0xFFF1).
ScaleReading? parseFitdaysIcomonPacket(
  List<int> bytes, {
  DateTime? now,
}) {
  if (bytes.length < 6) return null;
  final b0 = bytes[0] & 0xff;
  final b1 = bytes[1] & 0xff;

  // 20-byte ICOMON / Fitdays AC 27 / AC 29 frames (e.g. JZ_Fitdays on 0xFFB2):
  // byte 18: packet type (0xD5 weight, 0xD6 impedance, 0xD7 HR, 0xD0 balance, 0xD8 history).
  if (b0 == 0xAC && bytes.length == 20) {
    final pktType = bytes[18] & 0xff;
    if (pktType == 0xD0 ||
        pktType == 0xD6 ||
        pktType == 0xD7 ||
        pktType == 0xD8) {
      return null;
    }
    if (pktType == 0xD5) {
      final raw24 =
          ((bytes[3] & 0xff) << 16) |
          ((bytes[4] & 0xff) << 8) |
          (bytes[5] & 0xff);
      final grams = raw24 & 0x03FFFF;
      final kg = grams / 1000.0;
      if (!_plausibleKg(kg)) return null;
      final stabilized = (bytes[2] & 0x80) != 0;
      return ScaleReading(
        kg: double.parse(kg.toStringAsFixed(2)),
        stabilized: stabilized,
        timestamp: now ?? DateTime.now(),
        family: BleScaleFamily.fitdaysIcomon,
        rawHex: bytesToHex(bytes),
      );
    }
  }

  // Other 16..19 byte ICOMON / Fitdays frames:
  if (b0 == 0xAC && bytes.length >= 16) {
    final raw24 =
        ((bytes[3] & 0xff) << 16) |
        ((bytes[4] & 0xff) << 8) |
        (bytes[5] & 0xff);
    final grams = raw24 & 0x03FFFF;
    final kg = grams / 1000.0;
    if (!_plausibleKg(kg)) return null;
    final stabilized = (bytes[2] & 0x80) != 0;
    int? imp;
    for (final offset in const [12, 14]) {
      if (bytes.length >= offset + 2) {
        final rawImp = _u16be(bytes, offset);
        if (rawImp >= 150 && rawImp <= 1800) {
          imp = rawImp;
          break;
        }
        final scaledImp = (rawImp / 10.0).round();
        if (rawImp > 1800 && scaledImp >= 150 && scaledImp <= 1800) {
          imp = scaledImp;
          break;
        }
      }
    }
    return ScaleReading(
      kg: double.parse(kg.toStringAsFixed(2)),
      impedanceOhm: imp,
      stabilized: stabilized,
      timestamp: now ?? DateTime.now(),
      family: BleScaleFamily.fitdaysIcomon,
      rawHex: bytesToHex(bytes),
    );
  }

  // AC 02 / AC 03 streaming & locked frames (ICOMON 8-byte / extended frames).
  if (b0 == 0xAC && (b1 == 0x02 || b1 == 0x03) && bytes.length >= 6) {
    final status = bytes.length >= 7 ? (bytes[6] & 0xff) : 0;
    final stabilized = status == 0xCA || (bytes.length >= 6 && (bytes[5] & 0xff) == 0xCA);
    final rawBe = _u16be(bytes, 2);
    final kg = _plausibleKg(rawBe / 100.0) ? rawBe / 100.0 : rawBe / 10.0;
    if (!_plausibleKg(kg)) return null;
    int? imp;
    if (bytes.length >= 10) {
      final candidateImp = _u16be(bytes, 8);
      if (candidateImp >= 150 && candidateImp <= 1800) imp = candidateImp;
    }
    return ScaleReading(
      kg: double.parse(kg.toStringAsFixed(2)),
      impedanceOhm: imp,
      stabilized: stabilized,
      timestamp: now ?? DateTime.now(),
      family: BleScaleFamily.fitdaysIcomon,
      rawHex: bytesToHex(bytes),
    );
  }

  // A2 / A7 multi-metric record packets on 0xFFB3.
  if ((b0 == 0xA2 || b0 == 0xA7) && bytes.length >= 8) {
    final rawWeight = _u16be(bytes, 2);
    final kg = _plausibleKg(rawWeight / 100.0) ? rawWeight / 100.0 : rawWeight / 10.0;
    if (!_plausibleKg(kg)) return null;
    int? imp;
    if (bytes.length >= 6) {
      final candidateImp = _u16be(bytes, 4);
      if (candidateImp >= 150 && candidateImp <= 1800) imp = candidateImp;
    }
    return ScaleReading(
      kg: double.parse(kg.toStringAsFixed(2)),
      impedanceOhm: imp,
      stabilized: true,
      timestamp: now ?? DateTime.now(),
      family: BleScaleFamily.fitdaysIcomon,
      rawHex: bytesToHex(bytes),
    );
  }

  // Classic 8-byte ICOMON frame where byte 5/6 carries status (0xCE live, 0xCA final).
  if (bytes.length >= 8) {
    final s5 = bytes[5] & 0xff;
    final s6 = bytes[6] & 0xff;
    if (s5 == 0xCE || s5 == 0xCA || s6 == 0xCE || s6 == 0xCA) {
      final stabilized = s5 == 0xCA || s6 == 0xCA;
      final raw = _u16be(bytes, 2);
      final kg = _plausibleKg(raw / 100.0) ? raw / 100.0 : raw / 10.0;
      if (!_plausibleKg(kg)) return null;
      return ScaleReading(
        kg: double.parse(kg.toStringAsFixed(2)),
        stabilized: stabilized,
        timestamp: now ?? DateTime.now(),
        family: BleScaleFamily.fitdaysIcomon,
        rawHex: bytesToHex(bytes),
      );
    }
  }

  return null;
}

List<int> buildFitdaysHandshakePacket(BiaUserProfile profile, DateTime now) {
  final age = (profile.ageAt(now) ?? 28).clamp(10, 99);
  final height = profile.heightCm.round().clamp(90, 230);
  final sex = (profile.isMale ?? true) ? 1 : 2;
  final payload = <int>[0xAC, 0x02, 0xFE, 0x01, sex, age, height, 0x00];
  var sum = 0;
  for (var i = 2; i < 7; i++) {
    sum = (sum + payload[i]) & 0xff;
  }
  payload[7] = sum;
  return payload;
}

List<int> buildFitdaysUnitPacket() => const [0xAC, 0x02, 0xFE, 0x06, 0x00, 0x00, 0x00, 0x06];

/// Builds the 20-byte user/time config packet for Fitdays / ICOMON 0x27AC scales
/// (service 0xFFB0, write 0xFFB1, notify 0xFFB2). Checksum sums bytes [2..16].
List<int> buildFitdaysAc27ConfigPacket(
  BiaUserProfile profile,
  DateTime now, {
  int deviceType = 0x27,
}) {
  final sec = now.millisecondsSinceEpoch ~/ 1000;
  final heightCm = profile.heightCm.round().clamp(90, 230);
  final age = (profile.ageAt(now) ?? 28).clamp(10, 99);
  final sex = profile.isMale == false ? 0x02 : 0x01;
  final initW = ((profile.currentWeightKg ?? 65.0) * 100.0).ceil().clamp(
    1000,
    30000,
  );
  final goalW =
      ((profile.goalWeightKg ?? profile.currentWeightKg ?? 65.0) * 100.0)
          .ceil()
          .clamp(1000, 30000);
  final pkt = <int>[
    0xAC,
    deviceType & 0xff,
    (sec >> 24) & 0xff,
    (sec >> 16) & 0xff,
    (sec >> 8) & 0xff,
    sec & 0xff,
    0x04,
    0x00, // unit: kg
    0x01, // scale user slot
    heightCm & 0xff,
    (initW >> 8) & 0xff,
    initW & 0xff,
    age & 0xff,
    sex,
    (goalW >> 8) & 0xff,
    goalW & 0xff,
    0x03,
    0x00,
    0xD0,
    0x00,
  ];
  var sum = 0;
  for (var i = 2; i <= 16; i++) {
    sum = (sum + pkt[i]) & 0xff;
  }
  pkt[19] = sum;
  return pkt;
}

/// Converts a raw ADC impedance integer from a Fitdays AC 27/29 D6 packet into ohms.
int? decodeFitdaysAc27Impedance({
  required int rawAdc,
  required double weightKg,
}) {
  if (rawAdc <= 0) return null;
  var ohm = rawAdc.toDouble();
  if (ohm >= 1500.0 && weightKg > 0) {
    ohm = (((ohm - 1000.0) - (weightKg * 4.0)) / 0.6) / 10.0;
  }
  if (!ohm.isFinite || ohm < 120.0 || ohm > 1800.0) return null;
  return ohm.round();
}

/// Stateful packet decoder for 20-byte Fitdays / ICOMON 0x27AC scales that emit
/// weight (0xD5) and bio-impedance (0xD6) / heart-rate (0xD7) in separate frames.
class FitdaysAc27Session {
  final void Function(ScaleReading reading) onReading;
  final Duration biaWaitTimeout;

  double? _lastKg;
  double? _stableKg;
  int? _impedanceOhm;
  int? _heartRateBpm;
  bool _awaitingImpedance = false;
  Timer? _biaTimeoutTimer;

  FitdaysAc27Session({
    required this.onReading,
    this.biaWaitTimeout = const Duration(milliseconds: 4500),
  });

  void _reset() {
    _biaTimeoutTimer?.cancel();
    _biaTimeoutTimer = null;
    _lastKg = null;
    _stableKg = null;
    _impedanceOhm = null;
    _heartRateBpm = null;
    _awaitingImpedance = false;
  }

  void handlePacket(List<int> bytes, {DateTime? now}) {
    final ts = now ?? DateTime.now();
    if (bytes.length == 20 && (bytes[0] & 0xff) == 0xAC) {
      final pktType = bytes[18] & 0xff;
      switch (pktType) {
        case 0xD5:
          final raw24 =
              ((bytes[3] & 0xff) << 16) |
              ((bytes[4] & 0xff) << 8) |
              (bytes[5] & 0xff);
          final grams = raw24 & 0x03FFFF;
          final kg = grams / 1000.0;
          if (!_plausibleKg(kg)) {
            if ((bytes[2] & 0xff) == 0x01) _reset();
            return;
          }
          final roundedKg = double.parse(kg.toStringAsFixed(2));
          _lastKg = roundedKg;
          final locked = (bytes[2] & 0x80) != 0;
          if (!locked) {
            _biaTimeoutTimer?.cancel();
            _biaTimeoutTimer = null;
            _awaitingImpedance = false;
            _stableKg = null;
            _impedanceOhm = null;
            onReading(
              ScaleReading(
                kg: roundedKg,
                stabilized: false,
                timestamp: ts,
                family: BleScaleFamily.fitdaysIcomon,
                rawHex: bytesToHex(bytes),
              ),
            );
            return;
          }

          if (_impedanceOhm != null) {
            onReading(
              ScaleReading(
                kg: roundedKg,
                impedanceOhm: _impedanceOhm,
                heartRateBpm: _heartRateBpm,
                stabilized: true,
                timestamp: ts,
                family: BleScaleFamily.fitdaysIcomon,
                rawHex: bytesToHex(bytes),
              ),
            );
            return;
          }

          if (!_awaitingImpedance || _stableKg != roundedKg) {
            _stableKg = roundedKg;
            _awaitingImpedance = true;
            onReading(
              ScaleReading(
                kg: roundedKg,
                stabilized: false,
                measuringImpedance: true,
                timestamp: ts,
                family: BleScaleFamily.fitdaysIcomon,
                rawHex: bytesToHex(bytes),
              ),
            );
            _biaTimeoutTimer?.cancel();
            final capturedKg = roundedKg;
            final capturedHex = bytesToHex(bytes);
            _biaTimeoutTimer = Timer(biaWaitTimeout, () {
              if (!_awaitingImpedance) return;
              _awaitingImpedance = false;
              if (_stableKg != null) {
                onReading(
                  ScaleReading(
                    kg: capturedKg,
                    heartRateBpm: _heartRateBpm,
                    stabilized: true,
                    timestamp: DateTime.now(),
                    family: BleScaleFamily.fitdaysIcomon,
                    rawHex: capturedHex,
                  ),
                );
              }
            });
          }
          return;

        case 0xD6:
          _biaTimeoutTimer?.cancel();
          _biaTimeoutTimer = null;
          _awaitingImpedance = false;
          final kg = _stableKg ?? _lastKg;
          if (kg == null) return;
          final count = bytes[2] & 0xff;
          final rawAdc = count == 1 ? _u16be(bytes, 4) : 0;
          final imp = decodeFitdaysAc27Impedance(rawAdc: rawAdc, weightKg: kg);
          _impedanceOhm = imp;
          onReading(
            ScaleReading(
              kg: kg,
              impedanceOhm: imp,
              impedanceFailed: imp == null,
              heartRateBpm: _heartRateBpm,
              stabilized: true,
              measuringImpedance: false,
              timestamp: ts,
              family: BleScaleFamily.fitdaysIcomon,
              rawHex: bytesToHex(bytes),
            ),
          );
          return;

        case 0xD7:
          final hr = bytes[3] & 0xff;
          if (hr >= 35 && hr <= 220) {
            _heartRateBpm = hr;
            if (!_awaitingImpedance && _stableKg != null) {
              onReading(
                ScaleReading(
                  kg: _stableKg!,
                  impedanceOhm: _impedanceOhm,
                  impedanceFailed: _impedanceOhm == null,
                  heartRateBpm: hr,
                  stabilized: true,
                  timestamp: ts,
                  family: BleScaleFamily.fitdaysIcomon,
                  rawHex: bytesToHex(bytes),
                ),
              );
            }
          }
          return;

        case 0xD0:
        case 0xD8:
          return;

        default:
          final parsed = parseFitdaysIcomonPacket(bytes, now: ts);
          if (parsed != null) onReading(parsed);
          return;
      }
    }

    final parsed = parseFitdaysIcomonPacket(bytes, now: ts);
    if (parsed != null) onReading(parsed);
  }

  void dispose() {
    _biaTimeoutTimer?.cancel();
    _biaTimeoutTimer = null;
  }
}

/// QNScale / Renpho / FitIndex `0x10` frame parser.
ScaleReading? parseQnScalePacket(List<int> bytes, {DateTime? now}) {
  if (bytes.length < 5 || (bytes[0] & 0xff) != 0x10) return null;
  final stabilized = (bytes[2] & 0xff) == 0x01;
  final rawWeight = _u16be(bytes, 3);
  final kg = _plausibleKg(rawWeight / 100.0) ? rawWeight / 100.0 : rawWeight / 10.0;
  if (!_plausibleKg(kg)) return null;

  int? impedanceOhm;
  if (bytes.length >= 8) {
    final imp1 = _u16be(bytes, 6);
    if (imp1 >= 150 && imp1 <= 1800) {
      impedanceOhm = imp1;
    } else if (bytes.length >= 10) {
      final imp2 = _u16be(bytes, 8);
      if (imp2 >= 150 && imp2 <= 1800) impedanceOhm = imp2;
    }
  }

  return ScaleReading(
    kg: double.parse(kg.toStringAsFixed(2)),
    impedanceOhm: impedanceOhm,
    stabilized: stabilized,
    timestamp: now ?? DateTime.now(),
    family: BleScaleFamily.qnScale,
    rawHex: bytesToHex(bytes),
  );
}

List<List<int>> buildQnScaleHandshakePackets(DateTime now) {
  final epoch = (now.millisecondsSinceEpoch ~/ 1000);
  final timePacket = <int>[
    0x02,
    0x08,
    0x01,
    (epoch >> 24) & 0xff,
    (epoch >> 16) & 0xff,
    (epoch >> 8) & 0xff,
    epoch & 0xff,
    0x00,
  ];
  var sum = 0;
  for (var i = 0; i < timePacket.length - 1; i++) {
    sum = (sum + timePacket[i]) & 0xff;
  }
  timePacket[timePacket.length - 1] = sum;
  return [
    const [0x13, 0x09, 0x15, 0x01, 0x10, 0x00, 0x00, 0x00, 0x42],
    timePacket,
  ];
}

/// Yunmai (M1301/M1302/M1303) `0x0D` packet parser with XOR checksum verification.
ScaleReading? parseYunmaiPacket(List<int> bytes, {DateTime? now}) {
  if (bytes.length < 11 || (bytes[0] & 0xff) != 0x0D) return null;
  final expectedChecksum = bytes[bytes.length - 1] & 0xff;
  var xor = 0;
  for (var i = 1; i < bytes.length - 1; i++) {
    xor ^= (bytes[i] & 0xff);
  }
  if (xor != expectedChecksum) return null;

  final opcode = bytes[3] & 0xff;
  if (opcode == 0x01 && bytes.length >= 11) {
    final kg = _u16be(bytes, 8) * 0.01;
    if (!_plausibleKg(kg)) return null;
    return ScaleReading(
      kg: double.parse(kg.toStringAsFixed(2)),
      stabilized: false,
      timestamp: now ?? DateTime.now(),
      family: BleScaleFamily.yunmai,
      rawHex: bytesToHex(bytes),
    );
  }

  if (opcode == 0x02 && bytes.length >= 20) {
    final kg = _u16be(bytes, 13) * 0.01;
    if (!_plausibleKg(kg)) return null;
    final imp = _u16be(bytes, 15);
    final rawFat = _u16be(bytes, 17);
    final fatPercent = rawFat * 0.01;
    return ScaleReading(
      kg: double.parse(kg.toStringAsFixed(2)),
      impedanceOhm: imp >= 150 && imp <= 1800 ? imp : null,
      fatPercent:
          fatPercent > 0 && fatPercent < 90
              ? double.parse(fatPercent.toStringAsFixed(1))
              : null,
      stabilized: true,
      timestamp: now ?? DateTime.now(),
      family: BleScaleFamily.yunmai,
      rawHex: bytesToHex(bytes),
    );
  }

  return null;
}

List<List<int>> buildYunmaiSyncPackets(BiaUserProfile profile, DateTime now) {
  final epoch = now.millisecondsSinceEpoch ~/ 1000;
  final timeFrame = <int>[
    0x0D,
    0x08,
    0x11,
    (epoch >> 24) & 0xff,
    (epoch >> 16) & 0xff,
    (epoch >> 8) & 0xff,
    epoch & 0xff,
    0x00,
  ];
  var xor = 0;
  for (var i = 1; i < timeFrame.length - 1; i++) {
    xor ^= timeFrame[i];
  }
  timeFrame[timeFrame.length - 1] = xor;

  final sex = (profile.isMale ?? true) ? 0x01 : 0x02;
  final height = profile.heightCm.round().clamp(90, 230);
  final age = (profile.ageAt(now) ?? 28).clamp(10, 99);
  final userFrame = <int>[0x0D, 0x12, 0x10, 0x01, 0x00, 0x00, 0x00, 0x01, height, sex, age, 0x55, 0x5A, 0x00, 0x00, 0x00, 0x00, 0x00];
  var uxor = 0;
  for (var i = 1; i < userFrame.length - 1; i++) {
    uxor ^= userFrame[i];
  }
  userFrame[userFrame.length - 1] = uxor;
  return [timeFrame, userFrame];
}

/// Huawei / Honor (0xFAA0 classic unencrypted AH100/CH100 payload layout).
ScaleReading? parseHuaweiHonorPacket(List<int> bytes, {DateTime? now}) {
  if (bytes.length < 5) return null;
  final rawWeight = _u16le(bytes, 1);
  final kg =
      _plausibleKg(rawWeight / 100.0) ? rawWeight / 100.0 : rawWeight / 10.0;
  if (!_plausibleKg(kg)) return null;

  double? fatPercent;
  if (bytes.length >= 5) {
    final rawFat = _u16le(bytes, 3) / 10.0;
    if (rawFat >= 4.0 && rawFat <= 65.0) {
      fatPercent = double.parse(rawFat.toStringAsFixed(1));
    }
  }

  int? impedanceOhm;
  if (bytes.length >= 15) {
    final rawImp = _u16le(bytes, 13);
    if (rawImp >= 150 && rawImp <= 1800) impedanceOhm = rawImp;
  }

  return ScaleReading(
    kg: double.parse(kg.toStringAsFixed(2)),
    fatPercent: fatPercent,
    impedanceOhm: impedanceOhm,
    stabilized: true,
    timestamp: now ?? DateTime.now(),
    family: BleScaleFamily.huaweiHonor,
    rawHex: bytesToHex(bytes),
  );
}

ScaleReading? parseGattNotification({
  required BleScaleFamily family,
  required String characteristicUuid,
  required List<int> bytes,
  DateTime? now,
}) {
  final charUuid = normalizeBleUuid(characteristicUuid);
  if (charUuid == '2a9d') {
    return parseStandardWeightMeasurement(bytes, now: now);
  }
  if (charUuid == '2a9c') {
    return parseStandardBodyComposition(bytes, now: now);
  }
  switch (family) {
    case BleScaleFamily.fitdaysIcomon:
      return parseFitdaysIcomonPacket(bytes, now: now);
    case BleScaleFamily.qnScale:
      return parseQnScalePacket(bytes, now: now);
    case BleScaleFamily.yunmai:
      return parseYunmaiPacket(bytes, now: now);
    case BleScaleFamily.huaweiHonor:
      return parseHuaweiHonorPacket(bytes, now: now);
    case BleScaleFamily.standardGatt:
      return parseStandardWeightMeasurement(bytes, now: now) ??
          parseStandardBodyComposition(bytes, now: now);
    case BleScaleFamily.xiaomi:
    case BleScaleFamily.unknown:
      return null;
  }
}
