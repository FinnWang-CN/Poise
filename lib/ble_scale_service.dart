import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ble_scale_protocols.dart';
import 'scale_bia.dart';

String brandLabelForFamily(BleScaleFamily family) => switch (family) {
  BleScaleFamily.fitdaysIcomon => 'Fitdays / 沃莱',
  BleScaleFamily.xiaomi => '小米',
  BleScaleFamily.qnScale => '轻牛 / Renpho',
  BleScaleFamily.yunmai => '云麦',
  BleScaleFamily.huaweiHonor => '华为 / 荣耀',
  BleScaleFamily.standardGatt => '标准蓝牙秤',
  BleScaleFamily.unknown => '未知设备',
};

class BleScaleSettings {
  static const _prefsKey = 'bodylog.ble_scale.settings';

  final String? savedDeviceId;
  final String? savedDeviceName;
  final BleScaleFamily? savedFamily;
  final bool? isMale;
  final int? birthYear;
  final bool autoSaveOnLock;
  final bool autoWatchOnOpen;

  const BleScaleSettings({
    this.savedDeviceId,
    this.savedDeviceName,
    this.savedFamily,
    this.isMale,
    this.birthYear,
    this.autoSaveOnLock = false,
    this.autoWatchOnOpen = true,
  });

  BleScaleSettings copyWith({
    String? savedDeviceId,
    String? savedDeviceName,
    BleScaleFamily? savedFamily,
    bool clearDevice = false,
    bool? isMale,
    bool clearIsMale = false,
    int? birthYear,
    bool clearBirthYear = false,
    bool? autoSaveOnLock,
    bool? autoWatchOnOpen,
  }) => BleScaleSettings(
    savedDeviceId: clearDevice ? null : (savedDeviceId ?? this.savedDeviceId),
    savedDeviceName:
        clearDevice ? null : (savedDeviceName ?? this.savedDeviceName),
    savedFamily: clearDevice ? null : (savedFamily ?? this.savedFamily),
    isMale: clearIsMale ? null : (isMale ?? this.isMale),
    birthYear: clearBirthYear ? null : (birthYear ?? this.birthYear),
    autoSaveOnLock: autoSaveOnLock ?? this.autoSaveOnLock,
    autoWatchOnOpen: autoWatchOnOpen ?? this.autoWatchOnOpen,
  );

  static Future<BleScaleSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return const BleScaleSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final famName = map['savedFamily'] as String?;
      final fam =
          famName == null
              ? null
              : BleScaleFamily.values
                  .where((f) => f.name == famName)
                  .firstOrNull;
      return BleScaleSettings(
        savedDeviceId: map['savedDeviceId'] as String?,
        savedDeviceName: map['savedDeviceName'] as String?,
        savedFamily: fam,
        isMale: map['isMale'] as bool?,
        birthYear: (map['birthYear'] as num?)?.toInt(),
        autoSaveOnLock: map['autoSaveOnLock'] as bool? ?? false,
        autoWatchOnOpen: map['autoWatchOnOpen'] as bool? ?? true,
      );
    } catch (_) {
      return const BleScaleSettings();
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({
        if (savedDeviceId != null) 'savedDeviceId': savedDeviceId,
        if (savedDeviceName != null) 'savedDeviceName': savedDeviceName,
        if (savedFamily != null) 'savedFamily': savedFamily!.name,
        if (isMale != null) 'isMale': isMale,
        if (birthYear != null) 'birthYear': birthYear,
        'autoSaveOnLock': autoSaveOnLock,
        'autoWatchOnOpen': autoWatchOnOpen,
      }),
    );
  }
}

class BleDiscoveredScale {
  final String id;
  final String name;
  final int rssi;
  final ScaleDeviceMatch match;
  final List<String> serviceUuids;
  final Map<int, List<int>> manufacturerData;
  final Map<String, List<int>> serviceData;
  final ScaleReading? liveReading;

  const BleDiscoveredScale({
    required this.id,
    required this.name,
    required this.rssi,
    required this.match,
    this.serviceUuids = const [],
    this.manufacturerData = const {},
    this.serviceData = const {},
    this.liveReading,
  });
}

abstract class BleScaleTransport {
  bool get supported;
  bool get supportsAutoWatch;
  Future<bool> hasPermissions();
  Future<bool> requestPermissions();
  Future<bool> isBluetoothOn();
  Stream<List<BleDiscoveredScale>> scan({
    Duration timeout = const Duration(seconds: 20),
  });
  Stream<BleDiscoveredScale> watchForDevice(
    String deviceId, {
    BleScaleFamily? fallbackFamily,
    String? fallbackName,
  });
  Future<void> stopScan();
  Stream<ScaleReading> connectAndListen(
    BleDiscoveredScale device, {
    required BiaUserProfile profile,
    void Function()? onReady,
    void Function(String hexLine)? onDiagnosticPacket,
  });
  Future<void> disconnect(String deviceId);
}

