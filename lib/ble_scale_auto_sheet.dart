import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ble_scale_protocols.dart';
import 'ble_scale_service.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'scale_bia.dart';

enum BleScaleAutoPhase {
  idle,
  watching,
  connecting,
  weighing,
  locked,
  saved,
  disconnected,
}

class BleScaleAutoController extends ChangeNotifier {
  final BleScaleTransport transport;
  final BodyData Function() getBodyData;
  final Future<bool> Function(BodyData next) onSaveBodyData;
  final VoidCallback onOpenSheet;
  final Duration idleTimeout;
  final Duration cooldown;
  final Duration retryBackoff;

  BleScaleAutoPhase _phase = BleScaleAutoPhase.idle;
  BleScaleSettings _settings = const BleScaleSettings();
  BleDiscoveredScale? _device;
  ScaleReading? _reading;
  BiaBodyComposition? _composition;
  String? _savedRecordId;
  String? _lastSavedSignature;
  bool _saving = false;
  bool _paused = false;
  bool _disposed = false;
  bool _sheetOpen = false;
  bool _starting = false;
  bool _hapticFired = false;
  DateTime? _cooldownUntil;

  StreamSubscription<BleDiscoveredScale>? _watchSub;
  StreamSubscription<ScaleReading>? _deviceSub;
  Timer? _idleTimer;
  Timer? _cooldownTimer;
  Timer? _backoffTimer;

  BleScaleAutoController({
    required this.transport,
    required this.getBodyData,
    required this.onSaveBodyData,
    required this.onOpenSheet,
    this.idleTimeout = const Duration(seconds: 12),
    this.cooldown = const Duration(seconds: 12),
    this.retryBackoff = const Duration(seconds: 3),
  });

  BleScaleAutoPhase get phase => _phase;
  BleScaleSettings get settings => _settings;
  BleDiscoveredScale? get device => _device;
  ScaleReading? get reading => _reading;
  BiaBodyComposition? get composition => _composition;
  String? get savedRecordId => _savedRecordId;
  bool get saving => _saving;
  bool get autoSaveOnLock => _settings.autoSaveOnLock;
  bool get isSheetOpen => _sheetOpen;

