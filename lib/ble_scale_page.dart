import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ble_scale_protocols.dart';
import 'ble_scale_service.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'scale_bia.dart';

class BleScalePage extends StatefulWidget {
  final BodyData initial;
  final Future<bool> Function(BodyData) onSave;
  final BleScaleTransport? transport;

  const BleScalePage({
    super.key,
    required this.initial,
    required this.onSave,
    this.transport,
  });

  @override
  State<BleScalePage> createState() => _BleScalePageState();
}

class _BleScalePageState extends State<BleScalePage> {
  late final BleScaleTransport _transport =
      widget.transport ?? const FlutterBluePlusScaleTransport();
  late BodyData _data = widget.initial;
  BleScaleSettings _settings = const BleScaleSettings();

  bool _scanning = false;
  bool _connecting = false;
  bool _saving = false;
  bool _showDiagnostics = false;
  String _statusText = '站上体脂秤后点击扫描即可连接';
  String? _encryptionNotice;

  List<BleDiscoveredScale> _discovered = const [];
  BleDiscoveredScale? _activeDevice;
  ScaleReading? _latestReading;
  String? _lastSavedSignature;
  final List<String> _diagLogs = [];

  StreamSubscription<List<BleDiscoveredScale>>? _scanSub;
  StreamSubscription<ScaleReading>? _deviceSub;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    unawaited(_scanSub?.cancel());
    unawaited(_deviceSub?.cancel());
    unawaited(_transport.stopScan());
    final active = _activeDevice;
    if (active != null && !active.match.passiveAdvertisementOnly) {
      unawaited(_transport.disconnect(active.id));
    }
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final loaded = await BleScaleSettings.load();
    if (!mounted) return;
    setState(() => _settings = loaded);
  }

  BiaUserProfile get _biaProfile {
    final all = _data.allRecords;
    return BiaUserProfile(
      heightCm: _data.height,
      birthYear: _data.birthYear ?? validBirthYear(_settings.birthYear),
      isMale: _data.isMale ?? _settings.isMale,
      currentWeightKg: all.isEmpty ? _data.goal : all.last.kg,
      goalWeightKg: _data.goal,
    );
  }

  void _appendDiag(String line) {
    if (!mounted) return;
    setState(() {
      _diagLogs.insert(0, line);
      if (_diagLogs.length > 60) _diagLogs.removeLast();
    });
  }

  Future<void> _startScan() async {
    if (_scanning) {
      await _stopScan();
      return;
    }
    if (!_transport.supported) {
      setState(() => _statusText = '当前平台暂不支持蓝牙体脂秤直连');
      return;
    }
    final permitted = await _transport.requestPermissions();
    if (!mounted) return;
    if (!permitted) {
      setState(() => _statusText = '需要蓝牙权限才能扫描附近的体脂秤');
      return;
    }
    final btOn = await _transport.isBluetoothOn();
    if (!mounted) return;
    if (!btOn) {
      setState(() => _statusText = '请先开启手机蓝牙后再重试');
      return;
    }

    await _scanSub?.cancel();
    setState(() {
      _scanning = true;
      _discovered = const [];
      _encryptionNotice = null;
      _statusText = '正在扫描附近的蓝牙体脂秤…';
    });

    _scanSub = _transport
        .scan(timeout: const Duration(seconds: 20))
        .listen(
          (list) {
            if (!mounted) return;
            setState(() {
              _discovered = list;
              if (list.isNotEmpty && _activeDevice == null) {
                _statusText = '发现 ${list.length} 台体脂秤，点击连接即可读取';
              }
            });
            for (final d in list) {
              if (d.liveReading != null &&
                  _activeDevice == null &&
                  _settings.savedDeviceId == d.id) {
                unawaited(_connectDevice(d));
              }
            }
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() {
              _scanning = false;
              _statusText = '扫描失败，请确认蓝牙与定位服务已开启';
            });
          },
          onDone: () {
            if (!mounted) return;
            setState(() {
              _scanning = false;
              if (_discovered.isEmpty && _activeDevice == null) {
                _statusText = '未发现支持的体脂秤，请先站上秤唤醒屏幕';
              }
            });
          },
        );
  }

  Future<void> _stopScan() async {
    final sub = _scanSub;
    _scanSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    await _transport.stopScan();
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _connectDevice(BleDiscoveredScale device) async {
    if (device.match.requiresEncryptionKey) {
      setState(() {
        _encryptionNotice = device.match.encryptionNote;
        _statusText = '该型号启用了加密协议';
      });
      _appendDiag(
        'ENC [${device.name}] svc=${device.serviceUuids.join(",")} mfr=${device.manufacturerData.keys.map((k) => "0x${k.toRadixString(16)}").join(",")}',
      );
      return;
    }

    await _stopScan();
    await _deviceSub?.cancel();
    final previous = _activeDevice;
    if (previous != null &&
        previous.id != device.id &&
        !previous.match.passiveAdvertisementOnly) {
      await _transport.disconnect(previous.id);
    }

    setState(() {
      _activeDevice = device;
      _connecting = !device.match.passiveAdvertisementOnly;
      _encryptionNotice = null;
      _latestReading = device.liveReading;
      _statusText =
          device.match.passiveAdvertisementOnly
              ? '正在监听广播，请赤脚站稳体脂秤…'
              : '正在连接 ${device.name}…';
    });

    _appendDiag(
      'DEV [${device.name}] id=${device.id} family=${device.match.family.name} svc=${device.serviceUuids.join(",")} mfr=${device.manufacturerData.entries.map((e) => "0x${e.key.toRadixString(16)}:${bytesToHex(e.value)}").join("; ")}',
    );

    final nextSettings = _settings.copyWith(
      savedDeviceId: device.id,
      savedDeviceName: device.name,
      savedFamily: device.match.family,
    );
    _settings = nextSettings;
    unawaited(nextSettings.save().catchError((_) {}));

    _deviceSub = _transport
        .connectAndListen(
          device,
          profile: _biaProfile,
          onReady: () {
            if (!mounted) return;
            setState(() {
              _connecting = false;
              if (_latestReading == null) {
                _statusText = '已连接 ${device.name}，请站上体脂秤…';
              }
            });
          },
          onDiagnosticPacket: _appendDiag,
        )
        .listen(
          (reading) {
            if (!mounted) return;
            final nextStatus =
                reading.measuringImpedance
                    ? '体重已稳定，正在测量体脂（请赤脚保持站稳）…'
                    : reading.stabilized
                    ? (reading.impedanceFailed
                        ? '未测到生物阻抗（需赤脚接触电极片），本次仅记录体重'
                        : reading.impedanceOhm != null &&
                            !_biaProfile.canEstimateBia
                        ? '已测到阻抗 ${reading.impedanceOhm} Ω，请在「身体档案」补充性别与出生年份以计算体成分'
                        : '已锁定稳定读数，可保存到记录')
                    : '正在称重中，请保持站稳…';
            setState(() {
              _connecting = false;
              _latestReading = reading;
              _statusText = nextStatus;
            });
            if (reading.stabilized && _settings.autoSaveOnLock) {
              unawaited(_saveReading(reading, device));
            }
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() {
              _connecting = false;
              _statusText = '连接中断或读取失败，请站上秤唤醒后重试';
            });
          },
        );
  }

  Future<void> _disconnect() async {
    final active = _activeDevice;
    await _deviceSub?.cancel();
    _deviceSub = null;
    if (active != null && !active.match.passiveAdvertisementOnly) {
      await _transport.disconnect(active.id);
    }
    if (mounted) {
      setState(() {
        _activeDevice = null;
        _connecting = false;
        _statusText = '已断开连接';
      });
    }
  }

  BiaBodyComposition? _compositionFor(ScaleReading? reading) {
    if (reading == null || reading.impedanceOhm == null) return null;
    final age = _biaProfile.ageAt(reading.timestamp);
    final isMale = _biaProfile.isMale;
    if (age == null || isMale == null) return null;
    return estimateBodyComposition(
      weightKg: reading.kg,
      heightCm: _data.height,
      impedanceOhm: reading.impedanceOhm!,
      age: age,
      isMale: isMale,
    );
  }

  String _signatureOf(ScaleReading reading, BleDiscoveredScale? device) =>
      '${device?.id ?? 'adv'}:${reading.kg.toStringAsFixed(2)}:${reading.impedanceOhm ?? 0}:${reading.timestamp.year}-${reading.timestamp.month}-${reading.timestamp.day}-${reading.timestamp.hour}-${reading.timestamp.minute}';

  Future<void> _saveReading(
    ScaleReading reading,
    BleDiscoveredScale? device,
  ) async {
    if (_saving) return;
    final sig = _signatureOf(reading, device);
    if (_lastSavedSignature == sig) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr(context, '本次测量已保存'))));
      }
      return;
    }

    setState(() => _saving = true);
    try {
      final comp = _compositionFor(reading);
      final fat = reading.fatPercent ?? comp?.fatPercent;
      final extras = <String, String>{
        if (comp != null) ...comp.toExtrasMap(),
        if (reading.impedanceOhm != null)
          '电阻抗': '${reading.impedanceOhm} Ω',
        if (reading.heartRateBpm != null) '心率': '${reading.heartRateBpm} bpm',
      };
      final record = Measurement(
        id: 'ble:${reading.timestamp.millisecondsSinceEpoch}:${reading.kg.round()}',
        time: reading.timestamp,
        kg: reading.kg,
        fat: fat,
        note: '蓝牙体脂秤 · ${device?.name ?? reading.family.name}',
        extras: extras,
      );
      final nextData = _data.copyWith(records: [..._data.records, record]);
      final ok = await widget.onSave(nextData);
      if (!mounted) return;
      if (ok) {
        setState(() {
          _data = nextData;
          _lastSavedSignature = sig;
          _statusText = '已保存到身体记录';
        });
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr(context, '已保存蓝牙秤测量记录'))));
      } else {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr(context, '保存失败，请重试'))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editBiaProfile() async {
    final result = await showModalBottomSheet<
      ({double height, bool? isMale, int? birthYear})
    >(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (_) => _BiaProfileSheet(
            initialHeight: _data.height,
            initialIsMale: _biaProfile.isMale,
            initialBirthYear: _biaProfile.birthYear,
          ),
    );
    if (result == null || !mounted) return;
    final nextData = _data.copyWith(
      height: result.height,
      isMale: result.isMale,
      clearIsMale: result.isMale == null,
      birthYear: result.birthYear,
      clearBirthYear: result.birthYear == null,
    );
    final ok = await widget.onSave(nextData);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr(context, '保存失败，请重试'))));
      return;
    }
    final nextSettings = _settings.copyWith(
      isMale: result.isMale,
      clearIsMale: result.isMale == null,
      birthYear: result.birthYear,
      clearBirthYear: result.birthYear == null,
    );
    await nextSettings.save();
    if (!mounted) return;
    setState(() {
      _data = nextData;
      _settings = nextSettings;
    });
  }

  Future<void> _copyDiagnostics() async {
    final text =
        _diagLogs.isEmpty
            ? 'No BLE diagnostic packets captured yet.'
            : _diagLogs.reversed.join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(context, '已复制蓝牙诊断报文'))));
  }

  Widget _card({required Widget child, EdgeInsetsGeometry? padding}) {
    final p = paletteOf(context);
    return Container(
      padding: padding ?? const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.line, width: .7),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final english = isEnglish(context);
    final view = _data.forLanguage(english: english);
    final reading = _latestReading;
    final comp = _compositionFor(reading);
    final displayFat = reading?.fatPercent ?? comp?.fatPercent;
    final displayWeight =
        reading == null
            ? '--.-'
            : view.displayWeight(reading.kg).toStringAsFixed(2);
    final age = _biaProfile.ageAt(DateTime.now());
    final profileSummary =
        '${view.height.toStringAsFixed(0)} cm'
        '${_biaProfile.isMale != null ? ' · ${tr(context, _biaProfile.isMale! ? '男' : '女')}' : ''}'
        '${age != null ? ' · ${tr(context, '$age 岁')}' : ''}';

    final brandChips = [
      tr(context, 'Fitdays / 沃莱'),
      tr(context, '小米'),
      tr(context, '轻牛 / Renpho'),
      tr(context, '云麦'),
      tr(context, '华为 / 荣耀'),
      tr(context, '标准蓝牙秤'),
    ];

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: Text(tr(context, '蓝牙体脂秤')),
        actions: [
          if (_activeDevice != null)
            TextButton(
              onPressed: _disconnect,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(tr(context, '断开')),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.radiowaves_right,
                      size: 16,
                      color:
                          reading?.stabilized == true
                              ? const Color(0xFF22A06B)
                              : p.accentColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(context, _statusText),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color:
                              reading?.stabilized == true
                                  ? const Color(0xFF22A06B)
                                  : p.secondary,
                        ),
                      ),
                    ),
                    if (_connecting)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          displayWeight,
                          key: const ValueKey('ble-scale-weight-value'),
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.0,
                            color: p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      view.unit,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p.secondary,
                      ),
                    ),
                    if (displayFat != null) ...[
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: p.raised,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${tr(context, '体脂率')} ${displayFat.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.accentColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (comp != null) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pill in comp.toPreviewPills(
                        jin: view.jin,
                        english: english,
                      ))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.raised,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${tr(context, pill.key)} ${pill.value}',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('ble-scale-save-btn'),
                    onPressed:
                        reading == null || _saving
                            ? null
                            : () => _saveReading(reading, _activeDevice),
                    icon: const Icon(CupertinoIcons.checkmark_alt, size: 15),
                    label: Text(
                      tr(context, _saving ? '保存中…' : '保存此次测量'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Divider(height: 1, thickness: .6, color: p.line),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '锁定后自动保存'),
                        style: TextStyle(fontSize: 12.5, color: p.secondary),
                      ),
                    ),
                    SizedBox(
                      height: 28,
                      child: Transform.scale(
                        scale: 0.78,
                        alignment: Alignment.centerRight,
                        child: Switch.adaptive(
                          value: _settings.autoSaveOnLock,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            final next = _settings.copyWith(autoSaveOnLock: v);
                            setState(() => _settings = next);
                            unawaited(next.save().catchError((_) {}));
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '打开 App 自动连接'),
                        style: TextStyle(fontSize: 12.5, color: p.secondary),
                      ),
                    ),
                    SizedBox(
                      height: 28,
                      child: Transform.scale(
                        scale: 0.78,
                        alignment: Alignment.centerRight,
                        child: Switch.adaptive(
                          key: const ValueKey('ble-scale-autowatch-switch'),
                          value: _settings.autoWatchOnOpen,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            final next = _settings.copyWith(autoWatchOnOpen: v);
                            setState(() => _settings = next);
                            unawaited(next.save().catchError((_) {}));
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_encryptionNotice != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFF5A623).withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFF5A623).withValues(alpha: .36),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    CupertinoIcons.lock_fill,
                    size: 16,
                    color: Color(0xFFF5A623),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(context, _encryptionNotice!),
                      style: TextStyle(fontSize: 12, color: p.text),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '附近体脂秤'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('ble-scale-scan-btn'),
                      onPressed: _startScan,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        elevation: 0,
                        side: BorderSide.none,
                        backgroundColor:
                            _scanning
                                ? const Color(0xFFE55353).withValues(alpha: .14)
                                : p.accentColor.withValues(alpha: .14),
                        foregroundColor:
                            _scanning
                                ? const Color(0xFFE55353)
                                : p.accentColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: Icon(
                        _scanning
                            ? CupertinoIcons.stop_fill
                            : CupertinoIcons.search,
                        size: 13,
                      ),
                      label: Text(tr(context, _scanning ? '停止扫描' : '扫描体脂秤')),
                    ),
                  ],
                ),
                if (_settings.savedDeviceName != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${tr(context, '上次连接')}：${_settings.savedDeviceName!}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: p.secondary),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('ble-scale-unbind-btn'),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final msg = tr(context, '已解除体脂秤绑定');
                          if (_activeDevice != null) {
                            await _disconnect();
                          }
                          final next = _settings.copyWith(clearDevice: true);
                          await next.save();
                          if (!mounted) return;
                          setState(() => _settings = next);
                          messenger
                            ?..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(content: Text(msg)));
                        },
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: p.secondary,
                          textStyle: const TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Text(tr(context, '解绑')),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                if (_discovered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      tr(context, '轻踩体脂秤点亮屏幕后点击「扫描体脂秤」'),
                      style: TextStyle(fontSize: 12.5, color: p.secondary),
                    ),
                  )
                else
                  for (final d in _discovered) ...[
                    Builder(
                      builder: (context) {
                        final pillColor =
                            d.match.requiresEncryptionKey
                                ? const Color(0xFFF5A623)
                                : p.accentColor;
                        return ListTile(
                          key: ValueKey('ble-device-${d.id}'),
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -1.5),
                          minLeadingWidth: 24,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            d.match.requiresEncryptionKey
                                ? CupertinoIcons.lock
                                : CupertinoIcons.radiowaves_right,
                            size: 19,
                            color: pillColor,
                          ),
                          title: Text(
                            d.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${tr(context, d.match.brandLabel)} · ${d.rssi} dBm'
                            '${d.liveReading != null ? ' · ${view.displayWeight(d.liveReading!.kg).toStringAsFixed(1)} ${view.unit}' : ''}',
                            style: TextStyle(fontSize: 11.5, color: p.secondary),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: pillColor.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tr(
                                context,
                                _activeDevice?.id == d.id
                                    ? '已连接'
                                    : d.match.requiresEncryptionKey
                                    ? '需密钥'
                                    : '连接',
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: pillColor,
                              ),
                            ),
                          ),
                          onTap: () => _connectDevice(d),
                        );
                      },
                    ),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _card(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: ListTile(
              key: const ValueKey('ble-profile-tile'),
              dense: true,
              visualDensity: const VisualDensity(vertical: -1),
              minLeadingWidth: 26,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                CupertinoIcons.person_crop_circle,
                size: 22,
                color: p.accentColor,
              ),
              title: Text(
                tr(context, '体成分计算档案'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                _biaProfile.canEstimateBia
                    ? profileSummary
                    : '$profileSummary · ${tr(context, '补充性别与出生年份后自动估算体脂')}',
                style: TextStyle(fontSize: 12, color: p.secondary),
              ),
              trailing: Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: p.secondary,
              ),
              onTap: _editBiaProfile,
            ),
          ),
          const SizedBox(height: 12),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, '支持协议与品牌'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final b in brandChips)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: p.raised,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          b,
                          style: TextStyle(fontSize: 11.5, color: p.text),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                InkWell(
                  key: const ValueKey('ble-scale-diag-toggle'),
                  onTap:
                      () =>
                          setState(() => _showDiagnostics = !_showDiagnostics),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.waveform_path,
                          size: 15,
                          color: p.secondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr(context, '蓝牙报文诊断'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.secondary,
                            ),
                          ),
                        ),
                        Icon(
                          _showDiagnostics
                              ? CupertinoIcons.chevron_up
                              : CupertinoIcons.chevron_down,
                          size: 14,
                          color: p.secondary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showDiagnostics) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.raised,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      _diagLogs.isEmpty
                          ? tr(context, '暂无报文记录，连接体脂秤后将在此显示 UUID 与原始数据')
                          : _diagLogs.take(20).join('\n'),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: p.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: const ValueKey('ble-scale-diag-copy'),
                      onPressed: _copyDiagnostics,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      icon: const Icon(CupertinoIcons.doc_on_doc, size: 13),
                      label: Text(tr(context, '复制诊断信息')),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String localizedValueUnit(String raw) => raw.replaceAll('岁', 'yrs');