class FlutterBluePlusScaleTransport implements BleScaleTransport {
  static const _bleChannel = MethodChannel('com.qingheng.bodylog/ble');

  const FlutterBluePlusScaleTransport();

  @override
  bool get supported {
    if (kIsWeb) return true;
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  @override
  bool get supportsAutoWatch {
    if (kIsWeb) return false;
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasPermissions() async {
    if (kIsWeb) return false;
    try {
      if (Platform.isAndroid) {
        final ok = await _bleChannel.invokeMethod<bool>('hasBlePermissions');
        return ok ?? false;
      }
      if (Platform.isIOS) return true;
    } catch (_) {
      return false;
    }
    return false;
  }

  @override
  Future<bool> requestPermissions() async {
    if (kIsWeb) return true;
    try {
      if (Platform.isAndroid) {
        final ok = await _bleChannel.invokeMethod<bool>(
          'requestBlePermissions',
        );
        return ok ?? false;
      }
      if (Platform.isIOS) return true;
    } catch (_) {
      return false;
    }
    return false;
  }

  @override
  Future<bool> isBluetoothOn() async {
    try {
      final isSupported = await FlutterBluePlus.isSupported;
      if (!isSupported) return false;
      if (kIsWeb) return true;
      final state = await FlutterBluePlus.adapterState.first.timeout(
        const Duration(seconds: 3),
        onTimeout: () => FlutterBluePlus.adapterStateNow,
      );
      return state == BluetoothAdapterState.on;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<List<BleDiscoveredScale>> scan({
    Duration timeout = const Duration(seconds: 20),
  }) {
    final controller = StreamController<List<BleDiscoveredScale>>();
    StreamSubscription<List<ScanResult>>? sub;
    final devices = <String, BleDiscoveredScale>{};

    Future<void> start() async {
      try {
        sub = FlutterBluePlus.scanResults.listen(
          (results) {
            var changed = false;
            for (final r in results) {
              final rawName =
                  r.advertisementData.advName.trim().isNotEmpty
                      ? r.advertisementData.advName.trim()
                      : r.device.platformName.trim();
              final serviceUuids =
                  r.advertisementData.serviceUuids
                      .map((g) => normalizeBleUuid(g.str))
                      .toList();
              final serviceData = <String, List<int>>{
                for (final e in r.advertisementData.serviceData.entries)
                  normalizeBleUuid(e.key.str): e.value,
              };
              final mfrData = r.advertisementData.manufacturerData;
              final match = identifyBleScale(
                name: rawName,
                serviceUuids: serviceUuids,
                manufacturerData: mfrData,
                serviceData: serviceData,
              );
              if (!match.isSupported) continue;

              ScaleReading? live;
              if (match.family == BleScaleFamily.xiaomi &&
                  !match.requiresEncryptionKey) {
                live = parseXiaomiAdvertisement(
                  serviceData: serviceData,
                  manufacturerData: mfrData,
                );
              } else if (match.family == BleScaleFamily.fitdaysIcomon) {
                live = parseFitdaysAdvertisement(mfrData);
              }

              final id = r.device.remoteId.str;
              devices[id] = BleDiscoveredScale(
                id: id,
                name: rawName.isEmpty ? match.brandLabel : rawName,
                rssi: r.rssi,
                match: match,
                serviceUuids: serviceUuids,
                manufacturerData: mfrData,
                serviceData: serviceData,
                liveReading: live ?? devices[id]?.liveReading,
              );
              changed = true;
            }
            if (changed && !controller.isClosed) {
              final list =
                  devices.values.toList()
                    ..sort((a, b) => b.rssi.compareTo(a.rssi));
              controller.add(list);
            }
          },
          onError: (Object e) {
            if (!controller.isClosed) controller.addError(e);
          },
        );

        await FlutterBluePlus.startScan(
          timeout: timeout,
          webOptionalServices: [
            Guid('181d'),
            Guid('181b'),
            Guid('ffb0'),
            Guid('fff0'),
            Guid('ffe0'),
            Guid('ffe5'),
            Guid('faa0'),
          ],
        );
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    controller.onListen = () => unawaited(start());
    controller.onCancel = () async {
      await sub?.cancel();
      await stopScan();
    };
    return controller.stream;
  }

  @override
  Stream<BleDiscoveredScale> watchForDevice(
    String deviceId, {
    BleScaleFamily? fallbackFamily,
    String? fallbackName,
  }) {
    final controller = StreamController<BleDiscoveredScale>();
    final target = deviceId.toUpperCase();
    StreamSubscription<List<ScanResult>>? sub;

    Future<void> start() async {
      try {
        sub = FlutterBluePlus.scanResults.listen(
          (results) {
            for (final r in results) {
              if (r.device.remoteId.str.toUpperCase() != target) continue;
              final rawName =
                  r.advertisementData.advName.trim().isNotEmpty
                      ? r.advertisementData.advName.trim()
                      : r.device.platformName.trim();
              final serviceUuids =
                  r.advertisementData.serviceUuids
                      .map((g) => normalizeBleUuid(g.str))
                      .toList();
              final serviceData = <String, List<int>>{
                for (final e in r.advertisementData.serviceData.entries)
                  normalizeBleUuid(e.key.str): e.value,
              };
              final mfrData = r.advertisementData.manufacturerData;
              var match = identifyBleScale(
                name: rawName.isNotEmpty ? rawName : (fallbackName ?? ''),
                serviceUuids: serviceUuids,
                manufacturerData: mfrData,
                serviceData: serviceData,
              );
              if (!match.isSupported && fallbackFamily != null) {
                match = ScaleDeviceMatch(
                  family: fallbackFamily,
                  brandLabel: brandLabelForFamily(fallbackFamily),
                  passiveAdvertisementOnly:
                      fallbackFamily == BleScaleFamily.xiaomi,
                );
              }
              if (!match.isSupported) continue;

              ScaleReading? live;
              if (match.family == BleScaleFamily.xiaomi &&
                  !match.requiresEncryptionKey) {
                live = parseXiaomiAdvertisement(
                  serviceData: serviceData,
                  manufacturerData: mfrData,
                );
              } else if (match.family == BleScaleFamily.fitdaysIcomon) {
                live = parseFitdaysAdvertisement(mfrData);
              }

              final displayName =
                  rawName.isNotEmpty
                      ? rawName
                      : (fallbackName?.trim().isNotEmpty == true
                          ? fallbackName!.trim()
                          : match.brandLabel);
              if (!controller.isClosed) {
                controller.add(
                  BleDiscoveredScale(
                    id: r.device.remoteId.str,
                    name: displayName,
                    rssi: r.rssi,
                    match: match,
                    serviceUuids: serviceUuids,
                    manufacturerData: mfrData,
                    serviceData: serviceData,
                    liveReading: live,
                  ),
                );
              }
              break;
            }
          },
          onError: (Object e) {
            if (!controller.isClosed) controller.addError(e);
          },
        );

        await FlutterBluePlus.startScan(
          withRemoteIds: [deviceId],
          continuousUpdates: true,
          androidScanMode: AndroidScanMode.balanced,
        );
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    controller.onListen = () => unawaited(start());
    controller.onCancel = () async {
      await sub?.cancel();
      await stopScan();
    };
    return controller.stream;
  }

  @override
  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
  }

  @override
  Stream<ScaleReading> connectAndListen(
    BleDiscoveredScale device, {
    required BiaUserProfile profile,
    void Function()? onReady,
    void Function(String hexLine)? onDiagnosticPacket,
  }) {
    final controller = StreamController<ScaleReading>();
    final charSubs = <StreamSubscription<List<int>>>[];
    StreamSubscription<List<ScanResult>>? passiveSub;
    StreamSubscription<BluetoothConnectionState>? connSub;
    BluetoothDevice? btDevice;
    FitdaysAc27Session? fitdaysSession;
    var everConnected = false;
    var closed = false;

    Future<void> cleanup() async {
      if (closed) return;
      closed = true;
      fitdaysSession?.dispose();
      fitdaysSession = null;
      await passiveSub?.cancel();
      await connSub?.cancel();
      for (final s in charSubs) {
        await s.cancel();
      }
      charSubs.clear();
      try {
        await btDevice?.disconnect();
      } catch (_) {}
    }

    Future<void> run() async {
      try {
        // Passive advertisement mode (Xiaomi Mi Scale 1/2 / Body Comp 2).
        if (device.match.passiveAdvertisementOnly) {
          if (device.liveReading != null && !controller.isClosed) {
            controller.add(device.liveReading!);
          }
          passiveSub = FlutterBluePlus.scanResults.listen((results) {
            for (final r in results) {
              if (r.device.remoteId.str != device.id) continue;
              final serviceData = <String, List<int>>{
                for (final e in r.advertisementData.serviceData.entries)
                  normalizeBleUuid(e.key.str): e.value,
              };
              final reading = parseXiaomiAdvertisement(
                serviceData: serviceData,
                manufacturerData: r.advertisementData.manufacturerData,
              );
              if (reading != null && !controller.isClosed) {
                onDiagnosticPacket?.call(
                  'ADV [${device.name}] ${reading.rawHex ?? ''}',
                );
                controller.add(reading);
              }
            }
          });
          await FlutterBluePlus.startScan(timeout: const Duration(minutes: 2));
          onReady?.call();
          return;
        }

        // Active GATT connection mode.
        btDevice = BluetoothDevice.fromId(device.id);
        await btDevice!.connect(timeout: const Duration(seconds: 12));
        everConnected = true;
        connSub = btDevice!.connectionState.listen((state) {
          if (state == BluetoothConnectionState.connected) {
            everConnected = true;
          } else if (state == BluetoothConnectionState.disconnected &&
              everConnected) {
            unawaited(
              cleanup().then((_) {
                if (!controller.isClosed) controller.close();
              }),
            );
          }
        });
        final services = await btDevice!.discoverServices();
        final profileSpec =
            gattProfilesByFamily[device.match.family] ??
            gattProfilesByFamily[BleScaleFamily.standardGatt]!;
        final targetServices = profileSpec.serviceUuids.toSet();
        final notifyTargets = profileSpec.notifyCharUuids.toSet();
        final writeTargets = profileSpec.writeCharUuids.toSet();

        if (device.match.family == BleScaleFamily.fitdaysIcomon) {
          fitdaysSession = FitdaysAc27Session(
            onReading: (r) {
              if (!controller.isClosed) controller.add(r);
            },
          );
        }

        final writableChars = <BluetoothCharacteristic>[];
        var hasFfb3 = false;
        for (final s in services) {
          final sUuid = normalizeBleUuid(s.uuid.str);
          onDiagnosticPacket?.call('SVC $sUuid');
          if (!targetServices.contains(sUuid)) continue;
          for (final c in s.characteristics) {
            final cUuid = normalizeBleUuid(c.uuid.str);
            if (cUuid == 'ffb3') hasFfb3 = true;
            onDiagnosticPacket?.call(
              'CHR $sUuid/$cUuid (n:${c.properties.notify}, i:${c.properties.indicate}, w:${c.properties.write}, wnr:${c.properties.writeWithoutResponse})',
            );
            if ((c.properties.notify || c.properties.indicate) &&
                notifyTargets.contains(cUuid)) {
              await c.setNotifyValue(true);
              charSubs.add(
                c.lastValueStream.listen((value) {
                  if (value.isEmpty) return;
                  onDiagnosticPacket?.call('RX $cUuid ${bytesToHex(value)}');
                  if (fitdaysSession != null &&
                      cUuid != '2a9d' &&
                      cUuid != '2a9c') {
                    fitdaysSession!.handlePacket(value);
                    return;
                  }
                  final reading = parseGattNotification(
                    family: device.match.family,
                    characteristicUuid: cUuid,
                    bytes: value,
                  );
                  if (reading != null && !controller.isClosed) {
                    controller.add(reading);
                  }
                }),
              );
            }
            if ((c.properties.write || c.properties.writeWithoutResponse) &&
                writeTargets.contains(cUuid)) {
              writableChars.add(c);
            }
          }
        }

        // Send protocol handshake packets if required.
        final now = DateTime.now();
        final isLegacyFitdays =
            device.manufacturerData.containsKey(0x02AC) || hasFfb3;
        final handshakes = switch (device.match.family) {
          BleScaleFamily.fitdaysIcomon =>
            isLegacyFitdays
                ? [
                  buildFitdaysHandshakePacket(profile, now),
                  buildFitdaysUnitPacket(),
                ]
                : [buildFitdaysAc27ConfigPacket(profile, now)],
          BleScaleFamily.qnScale => buildQnScaleHandshakePackets(now),
          BleScaleFamily.yunmai => buildYunmaiSyncPackets(profile, now),
          _ => const <List<int>>[],
        };
        for (final c in writableChars) {
          final useWithoutResp =
              c.properties.writeWithoutResponse && !c.properties.write;
          for (final packet in handshakes) {
            try {
              onDiagnosticPacket?.call(
                'TX ${normalizeBleUuid(c.uuid.str)} ${bytesToHex(packet)}',
              );
              await c.write(packet, withoutResponse: useWithoutResp);
            } catch (_) {}
          }
        }
        onReady?.call();
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    controller.onListen = () => unawaited(run());
    controller.onCancel = () => cleanup();
    return controller.stream;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    try {
      await BluetoothDevice.fromId(deviceId).disconnect();
    } catch (_) {}
  }
}