  BiaUserProfile get _biaProfile {
    final body = getBodyData();
    final all = body.allRecords;
    return BiaUserProfile(
      heightCm: body.height,
      birthYear: body.birthYear ?? validBirthYear(_settings.birthYear),
      isMale: body.isMale ?? _settings.isMale,
      currentWeightKg: all.isEmpty ? body.goal : all.last.kg,
      goalWeightKg: body.goal,
    );
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> startIfEligible() async {
    if (_disposed ||
        _paused ||
        _sheetOpen ||
        _starting ||
        !transport.supportsAutoWatch ||
        _watchSub != null ||
        _deviceSub != null) {
      return;
    }

    final cooldownUntil = _cooldownUntil;
    if (cooldownUntil != null) {
      final remaining = cooldownUntil.difference(DateTime.now());
      if (remaining > Duration.zero) {
        _cooldownTimer?.cancel();
        _cooldownTimer = Timer(remaining, () => unawaited(startIfEligible()));
        return;
      }
      _cooldownUntil = null;
    }

    _starting = true;
    try {
      final loaded = await BleScaleSettings.load();
      _settings = loaded;
      if (_disposed || _paused || _sheetOpen) return;

      final deviceId = loaded.savedDeviceId;
      if (deviceId == null || deviceId.isEmpty || !loaded.autoWatchOnOpen) {
        _phase = BleScaleAutoPhase.idle;
        _emit();
        return;
      }

      // Silent foreground check only — never prompt OS permission dialogs.
      final hasPerm = await transport.hasPermissions();
      if (!hasPerm || _disposed || _paused || _sheetOpen) return;

      final btOn = await transport.isBluetoothOn();
      if (!btOn || _disposed || _paused || _sheetOpen) return;

      if (_watchSub != null || _deviceSub != null) return;
      _phase = BleScaleAutoPhase.watching;
      _emit();

      _watchSub = transport
          .watchForDevice(
            deviceId,
            fallbackFamily: loaded.savedFamily,
            fallbackName: loaded.savedDeviceName,
          )
          .listen(
            (discovered) {
              if (_disposed || _paused || _sheetOpen) return;
              if (discovered.match.requiresEncryptionKey) return;
              unawaited(_onDeviceDetected(discovered));
            },
            onError: (_) {
              _clearWatchSub();
              if (!_disposed && !_paused && !_sheetOpen) {
                _phase = BleScaleAutoPhase.idle;
                _emit();
                _scheduleRetry();
              }
            },
            onDone: () {
              _clearWatchSub();
              if (!_disposed && !_paused && !_sheetOpen && _deviceSub == null) {
                _phase = BleScaleAutoPhase.idle;
                _emit();
                _scheduleRetry();
              }
            },
          );
    } catch (_) {
      if (!_disposed) {
        _phase = BleScaleAutoPhase.idle;
        _emit();
      }
    } finally {
      _starting = false;
    }
  }

  void _clearWatchSub() {
    _watchSub = null;
  }

  void _stopWatching() {
    final sub = _watchSub;
    _watchSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }

  void _scheduleRetry() {
    if (_disposed || _paused || _sheetOpen) return;
    _backoffTimer?.cancel();
    _backoffTimer = Timer(retryBackoff, () => unawaited(startIfEligible()));
  }

  Future<void> _onDeviceDetected(BleDiscoveredScale discovered) async {
    if (_deviceSub != null || _disposed || _paused || _sheetOpen) return;
    _stopWatching();
    _backoffTimer?.cancel();
    _idleTimer?.cancel();

    _device = discovered;
    _reading = null;
    _composition = null;
    _savedRecordId = null;
    _lastSavedSignature = null;
    _hapticFired = false;
    _phase = BleScaleAutoPhase.connecting;
    _emit();

    _idleTimer = Timer(idleTimeout, () => unawaited(_handleSilentTimeout()));

    _deviceSub = transport
        .connectAndListen(discovered, profile: _biaProfile)
        .listen(
          (r) => _handleReading(discovered, r),
          onError: (_) => _handleDeviceEnded(),
          onDone: _handleDeviceEnded,
        );

    // If a passive broadcast already carried a live reading > 0, handle it.
    final live = discovered.liveReading;
    if (live != null && live.kg > 0) {
      _handleReading(discovered, live);
    }
  }

  void _handleReading(BleDiscoveredScale discovered, ScaleReading r) {
    if (_disposed || r.kg <= 0) return;
    _idleTimer?.cancel();
    _device = discovered;
    _reading = r;
    _composition = _computeComposition(r);

    final alreadySaved =
        _savedRecordId != null &&
        _lastSavedSignature == _signatureOf(r, discovered);
    if (!alreadySaved) {
      _phase =
          r.stabilized ? BleScaleAutoPhase.locked : BleScaleAutoPhase.weighing;
    }

    if (!_sheetOpen) {
      _sheetOpen = true;
      onOpenSheet();
    }

    if (r.stabilized && !_hapticFired) {
      _hapticFired = true;
      unawaited(HapticFeedback.mediumImpact().catchError((_) {}));
    }

    _emit();

    // Late-BIA upgrade: if already saved weight-only and impedance arrives, update in place.
    final savedId = _savedRecordId;
    if (r.stabilized &&
        savedId != null &&
        !alreadySaved &&
        (r.impedanceOhm != null || r.fatPercent != null) &&
        !_saving) {
      unawaited(saveCurrentReading(upgradeRecordId: savedId));
      return;
    }

    if (r.stabilized &&
        _settings.autoSaveOnLock &&
        _savedRecordId == null &&
        !_saving) {
      unawaited(saveCurrentReading());
    }
  }

  void _handleDeviceEnded() {
    _idleTimer?.cancel();
    _deviceSub = null;
    if (_disposed) return;

    if (!_sheetOpen) {
      _device = null;
      _reading = null;
      _composition = null;
      _phase = BleScaleAutoPhase.idle;
      _emit();
      _scheduleRetry();
      return;
    }

    if (_phase == BleScaleAutoPhase.connecting ||
        _phase == BleScaleAutoPhase.weighing) {
      _phase = BleScaleAutoPhase.disconnected;
      _emit();
    }
  }

  Future<void> _handleSilentTimeout() async {
    if (_disposed || _sheetOpen) return;
    final sub = _deviceSub;
    _deviceSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final active = _device;
    if (active != null && !active.match.passiveAdvertisementOnly) {
      unawaited(transport.disconnect(active.id).catchError((_) {}));
    }
    _device = null;
    _reading = null;
    _composition = null;
    _phase = BleScaleAutoPhase.idle;
    _emit();
    _scheduleRetry();
  }

  BiaBodyComposition? _computeComposition(ScaleReading r) {
    final impedance = r.impedanceOhm;
    if (impedance == null) return null;
    final age = _biaProfile.ageAt(r.timestamp);
    final isMale = _biaProfile.isMale;
    if (age == null || isMale == null) return null;
    return estimateBodyComposition(
      weightKg: r.kg,
      heightCm: getBodyData().height,
      impedanceOhm: impedance,
      age: age,
      isMale: isMale,
    );
  }

  String _signatureOf(ScaleReading r, BleDiscoveredScale? d) =>
      '${d?.id ?? 'adv'}:${r.kg.toStringAsFixed(2)}:${r.impedanceOhm ?? 0}:${r.timestamp.year}-${r.timestamp.month}-${r.timestamp.day}-${r.timestamp.hour}-${r.timestamp.minute}';

  Future<bool> saveCurrentReading({String? upgradeRecordId}) async {
    final r = _reading;
    if (r == null || _saving || _disposed) return false;
    final sig = _signatureOf(r, _device);
    if (upgradeRecordId == null &&
        _savedRecordId != null &&
        _lastSavedSignature == sig) {
      return true;
    }

    _saving = true;
    _emit();
    try {
      final comp = _composition ?? _computeComposition(r);
      final fat = r.fatPercent ?? comp?.fatPercent;
      final extras = <String, String>{
        if (comp != null) ...comp.toExtrasMap(),
        if (r.impedanceOhm != null) '电阻抗': '${r.impedanceOhm} Ω',
        if (r.heartRateBpm != null) '心率': '${r.heartRateBpm} bpm',
      };
      final id =
          upgradeRecordId ??
          'ble:${r.timestamp.millisecondsSinceEpoch}:${r.kg.round()}';
      final record = Measurement(
        id: id,
        time: r.timestamp,
        kg: r.kg,
        fat: fat,
        note: '蓝牙体脂秤 · ${_device?.name ?? r.family.name}',
        extras: extras,
      );
      final current = getBodyData();
      final nextRecords =
          upgradeRecordId != null
              ? [...current.records.where((e) => e.id != upgradeRecordId), record]
              : [...current.records, record];
      final next = current.copyWith(records: nextRecords);
      final ok = await onSaveBodyData(next);
      if (ok && !_disposed) {
        _savedRecordId = id;
        _lastSavedSignature = sig;
        _phase = BleScaleAutoPhase.saved;
        _emit();
      }
      return ok;
    } finally {
      _saving = false;
      _emit();
    }
  }

  Future<bool> undoSavedReading() async {
    final id = _savedRecordId;
    if (id == null || _saving || _disposed) return false;

    _saving = true;
    _emit();
    try {
      final current = getBodyData();
      final next = current.copyWith(
        records: current.records.where((e) => e.id != id).toList(),
      );
      final ok = await onSaveBodyData(next);
      if (ok && !_disposed) {
        _savedRecordId = null;
        _lastSavedSignature = null;
        _phase = BleScaleAutoPhase.locked;
        _emit();
      }
      return ok;
    } finally {
      _saving = false;
      _emit();
    }
  }

  Future<void> pause() async {
    _paused = true;
    _cooldownTimer?.cancel();
    _idleTimer?.cancel();
    _backoffTimer?.cancel();
    _stopWatching();
    if (!_sheetOpen) {
      final sub = _deviceSub;
      _deviceSub = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
      final active = _device;
      _device = null;
      if (active != null && !active.match.passiveAdvertisementOnly) {
        unawaited(transport.disconnect(active.id).catchError((_) {}));
      }
      if (!_disposed) {
        _phase = BleScaleAutoPhase.idle;
        _emit();
      }
    }
  }

  void resume() {
    if (_disposed) return;
    _paused = false;
    unawaited(startIfEligible());
  }

  Future<void> onSheetClosed() async {
    _sheetOpen = false;
    _idleTimer?.cancel();
    final sub = _deviceSub;
    _deviceSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final active = _device;
    if (active != null && !active.match.passiveAdvertisementOnly) {
      unawaited(transport.disconnect(active.id).catchError((_) {}));
    }
    _device = null;
    _reading = null;
    _composition = null;
    _savedRecordId = null;
    _lastSavedSignature = null;
    _hapticFired = false;
    _cooldownUntil = DateTime.now().add(cooldown);

    if (!_disposed) {
      _phase = BleScaleAutoPhase.idle;
      _emit();
      if (!_paused) {
        _cooldownTimer?.cancel();
        _cooldownTimer = Timer(cooldown, () => unawaited(startIfEligible()));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cooldownTimer?.cancel();
    _idleTimer?.cancel();
    _backoffTimer?.cancel();
    _stopWatching();
    final sub = _deviceSub;
    _deviceSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final active = _device;
    if (active != null && !active.match.passiveAdvertisementOnly) {
      unawaited(transport.disconnect(active.id).catchError((_) {}));
    }
    super.dispose();
  }
}

class BleWeighingSheet extends StatefulWidget {
  final BleScaleAutoController controller;
  final BodyData Function() getBodyData;

  const BleWeighingSheet({
    super.key,
    required this.controller,
    required this.getBodyData,
  });

  @override
  State<BleWeighingSheet> createState() => _BleWeighingSheetState();
}

class _BleWeighingSheetState extends State<BleWeighingSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _auraCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncAnimation);
    _syncAnimation();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncAnimation);
    _auraCtrl.dispose();
    super.dispose();
  }

  void _syncAnimation() {
    final phase = widget.controller.phase;
    final active =
        phase == BleScaleAutoPhase.connecting ||
        phase == BleScaleAutoPhase.weighing;
    if (active) {
      if (!_auraCtrl.isAnimating) {
        _auraCtrl.repeat();
      }
    } else {
      if (_auraCtrl.isAnimating) {
        _auraCtrl.stop();
      }
    }
    if (mounted) setState(() {});
  }

  Measurement? _previousRecord(BodyData data, String? excludeId) {
    final candidates =
        data.records.where((r) => r.id != excludeId).toList()
          ..sort((a, b) => a.time.compareTo(b.time));
    return candidates.isEmpty ? null : candidates.last;
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final english = isEnglish(context);
    final c = widget.controller;
    final phase = c.phase;
    final reading = c.reading;
    final comp = c.composition;
    final view = widget.getBodyData().forLanguage(english: english);

    final isDone =
        phase == BleScaleAutoPhase.locked || phase == BleScaleAutoPhase.saved;
    final isWeighing =
        phase == BleScaleAutoPhase.weighing ||
        phase == BleScaleAutoPhase.connecting;
    const emerald = Color(0xFF22A06B);
    final ringColor =
        isDone
            ? emerald
            : phase == BleScaleAutoPhase.disconnected
            ? p.secondary
            : p.accentColor;

    final statusLabel = switch (phase) {
      BleScaleAutoPhase.saved =>
        c.autoSaveOnLock ? tr(context, '已自动保存') : tr(context, '已保存到身体记录'),
      BleScaleAutoPhase.locked => tr(context, '已锁定'),
      BleScaleAutoPhase.disconnected => tr(context, '体脂秤已断开'),
      _ =>
        reading?.measuringImpedance == true
            ? tr(context, '测量体脂中…')
            : tr(context, '正在称重…'),
    };

    final displayWeight =
        reading == null
            ? '--.-'
            : view.displayWeight(reading.kg).toStringAsFixed(2);
    final displayFat = reading?.fatPercent ?? comp?.fatPercent;

    String? deltaText;
    Color deltaColor = p.secondary;
    if (reading != null && isDone) {
      final prev = _previousRecord(widget.getBodyData(), c.savedRecordId);
      if (prev != null) {
        final diff =
            view.displayWeight(reading.kg) - view.displayWeight(prev.kg);
        final formatted =
            diff.abs() < 0.05
                ? '0.0 ${view.unit}'
                : '${diff > 0 ? '+' : ''}${diff.toStringAsFixed(1)} ${view.unit}';
        deltaText = tr(context, '较上次 $formatted');
        if (diff < -0.05) {
          deltaColor = emerald;
        } else if (diff > 0.05) {
          deltaColor = const Color(0xFFD99026);
        }
      } else {
        deltaText = tr(context, '首次记录');
      }
    }

    final width = MediaQuery.sizeOf(context).width;
    final ringSize = (width - 96).clamp(156.0, 200.0);

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: p.line, width: .6),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: p.line,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: ringColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.device?.name ?? tr(context, '蓝牙体脂秤'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ringColor.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ringColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: ringSize,
                height: ringSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _auraCtrl,
                        builder:
                            (_, _) => CustomPaint(
                              painter: _WeighingAuraPainter(
                                progress: _auraCtrl.value,
                                color: ringColor,
                                trackColor: p.line,
                                active: isWeighing,
                                completed: isDone,
                              ),
                            ),
                      ),
                    ),
                    AnimatedScale(
                      scale: isDone ? 1.0 : 0.96,
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutBack,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 34),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    displayWeight,
                                    key: const ValueKey(
                                      'ble-auto-weight-value',
                                    ),
                                    style: TextStyle(
                                      fontSize: 40,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.2,
                                      color: p.text,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    view.unit,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (deltaText != null) ...[
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: deltaColor.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  deltaText,
                                  key: const ValueKey('ble-auto-delta-badge'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: deltaColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child:
                    displayFat == null && comp == null
                        ? const SizedBox.shrink()
                        : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (displayFat != null)
                                _MetricPill(
                                  label:
                                      '${tr(context, '体脂率')} ${displayFat.toStringAsFixed(1)}%',
                                  color: p.accentColor,
                                  bg: p.accentColor.withValues(alpha: .12),
                                ),
                              if (comp != null)
                                for (final pill in comp.toPreviewPills(
                                  jin: view.jin,
                                  english: english,
                                ))
                                  _MetricPill(
                                    label: '${tr(context, pill.key)} ${pill.value}',
                                    color: p.text,
                                    bg: p.raised,
                                  ),
                              if (reading?.impedanceFailed == true &&
                                  comp == null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    tr(
                                      context,
                                      '未测到生物阻抗（需赤脚接触电极片），本次仅记录体重',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.secondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
              ),
              const SizedBox(height: 18),
              if (isWeighing) ...[
                Text(
                  tr(
                    context,
                    reading?.measuringImpedance == true
                        ? '体重已稳定，正在测量体脂（请赤脚保持站稳）…'
                        : '请赤脚保持站稳，等待读数锁定…',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: p.secondary),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('ble-auto-cancel-btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: p.secondary,
                    textStyle: const TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(tr(context, '取消')),
                ),
              ] else if (phase == BleScaleAutoPhase.saved) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      size: 16,
                      color: emerald,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        tr(context, '已保存到身体记录'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: emerald,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('ble-auto-undo-btn'),
                        onPressed:
                            c.saving
                                ? null
                                : () async {
                                  final ok = await c.undoSavedReading();
                                  if (ok && context.mounted) {
                                    ScaffoldMessenger.maybeOf(context)
                                      ?..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            tr(context, '已撤销本次记录'),
                                          ),
                                        ),
                                      );
                                  }
                                },
                        child: Text(tr(context, '撤销')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('ble-auto-done-btn'),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(tr(context, '完成')),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('ble-auto-save-btn'),
                    onPressed:
                        reading == null || c.saving
                            ? null
                            : () => unawaited(c.saveCurrentReading()),
                    icon: const Icon(CupertinoIcons.checkmark_alt, size: 15),
                    label: Text(
                      tr(context, c.saving ? '保存中…' : '保存此次测量'),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const ValueKey('ble-auto-dismiss-btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: p.secondary,
                    textStyle: const TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(tr(context, '忽略')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color bg;

  const _MetricPill({
    required this.label,
    required this.color,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _WeighingAuraPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;
  final bool active;
  final bool completed;

  const _WeighingAuraPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.active,
    required this.completed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.shortestSide * 0.40;
    final maxRipple = size.shortestSide * 0.5;

    if (active) {
      for (var i = 0; i < 3; i++) {
        final t = (progress + i / 3) % 1.0;
        final r = baseRadius + (maxRipple - baseRadius) * t;
        final alpha = (1.0 - t) * 0.28;
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..color = color.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * (1.0 - t * 0.5),
        );
      }
    } else if (completed) {
      canvas.drawCircle(
        center,
        baseRadius + 10,
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        center,
        baseRadius + 10,
        Paint()
          ..color = color.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // Inner track ring.
    canvas.drawCircle(
      center,
      baseRadius,
      Paint()
        ..color = completed ? color.withValues(alpha: 0.9) : trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = completed ? 3.5 : 2.5,
    );

    if (active) {
      final startAngle = progress * math.pi * 2 - math.pi / 2;
      final rect = Rect.fromCircle(center: center, radius: baseRadius);
      final arcPaint =
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, math.pi * 0.65, false, arcPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeighingAuraPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.active != active ||
      old.completed != completed;
}
