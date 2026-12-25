import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'activity_core.dart';
import 'activity_service.dart';
import 'design.dart';
import 'food_charts.dart';
import 'language.dart';
import 'model.dart';

class ActivityPage extends StatefulWidget {
  final ActivityData initial;
  final double referenceWeightKg;
  final ActivityService? service;
  final Future<bool> Function(ActivityData next) onSave;
  final VoidCallback? onSettingsChanged;

  const ActivityPage({
    super.key,
    required this.initial,
    required this.referenceWeightKg,
    required this.onSave,
    this.service,
    this.onSettingsChanged,
  });

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  late final ActivityService _service = widget.service ?? ActivityService();
  late ActivityData _data = widget.initial;
  ActivitySettings _settings = const ActivitySettings();
  bool _ready = false;
  bool _busy = false;
  bool? _healthAvailable;
  bool? _pedometerAvailable;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final settings = await ActivitySettings.load();
    bool? healthOk;
    bool? pedOk;
    if (_service.supported) {
      healthOk = await _service.isHealthAvailable();
      pedOk = await _service.isPedometerAvailable();
    } else {
      healthOk = false;
      pedOk = false;
    }
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _healthAvailable = healthOk;
      _pedometerAvailable = pedOk;
      _ready = true;
    });
  }

  Future<void> _saveData(ActivityData next) async {
    final ok = await widget.onSave(next);
    if (ok && mounted) {
      setState(() => _data = next);
    }
  }

  Future<void> _refreshAll() async {
    if (_busy || !_service.supported) return;
    setState(() {
      _busy = true;
      _status = tr(context, '正在刷新运动数据…');
    });
    try {
      final result = await _service.syncEnabledSources(settings: _settings);
      if (result.days.isNotEmpty) {
        final next = _data.mergeDays(result.days);
        await _saveData(next);
      }
      if (!mounted) return;
      setState(() {
        if (result.days.isEmpty) {
          _status = [
            tr(context, '暂未读到新的运动数据，请先开启下方的健康同步或本机计步。'),
            ...result.notices.map((n) => tr(context, n)),
          ].join('\n');
        } else {
          _status = [
            tr(context, '已刷新 ${result.days.length} 天运动数据。'),
            ...result.notices.map((n) => tr(context, n)),
          ].join('\n');
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status = tr(context, '刷新失败，本地运动记录已保留。'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncHealth() async {
    if (_busy || !_service.supported) return;
    setState(() {
      _busy = true;
      _status = tr(context, '正在请求授权并读取运动数据…');
    });
    try {
      final result = await _service.readHealthActivity(
        days: _settings.syncDays,
        requestAccess: true,
      );
      await ActivitySettings.setHealthConnected(
        connected: true,
        autoSync: true,
        days: _settings.syncDays,
      );
      final updatedSettings = await ActivitySettings.load();
      widget.onSettingsChanged?.call();
      if (result.days.isNotEmpty) {
        final next = _data.mergeDays(result.days);
        await _saveData(next);
      }
      if (!mounted) return;
      setState(() {
        _settings = updatedSettings;
        _status =
            result.days.isEmpty
                ? [
                  tr(context, '未读到系统健康运动数据。请确认权限已开启，且手表或健康 App 已写入数据。'),
                  ...result.notices.map((n) => tr(context, n)),
                ].join('\n')
                : [
                  tr(context, '已同步 ${result.days.length} 天运动数据。'),
                  ...result.notices.map((n) => tr(context, n)),
                ].join('\n');
      });
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _status = tr(
                context,
                '读取失败，请检查系统健康服务是否可用及读取权限。',
              ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHealthAutoSync(bool value) async {
    await ActivitySettings.setHealthAutoSync(value);
    widget.onSettingsChanged?.call();
    if (!mounted) return;
    setState(() {
      _settings = ActivitySettings(
        healthAutoSync: value,
        healthConnected: _settings.healthConnected,
        pedometerEnabled: _settings.pedometerEnabled,
        androidBgSteps: _settings.androidBgSteps,
        autoFillFoodBurn: _settings.autoFillFoodBurn,
        syncDays: _settings.syncDays,
      );
    });
  }

  Future<void> _changeSyncDays(int days) async {
    await ActivitySettings.setSyncDays(days);
    widget.onSettingsChanged?.call();
    if (!mounted) return;
    setState(() {
      _settings = ActivitySettings(
        healthAutoSync: _settings.healthAutoSync,
        healthConnected: _settings.healthConnected,
        pedometerEnabled: _settings.pedometerEnabled,
        androidBgSteps: _settings.androidBgSteps,
        autoFillFoodBurn: _settings.autoFillFoodBurn,
        syncDays: days,
      );
    });
  }

  Future<void> _togglePedometer(bool value) async {
    if (_busy) return;
    if (!value) {
      await ActivitySettings.setPedometerEnabled(false);
      if (_service.android && _settings.androidBgSteps) {
        await _service.setAndroidBackgroundTracking(false);
        await ActivitySettings.setAndroidBgSteps(false);
      }
      widget.onSettingsChanged?.call();
      if (!mounted) return;
      setState(() {
        _settings = ActivitySettings(
          healthAutoSync: _settings.healthAutoSync,
          healthConnected: _settings.healthConnected,
          pedometerEnabled: false,
          androidBgSteps: false,
          autoFillFoodBurn: _settings.autoFillFoodBurn,
          syncDays: _settings.syncDays,
        );
        _status = tr(context, '已关闭本机硬件计步。');
      });
      return;
    }

    setState(() {
      _busy = true;
      _status = tr(context, '正在请求运动与健身权限…');
    });
    try {
      final result = await _service.readPedometerActivity(
        days: _service.ios ? 7 : 14,
        requestAccess: true,
      );
      final hasPerm =
          result.days.isNotEmpty || await _service.hasPedometerPermission();
      if (!hasPerm) {
        if (!mounted) return;
        setState(() {
          _status = [
            tr(context, '未能启用本机计步。请在系统设置中允许运动与健身权限。'),
            ...result.notices.map((n) => tr(context, n)),
          ].join('\n');
        });
        return;
      }
      await ActivitySettings.setPedometerEnabled(true);
      widget.onSettingsChanged?.call();
      if (result.days.isNotEmpty) {
        final next = _data.mergeDays(result.days);
        await _saveData(next);
      }
      if (!mounted) return;
      setState(() {
        _settings = ActivitySettings(
          healthAutoSync: _settings.healthAutoSync,
          healthConnected: _settings.healthConnected,
          pedometerEnabled: true,
          androidBgSteps: _settings.androidBgSteps,
          autoFillFoodBurn: _settings.autoFillFoodBurn,
          syncDays: _settings.syncDays,
        );
        _status =
            result.days.isNotEmpty
                ? tr(context, '已启用本机计步，同步到 ${result.days.length} 天记录。')
                : tr(context, '已启用本机计步，开始走动后会自动记录今日步数。');
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status = tr(context, '启用本机计步失败，请检查设备权限。'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAndroidBg(bool value) async {
    if (_busy || !_service.android) return;
    setState(() => _busy = true);
    try {
      final ok = await _service.setAndroidBackgroundTracking(value);
      final applied = value ? ok : false;
      await ActivitySettings.setAndroidBgSteps(applied);
      widget.onSettingsChanged?.call();
      if (!mounted) return;
      setState(() {
        _settings = ActivitySettings(
          healthAutoSync: _settings.healthAutoSync,
          healthConnected: _settings.healthConnected,
          pedometerEnabled: _settings.pedometerEnabled,
          androidBgSteps: applied,
          autoFillFoodBurn: _settings.autoFillFoodBurn,
          syncDays: _settings.syncDays,
        );
        _status =
            applied
                ? tr(context, '已开启高精度后台计步通知。')
                : value
                ? tr(context, '开启后台计步失败，请确认已允许活动识别权限。')
                : tr(context, '已关闭高精度后台计步通知。');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAutoFillFood(bool value) async {
    await ActivitySettings.setAutoFillFoodBurn(value);
    widget.onSettingsChanged?.call();
    if (!mounted) return;
    setState(() {
      _settings = ActivitySettings(
        healthAutoSync: _settings.healthAutoSync,
        healthConnected: _settings.healthConnected,
        pedometerEnabled: _settings.pedometerEnabled,
        androidBgSteps: _settings.androidBgSteps,
        autoFillFoodBurn: value,
        syncDays: _settings.syncDays,
      );
    });
  }

  Future<void> _editStepGoal() async {
    const presets = [6000, 8000, 10000, 12000];
    final controller = TextEditingController(text: '${_data.stepGoal}');
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(tr(ctx, '每日步数目标')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in presets)
                    ChoiceChip(
                      label: Text(formatSteps(preset)),
                      selected: _data.stepGoal == preset,
                      onSelected: (_) => Navigator.pop(ctx, preset),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr(ctx, '自定义目标（步）'),
                  hintText: '1000–50000',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr(ctx, '取消')),
            ),
            FilledButton(
              onPressed: () {
                final parsed = int.tryParse(controller.text.trim());
                if (parsed == null) return;
                Navigator.pop(ctx, parsed.clamp(1000, 50000));
              },
              child: Text(tr(ctx, '保存')),
            ),
          ],
        );
      },
    );
    Future.delayed(
      const Duration(milliseconds: 500),
      controller.dispose,
    );
    if (chosen == null || chosen == _data.stepGoal || !mounted) return;
    await _saveData(_data.copyWith(stepGoal: chosen));
  }

  Future<void> _clearAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(tr(ctx, '清空本地运动记录？')),
            content: Text(
              tr(ctx, '仅清空 Poise 内保存的步数与锻炼副本，不会修改系统健康数据。'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr(ctx, '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr(ctx, '清空')),
              ),
            ],
          ),
    );
    if (yes != true || !mounted) return;
    await _saveData(ActivityData(stepGoal: _data.stepGoal));
    if (mounted) {
      setState(() => _status = tr(context, '已清空本地运动记录。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final todayKey = dateLabel(dayOf(DateTime.now()));
    final todayLog = _data.day(todayKey);
    final todaySteps = todayLog.steps;
    final progress =
        todaySteps == null || _data.stepGoal <= 0
            ? 0.0
            : (todaySteps / _data.stepGoal).clamp(0.0, 1.0);
    final burn = todayLog.effectiveBurnKcal(weightKg: widget.referenceWeightKg);
    final recentDays =
        _data.days.values.where((d) => !d.isEmpty).toList()
          ..sort((a, b) => b.date.compareTo(a.date));

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '运动与步数')),
        actions: [
          if (_service.supported)
            IconButton(
              onPressed: _busy || !_ready ? null : _refreshAll,
              tooltip: tr(context, '立即刷新'),
              icon:
                  _busy
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // Today hero card.
              Container(
                padding: const EdgeInsets.all(18),
                decoration: poiseCardDecoration(context, radius: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppleRing(
                          size: 64,
                          strokeWidth: 6.2,
                          progress: progress,
                          color: p.accentColor,
                          child: Icon(
                            Icons.directions_walk_rounded,
                            size: 24,
                            color: p.accentColor,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(context, '今日步数'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      todaySteps == null
                                          ? '—'
                                          : formatSteps(todaySteps),
                                      key: const ValueKey('activity-today-steps'),
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.9,
                                        color: p.text,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      tr(context, '步'),
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: p.secondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  InkWell(
                                    key: const ValueKey('activity-goal-btn'),
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: _editStepGoal,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.raised,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        '${tr(context, '目标')} ${formatSteps(_data.stepGoal)} ✎',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.secondary,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (todayLog.source != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.accentColor.withValues(
                                          alpha: isDark ? .18 : .1,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        tr(context, todayLog.source!.label),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.accentColor,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (burn != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            CupertinoIcons.flame_fill,
                            size: 15,
                            color: p.warmAccent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${tr(context, todayLog.isBurnEstimated ? '步数估算消耗' : '活动消耗')} ${burn.round()} kcal',
                              style: TextStyle(
                                fontSize: 13,
                                color: p.text,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (todayLog.workouts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      for (final w in todayLog.workouts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.fitness_center_rounded,
                                size: 15,
                                color: p.cyanAccent,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${tr(context, w.typeLabel)} · ${w.durationMinutes} ${tr(context, '分钟')}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.text,
                                  ),
                                ),
                              ),
                              if (w.kcal != null)
                                Text(
                                  '${w.kcal!.round()} kcal',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.secondary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentColor.withValues(alpha: isDark ? .14 : .08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _status,
                    style: TextStyle(fontSize: 12.5, color: p.text),
                  ),
                ),
              ],
              const SizedBox(height: 14),

              // Layer 1: HealthKit / Health Connect.
              Container(
                padding: const EdgeInsets.all(16),
                decoration: poiseCardDecoration(context, radius: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        settingIcon(
                          CupertinoIcons.heart_fill,
                          const Color(0xFFDE6D85),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(
                                  context,
                                  _service.supported
                                      ? _service.healthPlatformName
                                      : '系统健康同步',
                                ),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: p.text,
                                ),
                              ),
                              Text(
                                tr(context, '步数 · 活动消耗 · 锻炼记录'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        context,
                        !_service.supported
                            ? '系统健康运动同步仅支持 Android / iOS 原生 App。'
                            : _service.ios
                            ? '支持读取 Apple Watch 与 iPhone 汇总的每日步数、活动热量与锻炼记录；免费自签版本无 HealthKit 权限时请使用下方本机计步。'
                            : '优先通过 Health Connect 读取手机及穿戴设备（Pixel / 三星 / 国际版小米 / Zepp / Garmin 等）同步的数据；国行华为、OPPO、vivo 可配合 Health Sync 桥接，或直接使用下方本机计步。',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: p.secondary,
                        height: 1.45,
                      ),
                    ),
                    if (_service.supported) ...[
                      const SizedBox(height: 12),
                      AppleSegments<int>(
                        value: _settings.syncDays == 7 ? 7 : 30,
                        items: const {7: '近 7 天', 30: '近 30 天'},
                        onChanged: _busy ? (_) {} : _changeSyncDays,
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        key: const ValueKey('activity-health-autosync-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr(context, '打开 App 自动同步')),
                        value: _settings.healthAutoSync,
                        onChanged:
                            _busy || !_ready ? null : _toggleHealthAutoSync,
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const ValueKey('activity-sync-health-btn'),
                          onPressed:
                              _busy || !_ready || _healthAvailable != true
                                  ? null
                                  : _syncHealth,
                          icon: const Icon(Icons.sync_rounded, size: 18),
                          label: Text(tr(context, '授权并同步运动数据')),
                        ),
                      ),
                      if (_healthAvailable == false && _service.android) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed:
                                _busy
                                    ? null
                                    : () => _service.installHealthConnect(),
                            child: Text(tr(context, '安装或更新 Health Connect')),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Layer 2: Device hardware pedometer.
              Container(
                padding: const EdgeInsets.all(16),
                decoration: poiseCardDecoration(context, radius: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        settingIcon(
                          Icons.directions_walk_rounded,
                          const Color(0xFF00A870),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(context, '本机硬件计步'),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: p.text,
                                ),
                              ),
                              Text(
                                tr(
                                  context,
                                  _service.ios
                                      ? 'CoreMotion 运动协处理器（近 7 天）'
                                      : '小米 · vivo · OPPO · 华为/荣耀通用',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        context,
                        !_service.supported
                            ? '网页预览不支持读取硬件计步传感器。'
                            : _service.ios
                            ? '直接读取 iPhone 协处理器缓存的最近 7 天步数与距离，无需 HealthKit 权限，免费自签也可正常使用。'
                            : '直接读取安卓硬件计步传感器，不依赖谷歌框架。系统健康同步可用时自动优先使用系统健康步数，不会重复叠加。',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: p.secondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      key: const ValueKey('activity-pedometer-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr(context, '启用本机硬件计步')),
                      subtitle:
                          _pedometerAvailable == false && _service.supported
                              ? Text(tr(context, '当前设备未检测到硬件计步传感器'))
                              : null,
                      value: _settings.pedometerEnabled,
                      onChanged:
                          _busy || !_ready || !_service.supported
                              ? null
                              : _togglePedometer,
                    ),
                    if (_service.android && _settings.pedometerEnabled)
                      SwitchListTile(
                        key: const ValueKey('activity-android-bg-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr(context, '高精度计步（常驻状态栏通知）')),
                        subtitle: Text(
                          tr(
                            context,
                            '默认关闭。开启后通过低功耗静默通知减少国行系统冻结导致的跨天误差。',
                          ),
                        ),
                        value: _settings.androidBgSteps,
                        onChanged: _busy ? null : _toggleAndroidBg,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Food linkage card.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: poiseCardDecoration(context, radius: 22),
                child: SwitchListTile(
                  key: const ValueKey('activity-autofill-food-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr(context, '自动同步到饮食「运动消耗」')),
                  subtitle: Text(
                    tr(
                      context,
                      '无手动填写时自动使用活动消耗；若无活动热量则按步数估算。',
                    ),
                  ),
                  value: _settings.autoFillFoodBurn,
                  onChanged: _busy || !_ready ? null : _toggleAutoFillFood,
                ),
              ),

              if (recentDays.isNotEmpty) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '近期运动记录'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _clearAll,
                      child: Text(tr(context, '清空本地运动记录')),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final day in recentDays.take(7))
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: poiseCardDecoration(context, radius: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                day.date,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (day.source != null || day.workouts.isNotEmpty)
                                Text(
                                  [
                                    if (day.source != null)
                                      tr(context, day.source!.label),
                                    if (day.workouts.isNotEmpty)
                                      tr(
                                        context,
                                        '${day.workouts.length} 次锻炼',
                                      ),
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              day.steps == null
                                  ? '—'
                                  : '${formatSteps(day.steps!)} ${tr(context, '步')}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color:
                                    (day.steps ?? 0) >= _data.stepGoal
                                        ? p.greenAccent
                                        : p.text,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (day.effectiveBurnKcal(
                                  weightKg: widget.referenceWeightKg,
                                ) !=
                                null)
                              Text(
                                '${day.effectiveBurnKcal(weightKg: widget.referenceWeightKg)!.round()} kcal${day.isBurnEstimated ? ' (${tr(context, '估')})' : ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.secondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