class _BiaProfileSheet extends StatefulWidget {
  final double initialHeight;
  final bool? initialIsMale;
  final int? initialBirthYear;

  const _BiaProfileSheet({
    required this.initialHeight,
    required this.initialIsMale,
    required this.initialBirthYear,
  });

  @override
  State<_BiaProfileSheet> createState() => _BiaProfileSheetState();
}

class _BiaProfileSheetState extends State<_BiaProfileSheet> {
  late bool? _selectedMale = widget.initialIsMale;
  late final TextEditingController _heightCtrl = TextEditingController(
    text:
        widget.initialHeight % 1 == 0
            ? widget.initialHeight.toStringAsFixed(0)
            : widget.initialHeight.toStringAsFixed(1),
  );
  late final TextEditingController _birthCtrl = TextEditingController(
    text: widget.initialBirthYear?.toString() ?? '',
  );
  String? _heightError;
  String? _birthError;

  @override
  void dispose() {
    _heightCtrl.dispose();
    _birthCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsedHeight = double.tryParse(_heightCtrl.text.trim());
    final validHeight =
        parsedHeight != null &&
                parsedHeight.isFinite &&
                parsedHeight >= 80 &&
                parsedHeight <= 250
            ? parsedHeight
            : null;
    final rawBirth = _birthCtrl.text.trim();
    final parsedBirth =
        rawBirth.isEmpty ? null : validBirthYear(int.tryParse(rawBirth));
    final nextHeightError =
        validHeight == null ? tr(context, '请输入 80–250 cm') : null;
    final nextBirthError =
        rawBirth.isNotEmpty && parsedBirth == null
            ? tr(context, '请输入有效出生年份')
            : null;
    if (nextHeightError != _heightError || nextBirthError != _birthError) {
      setState(() {
        _heightError = nextHeightError;
        _birthError = nextBirthError;
      });
    }
    if (validHeight == null || nextBirthError != null) return;
    Navigator.pop(context, (
      height: validHeight,
      isMale: _selectedMale,
      birthYear: parsedBirth,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, '体成分计算档案'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              tr(context, '用于本地 BIA 公式估算体脂与肌肉量，与设置页「身体档案」同步'),
              style: TextStyle(fontSize: 12.5, color: p.secondary),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('ble-profile-height'),
              controller: _heightCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: tr(context, '身高 cm'),
                hintText: '170',
                errorText: _heightError,
              ),
              onChanged: (_) {
                if (_heightError != null) {
                  setState(() => _heightError = null);
                }
              },
            ),
            const SizedBox(height: 14),
            Text(
              tr(context, '性别'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: Text(tr(context, '男'))),
                ButtonSegment(value: false, label: Text(tr(context, '女'))),
              ],
              selected:
                  _selectedMale == null
                      ? const <bool>{}
                      : <bool>{_selectedMale!},
              emptySelectionAllowed: true,
              onSelectionChanged:
                  (next) => setState(
                    () => _selectedMale = next.isEmpty ? null : next.first,
                  ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('ble-profile-birthyear'),
              controller: _birthCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: tr(context, '出生年份'),
                hintText: '1995',
                errorText: _birthError,
              ),
              onChanged: (_) {
                if (_birthError != null) {
                  setState(() => _birthError = null);
                }
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('ble-profile-save-btn'),
                onPressed: _submit,
                child: Text(tr(context, '保存')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
