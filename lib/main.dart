import 'ai_chart.dart';
import 'ai_chat_page.dart';
import 'ai_config_sheet.dart';
import 'ai_floating_button.dart';
import 'ai_scheduler.dart';
import 'ai_service.dart';
import 'annual_report.dart';
import 'app_version.dart';
import 'calendar_export.dart';
import 'calendar_month_transition.dart';
import 'comparison_page.dart';
import 'record_detail_page.dart';
import 'support_author.dart';
import 'keep_page.dart';
import 'keep_icon.dart';
import 'form_sheet.dart';
import 'health_service.dart';
import 'health_sync.dart';
import 'language.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'model.dart';
import 'poise_charts.dart';
import 'store.dart';
import 'health_page.dart';
import 'file_import_page.dart';
import 'daily_records.dart';
import 'appearance.dart';
import 'ble_scale_auto_sheet.dart';
import 'ble_scale_page.dart';
import 'ble_scale_service.dart';
import 'manual_time.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BodyApp());
}

BodyData buildDemoBodyData(BodyData base, {DateTime? now}) {
  final anchor = now ?? DateTime.now();
  final records = List.generate(
    45,
    (i) => Measurement(
      id: 'demo-$i',
      time: DateTime(anchor.year, anchor.month, anchor.day - 44 + i, 7, 20),
      kg: 73 - i * .075 + sin(i * .8) * .3,
      fat: 24 - i * .045 + sin(i) * .15,
      note: '演示数据 · 非真实测量',
    ),
  );
  return base.copyWith(
    records: records,
    height: base.height,
    goal: base.goal,
    isMale: base.isMale ?? true,
    birthYear: base.birthYear ?? 1994,
  );
}

({bool autoDemo, AppLanguage? lang, ThemeMode? theme}) parseWebDemoParams(
  Uri? uri,
) {
  if (uri == null) return (autoDemo: false, lang: null, theme: null);
  final q = uri.queryParameters;
  final demoRaw = (q['demo'] ?? '').toLowerCase();
  final langRaw = (q['lang'] ?? '').toLowerCase();
  final themeRaw = (q['theme'] ?? '').toLowerCase();
  return (
    autoDemo: demoRaw == '1' || demoRaw == 'true',
    lang: switch (langRaw) {
      'en' => AppLanguage.en,
      'zh' => AppLanguage.zh,
      _ => null,
    },
    theme: switch (themeRaw) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => null,
    },
  );
}

class BodyApp extends StatefulWidget {
  final HealthService? healthService;
  final GeminiBodyService? aiService;
  final AiScheduler? aiScheduler;
  final BleScaleTransport? bleScaleTransport;
  final Uri? initialUri;
  const BodyApp({
    super.key,
    this.healthService,
    this.aiService,
    this.aiScheduler,
    this.bleScaleTransport,
    this.initialUri,
  });
  @override
  State<BodyApp> createState() => _BodyAppState();
}

class _BodyAppState extends State<BodyApp> {
  final appearance = AppearanceStore();
  ThemeMode mode = ThemeMode.system;
  AppLanguage language = AppLanguage.zh;
  bool autoLoadDemo = false;
  final languageStore = LanguageStore();
  bool ready = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final params = parseWebDemoParams(
      widget.initialUri ?? (kIsWeb ? Uri.base : null),
    );
    ThemeMode value;
    try {
      value = await appearance.load();
    } catch (_) {
      value = ThemeMode.system;
    }
    AppLanguage loaded;
    try {
      loaded = await languageStore.load();
    } catch (_) {
      loaded = AppLanguage.zh;
    }
    if (mounted) {
      setState(() {
        language = params.lang ?? loaded;
        mode = params.theme ?? value;
        autoLoadDemo = params.autoDemo;
        ready = true;
      });
    }
  }

  Future<bool> changeAppearance(ThemeMode value) async {
    try {
      if (!await appearance.save(value)) return false;
      if (mounted) setState(() => mode = value);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> changeLanguage(AppLanguage value) async {
    try {
      if (!await languageStore.save(value)) return false;
      if (mounted) setState(() => language = value);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => tr(context, '轻衡 · 身体记录'),
    locale: language == AppLanguage.system ? null : Locale(language.name),
    supportedLocales: [Locale('zh'), Locale('en')],
    localeResolutionCallback:
        (locale, supported) =>
            locale?.languageCode == 'zh' ? Locale('zh') : Locale('en'),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: appleTheme(),
    darkTheme: appleTheme(brightness: Brightness.dark),
    themeMode: mode,
    themeAnimationDuration: Duration(milliseconds: 180),
    builder:
        (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: appOverlay(Theme.of(context).brightness),
          child: child!,
        ),
    home:
        ready
            ? Home(
              healthService: widget.healthService,
              aiService: widget.aiService,
              aiScheduler: widget.aiScheduler,
              bleScaleTransport: widget.bleScaleTransport,
              appearanceMode: mode,
              onAppearanceChanged: changeAppearance,
              language: language,
              onLanguageChanged: changeLanguage,
              autoLoadDemo: autoLoadDemo,
            )
            : Scaffold(body: Center(child: CircularProgressIndicator())),
  );
}

class Home extends StatefulWidget {
  final HealthService? healthService;
  final GeminiBodyService? aiService;
  final AiScheduler? aiScheduler;
  final BleScaleTransport? bleScaleTransport;
  final AppLanguage language;
  final Future<bool> Function(AppLanguage)? onLanguageChanged;
  final ThemeMode appearanceMode;
  final Future<bool> Function(ThemeMode)? onAppearanceChanged;
  final bool autoLoadDemo;
  const Home({
    super.key,
    this.healthService,
    this.aiService,
    this.aiScheduler,
    this.bleScaleTransport,
    this.language = AppLanguage.zh,
    this.onLanguageChanged,
    this.appearanceMode = ThemeMode.system,
    this.onAppearanceChanged,
    this.autoLoadDemo = false,
  });
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final healthService = widget.healthService ?? HealthService();
  late final GeminiBodyService aiService =
      widget.aiService ?? GeminiBodyService();
  late final bool _ownsAiService = widget.aiService == null;
  late final BleScaleAutoController _bleAuto;
  bool _bleSheetShowing = false;
  String _appVersion = kAppVersion;
  AiConfig _aiConfig = const AiConfig();
  bool _aiHasKey = false;
  bool _aiPinned = false;
  int _aiConfigVersion = 0;
  int _aiDockedRange = 30;
  int get _settingsPageIndex => _aiPinned ? 3 : 2;
  bool get _isAiTab => _aiPinned && page == 2;
  bool get _isSettingsTab => page == _settingsPageIndex;
  int get _stackIndex {
    if (!_aiPinned) return page;
    return switch (page) {
      0 => 0,
      1 => 1,
      2 => 3,
      _ => 2,
    };
  }
  bool healthSyncing = false;
  DateTime? lastHealthAttempt;
  int dataRevision = 0;
  final store = BodyStore();
  BodyData data = BodyData();
  BodyData get viewData => data.forLanguage(english: isEnglish(context));
  bool loading = true, saving = false;
  String? loadError;
  int page = 0, range = 30, metric = 0;
  String? extraMetric;
  DateTime selected = dayOf(DateTime.now());
  late DateTime month = DateTime(selected.year, selected.month);
  Period period = Period.all;
  double calendarDragDistance = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bleAuto = BleScaleAutoController(
      transport: widget.bleScaleTransport ?? const FlutterBluePlusScaleTransport(),
      getBodyData: () => data,
      onSaveBodyData: save,
      onOpenSheet: _showBleWeighingSheet,
    );
    load();
    _refreshAiStatus();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    final version = await loadRuntimeAppVersion();
    if (!mounted || version == _appVersion) return;
    setState(() => _appVersion = version);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bleAuto.dispose();
    if (_ownsAiService) aiService.dispose();
    super.dispose();
  }

  Future<void> _showBleWeighingSheet() async {
    if (!mounted || _bleSheetShowing || loadError != null) return;
    _bleSheetShowing = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder:
            (_) => BleWeighingSheet(
              controller: _bleAuto,
              getBodyData: () => data,
            ),
      );
    } finally {
      _bleSheetShowing = false;
      unawaited(_bleAuto.onSheetClosed());
    }
  }

  Future<void> _openBleScalePage() async {
    await _bleAuto.pause();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => BleScalePage(
              initial: data,
              onSave: save,
              transport: widget.bleScaleTransport,
            ),
      ),
    );
    if (mounted) _bleAuto.resume();
  }

  Future<void> _refreshAiStatus() async {
    var config = const AiConfig();
    var hasKey = false;
    var pinned = _aiPinned;
    try {
      config = await aiService.loadConfig();
      final key = await aiService.loadApiKey(provider: config.provider);
      hasKey = key != null && key.trim().isNotEmpty;
    } catch (_) {}
    try {
      pinned = await aiService.loadPinnedTab();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _aiConfig = config;
      _aiHasKey = hasKey;
      _aiConfigVersion++;
      if (pinned != _aiPinned) {
        if (pinned && page >= 2) {
          page = page + 1;
        } else if (!pinned) {
          if (page == 2) {
            page = 0;
          } else if (page > 2) {
            page = page - 1;
          }
        }
        _aiPinned = pinned;
      }
    });
  }

  Future<void> _setAiPinned(bool value) async {
    if (value == _aiPinned) return;
    setState(() {
      if (value && page >= 2) {
        page = page + 1;
      } else if (!value) {
        if (page == 2) {
          page = 0;
        } else if (page > 2) {
          page = page - 1;
        }
      }
      _aiPinned = value;
    });
    try {
      await aiService.savePinnedTab(value);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      autoSyncHealth();
      _bleAuto.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_bleAuto.pause());
    }
  }

  Future<void> autoSyncHealth() async {
    if (!mounted ||
        loading ||
        saving ||
        loadError != null ||
        healthSyncing ||
        !healthService.supported ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final now = DateTime.now();
    if (lastHealthAttempt != null &&
        now.difference(lastHealthAttempt!) < Duration(minutes: 1)) {
      return;
    }
    healthSyncing = true;
    final revision = dataRevision;
    try {
      final settings = await HealthSyncSettings.load();
      if (!mounted ||
          revision != dataRevision ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      // Existing imported records migrate without asking for new permissions.
      if (!settings.enabled ||
          (!settings.connected && data.healthSamples.isEmpty)) {
        return;
      }
      lastHealthAttempt = now;
      final result = await healthService.readAuthorized(
        start: now.subtract(
          Duration(
            days:
                healthService.android ? min(30, settings.days) : settings.days,
          ),
        ),
        end: now,
        includeHeight: settings.includeHeight,
      );
      final stillEnabled = (await HealthSyncSettings.load()).enabled;
      if (!mounted ||
          saving ||
          revision != dataRevision ||
          ModalRoute.of(context)?.isCurrent != true ||
          !stillEnabled ||
          result.samples.isEmpty) {
        return;
      }
      final heights =
          result.samples.where((s) => s.kind == SampleKind.height).toList()
            ..sort((a, b) => a.time.compareTo(b.time));
      final next = data.copyWith(
        healthSamples: mergeSamples(data.healthSamples, result.samples),
        height:
            settings.includeHeight && heights.isNotEmpty
                ? heights.last.value
                : null,
      );
      if (next.encode() != data.encode()) await save(next);
    } catch (_) {
      // Failed/unavailable/revoked reads preserve local data. Reauthorize manually.
    } finally {
      healthSyncing = false;
    }
  }

  Future<void> load() async {
    try {
      var d = await store.load();
      if (d.isMale == null || d.birthYear == null) {
        try {
          final ble = await BleScaleSettings.load();
          final migratedMale = d.isMale ?? ble.isMale;
          final migratedYear = d.birthYear ?? validBirthYear(ble.birthYear);
          if (migratedMale != d.isMale || migratedYear != d.birthYear) {
            d = d.copyWith(isMale: migratedMale, birthYear: migratedYear);
            unawaited(store.save(d).catchError((_) {}));
          }
        } catch (_) {}
      }
      if (widget.autoLoadDemo &&
          d.records.isEmpty &&
          d.healthSamples.isEmpty &&
          d.keepSamples.isEmpty) {
        d = buildDemoBodyData(d);
        unawaited(store.save(d).catchError((_) {}));
      }
      if (mounted) {
        setState(() {
          data = d;
          loading = false;
          loadError = null;
        });
        autoSyncHealth();
        _bleAuto.resume();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = '本地数据读取失败。为保护原始数据，已暂停写入，请重试。';
        });
      }
    }
  }

  void message(String s) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr(context, s))));
    }
  }

  Future<bool> save(BodyData next) async {
    if (saving || loadError != null) return false;
    final prev = data;
    dataRevision++;
    setState(() => saving = true);
    try {
      await store.save(next);
      if (prev.isMale != next.isMale || prev.birthYear != next.birthYear) {
        try {
          final ble = await BleScaleSettings.load();
          if (ble.isMale != next.isMale || ble.birthYear != next.birthYear) {
            await ble
                .copyWith(
                  isMale: next.isMale,
                  clearIsMale: next.isMale == null,
                  birthYear: next.birthYear,
                  clearBirthYear: next.birthYear == null,
                )
                .save();
          }
        } catch (_) {}
      }
      if (mounted) setState(() => data = next);
      return true;
    } catch (_) {
      message('保存失败，请检查设备存储后重试');
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (c) => AlertDialog(
              scrollable: true,
              title: Text(tr(context, title)),
              content: Text(tr(context, body)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: Text(tr(context, '取消')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(tr(context, '确认')),
                ),
              ],
            ),
      ) ??
      false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final content =
          loading
              ? Center(child: CircularProgressIndicator())
              : loadError != null
              ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(tr(context, loadError!)),
                    ),
                    FilledButton(
                      onPressed: load,
                      child: Text(tr(context, '重新读取')),
                    ),
                  ],
                ),
              )
              : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 780),
                  child: IndexedStack(
                    index: _stackIndex,
                    children: [
                      Stack(
                        children: [
                          calendarPage(),
                          if (!_aiPinned)
                            AiFloatingButton(
                              onTap: () => openAiChat(initialRange: 30),
                            ),
                        ],
                      ),
                      trendPage(),
                      settingsPage(),
                      if (_aiPinned)
                        AiChatPage(
                          key: const ValueKey('docked-ai-chat'),
                          data: data,
                          initialRange: _aiDockedRange,
                          service: aiService,
                          scheduler: widget.aiScheduler,
                          embedded: true,
                          configVersion: _aiConfigVersion,
                          onConfigUpdated: _refreshAiStatus,
                        ),
                    ],
                  ),
                ),
              );
      return Scaffold(
        appBar:
            wide
                ? null
                : AppBar(
                  centerTitle: false,
                  title: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrandMark(size: 30),
                        SizedBox(width: 9),
                        Text(
                          tr(context, '轻衡'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    if (saving)
                      Padding(
                        padding: EdgeInsets.all(20),
                        child: SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (!_isSettingsTab &&
                        !_isAiTab &&
                        !loading &&
                        loadError == null)
                      Padding(
                        padding: EdgeInsets.only(right: 12),
                        child: TextButton.icon(
                          onPressed: saving ? null : () => edit(),
                          icon: Icon(CupertinoIcons.add, size: 19),
                          label: Text(tr(context, '记一笔')),
                        ),
                      )
                    else
                      Padding(
                        padding: EdgeInsets.only(right: 22),
                        child: Center(
                          child: Text(
                            tr(context, 'BODY JOURNAL'),
                            style: TextStyle(
                              fontSize: 9,
                              letterSpacing: 1.7,
                              color: paletteOf(context).secondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        body: Row(
          children: [
            if (wide)
              Container(
                width: 216,
                decoration: BoxDecoration(
                  color: paletteOf(context).sidebar,
                  border: Border(
                    right: BorderSide(
                      color: paletteOf(context).line,
                      width: .7,
                    ),
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 26, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              BrandMark(size: 36),
                              SizedBox(width: 10),
                              Text(
                                tr(context, '轻衡'),
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(12, 9, 0, 32),
                          child: Text(
                            tr(context, '你的身体记录'),
                            style: TextStyle(
                              fontSize: 12,
                              color: paletteOf(context).secondary,
                            ),
                          ),
                        ),
                        ...() {
                          final tabLabels = FrostedTabs.labelsFor(
                            showAiTab: _aiPinned,
                          );
                          final tabIcons = FrostedTabs.iconsFor(
                            showAiTab: _aiPinned,
                          );
                          return List.generate(
                            tabLabels.length,
                            (i) => Padding(
                              padding: EdgeInsets.only(bottom: 6),
                              child: Material(
                                color:
                                    page == i
                                        ? paletteOf(
                                          context,
                                        ).surface.withValues(alpha: .85)
                                        : Colors.transparent,
                                borderRadius: BorderRadius.circular(11),
                                child: ListTile(
                                  key: ValueKey('sidebar-tab-${tabLabels[i]}'),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  dense: true,
                                  selected: page == i,
                                  leading: Icon(
                                    tabIcons[i],
                                    size: 19,
                                    color:
                                        page == i
                                            ? paletteOf(context).accentColor
                                            : paletteOf(context).secondary,
                                  ),
                                  title: Text(
                                    tr(context, tabLabels[i]),
                                    style: TextStyle(
                                      color:
                                          page == i
                                              ? paletteOf(context).text
                                              : paletteOf(context).secondary,
                                      fontSize: 14,
                                      fontWeight:
                                          page == i
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                    ),
                                  ),
                                  onTap: () => setState(() => page = i),
                                ),
                              ),
                            ),
                          );
                        }(),
                        Spacer(),
                        if (!_isSettingsTab &&
                            !_isAiTab &&
                            !loading &&
                            loadError == null)
                          Padding(
                            padding: EdgeInsets.only(bottom: 18),
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: saving ? null : () => edit(),
                                icon: Icon(CupertinoIcons.add, size: 18),
                                label: Text(tr(context, '记一笔')),
                              ),
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            tr(context, '记录变化，慢慢靠近目标。'),
                            style: TextStyle(
                              color: paletteOf(context).secondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(child: content),
          ],
        ),
        bottomNavigationBar:
            wide
                ? null
                : FrostedTabs(
                  selected: page,
                  showAiTab: _aiPinned,
                  onChanged: (i) => setState(() => page = i),
                ),
      );
    },
  );
  Widget panel(Widget child, {double padding = 16}) => Card(
    margin: EdgeInsets.only(bottom: 14),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: paletteOf(context).line, width: .6),
    ),
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
  Widget empty(String title, String subtitle) => Padding(
    padding: EdgeInsets.symmetric(vertical: 20, horizontal: 12),
    child: Column(
      children: [
        Icon(
          Icons.spa_outlined,
          size: 40,
          color: paletteOf(context).accentColor,
        ),
        SizedBox(height: 12),
        Text(
          tr(context, title),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        SizedBox(height: 6),
        Text(
          tr(context, subtitle),
          textAlign: TextAlign.center,
          style: TextStyle(color: paletteOf(context).secondary),
        ),
      ],
    ),
  );
  void openComparison() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComparisonPage(data: data, initialDay: selected),
      ),
    );
  }

  void openAiChat({int? initialRange}) {
    if (_aiPinned) {
      setState(() {
        _aiDockedRange = initialRange ?? range;
        page = 2;
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => AiChatPage(
              data: data,
              initialRange: initialRange ?? range,
              service: aiService,
              scheduler: widget.aiScheduler,
              onConfigUpdated: _refreshAiStatus,
            ),
      ),
    );
  }

  void openAiAnalysis() => openAiChat(initialRange: range);

  Future<void> openAiConfig() async {
    final result = await showAiConfigSheet(context, service: aiService);
    if (result != null && mounted) {
      setState(() {
        _aiConfig = result.config;
        _aiHasKey = result.hasKey;
        _aiConfigVersion++;
      });
    }
  }

  void changeCalendarMonth(int offset) {
    setState(() => month = DateTime(month.year, month.month + offset));
  }

  void openCalendarExport(DateTime targetMonth) {
    final scheduler = widget.aiScheduler ?? const PlatformAiScheduler();
    showCalendarExportMenu(
      context: context,
      data: data,
      month: targetMonth,
      period: period,
      onSavePng: (bytes, fileName) async {
        final res = await scheduler.saveChartImage(bytes, fileName);
        if (!mounted) return;
        await presentChartSaveResult(
          context: context,
          savedToGallery: res.outcome == AiScheduleOutcome.added,
          unsupportedPlatform:
              res.outcome == AiScheduleOutcome.unsupportedPlatform,
          pngBytes: bytes,
        );
      },
      onSharePng: (bytes, fileName) async {
        final res = await scheduler.shareChartImage(
          bytes,
          fileName,
          title: tr(context, '分享海报'),
        );
        if (!mounted) return;
        await presentChartShareResult(
          context: context,
          openedShareSheet: res.outcome == AiScheduleOutcome.openedSystemUi,
          unsupportedPlatform:
              res.outcome == AiScheduleOutcome.unsupportedPlatform,
          pngBytes: bytes,
        );
      },
      onExportCsv: (csvContent, fileName) async {
        final res = await scheduler.shareTextFile(
          csvContent,
          fileName,
          title: tr(context, '分享表格'),
        );
        if (!mounted) return;
        await presentCsvExportResult(
          context: context,
          openedShareSheet: res.outcome == AiScheduleOutcome.openedSystemUi,
          unsupportedPlatform:
              res.outcome == AiScheduleOutcome.unsupportedPlatform,
          csvContent: csvContent,
          fileName: fileName,
        );
      },
    );
  }

  Widget calendarPage() {
    final records = data.onDay(selected, period).reversed.toList();
    final calendarMonth = month;
    final first = DateTime(calendarMonth.year, calendarMonth.month, 1);
    final offset = first.weekday % 7;
    final length = DateTime(calendarMonth.year, calendarMonth.month + 1, 0).day;
    final cells = ((offset + length) / 7).ceil() * 7;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 650;
        return Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, upperBox) {
                  final rowHeight = ((upperBox.maxHeight -
                              (compact ? 240 : 262)) /
                          (cells / 7))
                      .clamp(34.0, 62.0);
                  return SingleChildScrollView(
                    key: ValueKey('calendar-scroll'),
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child:
                                  compact
                                      ? Padding(
                                        padding: EdgeInsets.only(bottom: 10),
                                        child: Text(
                                          tr(context, '身体日历'),
                                          style: TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -.7,
                                          ),
                                        ),
                                      )
                                      : sectionHeading(
                                        '身体日历',
                                        '每一次记录，都是对自己的关照。',
                                      ),
                            ),
                            IconButton(
                              key: const ValueKey('calendar-export-btn'),
                              tooltip: tr(context, '导出日历'),
                              onPressed: () => openCalendarExport(calendarMonth),
                              icon: Icon(
                                CupertinoIcons.share,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: tr(context, '数据对比'),
                              onPressed: openComparison,
                              icon: Icon(
                                CupertinoIcons.arrow_right_arrow_left,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                        GestureDetector(
                          key: ValueKey('calendar-month-swipe'),
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragStart:
                              (_) => calendarDragDistance = 0,
                          onHorizontalDragUpdate:
                              (details) =>
                                  calendarDragDistance += details.delta.dx,
                          onHorizontalDragCancel:
                              () => calendarDragDistance = 0,
                          onHorizontalDragEnd: (details) {
                            final distance = calendarDragDistance;
                            calendarDragDistance = 0;
                            final velocity = details.primaryVelocity ?? 0;
                            final threshold = (upperBox.maxWidth * .18).clamp(
                              48.0,
                              90.0,
                            );
                            if (distance.abs() >= threshold ||
                                (distance.abs() >= 20 &&
                                    velocity.abs() >= 450 &&
                                    velocity.sign == distance.sign)) {
                              changeCalendarMonth(distance < 0 ? 1 : -1);
                            }
                          },
                          child: panel(
                            Column(
                              children: [
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: tr(context, '上个月'),
                                      onPressed: () => changeCalendarMonth(-1),
                                      icon: Icon(
                                        CupertinoIcons.chevron_left,
                                        size: 20,
                                      ),
                                    ),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          tr(
                                            context,
                                            MaterialLocalizations.of(
                                              context,
                                            ).formatMonthYear(month),
                                          ),
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: tr(context, '下个月'),
                                      onPressed: () => changeCalendarMonth(1),
                                      icon: Icon(
                                        CupertinoIcons.chevron_right,
                                        size: 20,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed:
                                          () => setState(() {
                                            selected = dayOf(DateTime.now());
                                            month = DateTime(
                                              selected.year,
                                              selected.month,
                                            );
                                          }),
                                      child: Text(tr(context, '今天')),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 10),
                                AppleSegments<Period>(
                                  value: period,
                                  items: {
                                    for (final p in Period.values) p: p.label,
                                  },
                                  onChanged: (p) => setState(() => period = p),
                                ),
                                SizedBox(height: 10),
                                Row(
                                  children:
                                      ['日', '一', '二', '三', '四', '五', '六']
                                          .map(
                                            (s) => Expanded(
                                              child: Center(
                                                child: Text(
                                                  tr(context, s),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color:
                                                        paletteOf(
                                                          context,
                                                        ).secondary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                ),
                                SizedBox(height: 6),
                                CalendarMonthTransition(
                                  month: calendarMonth,
                                  child: GridView.builder(
                                    shrinkWrap: true,
                                    physics: NeverScrollableScrollPhysics(),
                                    itemCount: cells,
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 7,
                                          mainAxisExtent: rowHeight,
                                        ),
                                    itemBuilder: (c, i) {
                                      final day = first.add(
                                        Duration(days: i - offset),
                                      );
                                      final inMonth =
                                          day.month == calendarMonth.month;
                                      final list = data.onDay(day, period);
                                      final active = day == selected;
                                      return Padding(
                                        padding: EdgeInsets.all(2),
                                        child: Material(
                                          color:
                                              active
                                                  ? paletteOf(
                                                    context,
                                                  ).accentColor
                                                  : day == dayOf(DateTime.now())
                                                  ? paletteOf(context)
                                                      .accentColor
                                                      .withValues(alpha: .07)
                                                  : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            onTap:
                                                () => setState(() {
                                                  selected = day;
                                                  if (!inMonth) {
                                                    month = DateTime(
                                                      day.year,
                                                      day.month,
                                                    );
                                                  }
                                                }),
                                            child: Center(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      tr(context, '${day.day}'),
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color:
                                                            active
                                                                ? paletteOf(
                                                                  context,
                                                                ).onAccent
                                                                : inMonth
                                                                ? paletteOf(
                                                                  context,
                                                                ).text
                                                                : Colors
                                                                    .grey
                                                                    .shade400,
                                                      ),
                                                    ),
                                                    SizedBox(height: 2),
                                                    Text(
                                                      tr(
                                                        context,
                                                        list.isEmpty
                                                            ? ''
                                                            : viewData
                                                                .displayWeight(
                                                                  list.last.kg,
                                                                )
                                                                .toStringAsFixed(
                                                                  1,
                                                                ),
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color:
                                                            active
                                                                ? paletteOf(
                                                                  context,
                                                                ).onAccent
                                                                : inMonth
                                                                ? paletteOf(
                                                                  context,
                                                                ).accentColor
                                                                : Colors
                                                                    .grey
                                                                    .shade400,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            DailyRecordsPane(
              key: ValueKey('daily-$selected-$period-${records.length}'),
              day: selected,
              period: period,
              records: records,
              unit: viewData.unit,
              maxHeight: box.maxHeight * .65,
              recordBuilder: (r) => recordCard(r, compact: true),
              measureRecord: (width) => compactRecordHeight(context, width),
            ),
          ],
        );
      },
    );
  }

  double compactRecordHeight(BuildContext context, double cardWidth) {
    final base = Theme.of(context).textTheme.bodyMedium!;
    Size measure(
      String text,
      double size, {
      double maxWidth = double.infinity,
      FontWeight? weight,
      double? spacing,
      int? maxLines,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: base.copyWith(
            fontSize: size,
            fontWeight: weight,
            letterSpacing: spacing,
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: maxLines,
      )..layout(maxWidth: maxWidth);
      return painter.size;
    }

    final clock = measure('23:59', 12);
    final unknown = measure(tr(context, '仅日期'), 12);
    final time = Size(
      max(clock.width, unknown.width),
      max(clock.height, unknown.height),
    );
    final cellWidth = max(
      1.0,
      (cardWidth - 24 - max(24.0, time.width) - 20 - 24) / 3,
    );
    final values = ['88.88', '88.8', '88.8'];
    final labels = ['体重 ${viewData.unit}', 'BMI', '体脂率 %'];
    var rowHeight = 24 + time.height;
    for (var i = 0; i < values.length; i++) {
      final number = measure(
        values[i],
        22,
        weight: FontWeight.w600,
        spacing: -.6,
        maxLines: 1,
      );
      final numberHeight = number.height;
      rowHeight = max(
        rowHeight,
        numberHeight +
            4 +
            measure(tr(context, labels[i]), 12, maxWidth: cellWidth).height,
      );
    }
    // Always reserve one note line, independent of the selected date or record.
    final noteHeight = 6 + measure('测量备注', 12, maxLines: 1).height;
    // Actual row + card padding + its 14px bottom margin. Two pixels cover rounding.
    return (rowHeight + 24 + noteHeight + 14).ceilToDouble() + 2;
  }

  Widget recordCard(Measurement r, {bool compact = false}) => panel(
    InkWell(
      onTap: saving ? null : () => openRecordDetail(r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Column(
                children: [
                  Icon(
                    r.dateOnly
                        ? CupertinoIcons.calendar
                        : r.time.hour < 12
                        ? CupertinoIcons.sunrise
                        : r.time.hour < 18
                        ? CupertinoIcons.sun_max
                        : CupertinoIcons.moon,
                    color: paletteOf(context).accentColor,
                  ),
                  Text(
                    tr(
                      context,
                      r.dateOnly
                          ? '仅日期'
                          : '${r.time.hour.toString().padLeft(2, '0')}:${r.time.minute.toString().padLeft(2, '0')}',
                    ),
                    style: TextStyle(
                      color: paletteOf(context).secondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              SizedBox(width: 20),
              Expanded(
                child: valueCell(
                  viewData.displayWeight(r.kg).toStringAsFixed(2),
                  '体重 ${viewData.unit}',
                ),
              ),
              Expanded(
                child: valueCell(r.bmi(data.height).toStringAsFixed(1), 'BMI'),
              ),
              Expanded(
                child: valueCell(r.fat?.toStringAsFixed(1) ?? '—', '体脂率 %'),
              ),
              Icon(
                (r.healthKey != null || r.keepKey != null)
                    ? Icons.lock_outline
                    : Icons.chevron_right,
                color: paletteOf(context).secondary,
              ),
            ],
          ),
          if (r.note.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: compact ? 6 : 12),
              child: Text(
                (r.note == 'Fitdays 文件导入' ||
                        r.note.startsWith('演示数据 ·') ||
                        r.keepKey != null ||
                        r.healthKey != null)
                    ? tr(context, r.note)
                    : r.note,
                maxLines: compact ? 1 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: TextStyle(
                  color: paletteOf(context).secondary,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    ),
    padding: compact ? 12 : 18,
  );
  Widget valueCell(String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          tr(context, value),
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: -.6,
          ),
        ),
      ),
      SizedBox(height: 4),
      Text(
        tr(context, label),
        style: TextStyle(color: paletteOf(context).secondary, fontSize: 12),
      ),
    ],
  );
  Widget _trendQuickAction({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required bool isDark,
    bool accent = false,
  }) {
    final p = paletteOf(context);
    return Material(
      color:
          accent
              ? p.accentColor.withValues(alpha: isDark ? .14 : .10)
              : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: accent ? p.accentColor.withValues(alpha: .32) : p.line,
          width: .7,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 15, color: p.accentColor),
                  const SizedBox(width: 6),
                  Text(
                    tr(context, label),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accent ? p.accentColor : p.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget trendPage() {
    final now = dayOf(DateTime.now());
    final start = DateTime(now.year, now.month, now.day - range + 1);
    final d = viewData;
    final english = isEnglish(context);
    final extras = d.extraMetricKeys;
    final chosen =
        extraMetric != null && extras.contains(extraMetric)
            ? extraMetric
            : null;
    final activeMetric = metric == 3 && chosen == null ? 0 : metric;
    final daily =
        activeMetric == 3 && chosen != null
            ? d.extraTrend(chosen, start, now)
            : d.trend(activeMetric, start, now);
    final unit =
        activeMetric == 3 && chosen != null
            ? localizedUnit(d.extraUnit(chosen), english: english)
            : activeMetric == 0
            ? d.unit
            : activeMetric == 1
            ? '%'
            : '';
    final values = daily.map((r) => r.value).toList();
    final delta = values.length > 1 ? values.last - values.first : null;
    final goal = d.displayWeight(d.goal);
    final metricKey =
        activeMetric == 3 && chosen != null
            ? chosen
            : activeMetric == 1
            ? 'fat'
            : activeMetric == 2
            ? 'bmi'
            : 'weight';
    final trendChartTitle =
        activeMetric == 3 && chosen != null
            ? tr(context, chosen == 'BMI' ? 'BMI（文件原值）' : chosen)
            : activeMetric == 1
            ? tr(context, '体脂率')
            : activeMetric == 2
            ? 'BMI'
            : tr(context, '体重');
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cp = PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        sectionHeading(
          '变化趋势',
          '关注长期变化，也接纳日常波动。',
          trailing:
              daily.isNotEmpty
                  ? Material(
                    color: p.surface,
                    shape: StadiumBorder(
                      side: BorderSide(color: p.line, width: .8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey('trends-export-poster'),
                      onTap: () {
                        final scheduler =
                            widget.aiScheduler ?? const PlatformAiScheduler();
                        showPoisePosterSheet(
                          context: context,
                          spec: AiChartSpec(
                            id: 'trends-poster',
                            type: AiChartType.line,
                            title: trendChartTitle,
                            metric: metricKey,
                            rangeDays: range,
                            showGoal: activeMetric == 0,
                          ),
                          data: data,
                          fallbackRangeDays: range,
                          onSavePng: (bytes, fileName) async {
                            final res = await scheduler.saveChartImage(
                              bytes,
                              fileName,
                            );
                            if (!mounted) return;
                            await presentChartSaveResult(
                              context: context,
                              savedToGallery:
                                  res.outcome == AiScheduleOutcome.added,
                              unsupportedPlatform:
                                  res.outcome ==
                                  AiScheduleOutcome.unsupportedPlatform,
                              pngBytes: bytes,
                            );
                          },
                          onSharePng: (bytes, fileName) async {
                            final res = await scheduler.shareChartImage(
                              bytes,
                              fileName,
                              title: tr(context, '分享海报'),
                            );
                            if (!mounted) return;
                            await presentChartShareResult(
                              context: context,
                              openedShareSheet:
                                  res.outcome ==
                                  AiScheduleOutcome.openedSystemUi,
                              unsupportedPlatform:
                                  res.outcome ==
                                  AiScheduleOutcome.unsupportedPlatform,
                              pngBytes: bytes,
                            );
                          },
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.photo,
                              size: 14,
                              color: p.accentColor,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              tr(context, '导出海报'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  : null,
        ),
        Row(
          children: [
            Expanded(
              child: _trendQuickAction(
                icon: CupertinoIcons.sparkles,
                label: '轻衡 AI',
                accent: true,
                isDark: isDark,
                onTap: openAiAnalysis,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _trendQuickAction(
                icon: CupertinoIcons.arrow_right_arrow_left,
                label: '数据对比',
                isDark: isDark,
                onTap: openComparison,
              ),
            ),
            if (data.allRecords.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: _trendQuickAction(
                  key: const ValueKey('trends-annual-report'),
                  icon: CupertinoIcons.rosette,
                  label: '年度总结',
                  isDark: isDark,
                  onTap: () {
                    final scheduler =
                        widget.aiScheduler ?? const PlatformAiScheduler();
                    showAnnualReportSheet(
                      context: context,
                      data: data,
                      aiService: aiService,
                      onSavePng: (bytes, fileName) async {
                        final res = await scheduler.saveChartImage(
                          bytes,
                          fileName,
                        );
                        if (!mounted) return;
                        await presentChartSaveResult(
                          context: context,
                          savedToGallery: res.outcome == AiScheduleOutcome.added,
                          unsupportedPlatform:
                              res.outcome ==
                              AiScheduleOutcome.unsupportedPlatform,
                          pngBytes: bytes,
                        );
                      },
                      onSharePng: (bytes, fileName) async {
                        final res = await scheduler.shareChartImage(
                          bytes,
                          fileName,
                          title: tr(context, '分享海报'),
                        );
                        if (!mounted) return;
                        await presentChartShareResult(
                          context: context,
                          openedShareSheet:
                              res.outcome == AiScheduleOutcome.openedSystemUi,
                          unsupportedPlatform:
                              res.outcome ==
                              AiScheduleOutcome.unsupportedPlatform,
                          pngBytes: bytes,
                        );
                      },
                      onSavePngBatch: (images) async {
                        var savedCount = 0;
                        var unsupported = false;
                        for (final item in images) {
                          final res = await scheduler.saveChartImage(
                            item.bytes,
                            item.fileName,
                          );
                          if (res.outcome == AiScheduleOutcome.added) {
                            savedCount++;
                          } else if (res.outcome ==
                              AiScheduleOutcome.unsupportedPlatform) {
                            unsupported = true;
                            break;
                          }
                        }
                        if (!mounted) return;
                        await presentChartBatchSaveResult(
                          context: context,
                          savedCount: savedCount,
                          unsupportedPlatform: unsupported,
                          images: images,
                        );
                      },
                      onSharePngBatch: (images) async {
                        final res = await scheduler.shareChartImages(
                          images,
                          title: tr(context, '分享整套'),
                        );
                        if (!mounted) return;
                        await presentChartBatchShareResult(
                          context: context,
                          openedShareSheet:
                              res.outcome == AiScheduleOutcome.openedSystemUi,
                          unsupportedPlatform:
                              res.outcome ==
                              AiScheduleOutcome.unsupportedPlatform,
                          images: images,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        AppleSegments<int>(
          value: activeMetric < 3 ? activeMetric : null,
          items: {0: '体重', 1: '体脂率', 2: 'BMI'},
          onChanged: (i) => setState(() => metric = i),
        ),
        if (extras.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 12),
            child: DropdownButtonFormField<String>(
              value: activeMetric == 3 ? chosen : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr(context, '更多身体指标')),
              hint: Text(tr(context, '选择表格中的其他指标')),
              items:
                  extras
                      .map(
                        (key) => DropdownMenuItem(
                          value: key,
                          child: Text(
                            tr(context, key == 'BMI' ? 'BMI（文件原值）' : key),
                          ),
                        ),
                      )
                      .toList(),
              onChanged:
                  (key) => setState(() {
                    extraMetric = key;
                    metric = 3;
                  }),
            ),
          ),
        SizedBox(height: 10),
        AppleSegments<int>(
          value: range,
          items: {
            for (final r in [7, 30, 90, 365]) r: r == 365 ? '近一年' : '近 $r 天',
          },
          onChanged: (r) => setState(() => range = r),
        ),
        SizedBox(height: 12),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: valueCell(
                      values.isEmpty
                          ? '—'
                          : '${values.last.toStringAsFixed(1)} $unit',
                      '最近记录',
                    ),
                  ),
                  Expanded(
                    child: valueCell(
                      delta == null
                          ? '—'
                          : '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)} $unit',
                      '较区间首次',
                    ),
                  ),
                  Expanded(child: valueCell('${daily.length}', '记录天数')),
                ],
              ),
              SizedBox(height: 18),
              if (daily.isEmpty)
                empty(
                  '这个区间还没有数据',
                  activeMetric == 1 ? '填写体脂率后，就能在这里看见趋势。' : '添加记录后，变化会在这里呈现。',
                )
              else
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [cp.bgTop, cp.bgBottom],
                    ),
                    border: Border.all(color: cp.border, width: .8),
                  ),
                  child: SizedBox(
                    height: 230,
                    child: PoiseTrendCanvas(
                      points: daily,
                      unit: unit,
                      goalValue: activeMetric == 0 ? goal : null,
                      english: isEnglish(context),
                      palette: cp,
                    ),
                  ),
                ),
              SizedBox(height: 10),
              Text(
                tr(
                  context,
                  activeMetric == 3
                      ? '按所选指标每天最后一次有效记录显示，缺测不补零。'
                      : activeMetric == 0
                      ? '橙色虚线：目标 ${goal.toStringAsFixed(1)} ${d.unit}'
                      : activeMetric == 2
                      ? 'BMI 按当前身高 ${data.height.toStringAsFixed(0)} cm 计算'
                      : '体脂率仅使用已填写的数据',
                ),
                style: TextStyle(
                  fontSize: 12,
                  color: paletteOf(context).secondary,
                ),
              ),
            ],
          ),
        ),
        Text(
          tr(context, '测量记录'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 6),
        Text(
          tr(
            context,
            data.keepSamples.isNotEmpty
                ? 'Keep 日期记录不含测量时间；同日有精确时间的记录优先，缺测不补零。'
                : '趋势取每天最后一次测量，缺测不补零。',
          ),
          style: TextStyle(fontSize: 12, color: paletteOf(context).secondary),
        ),
        SizedBox(height: 12),
        ...daily.reversed
            .take(15)
            .map(
              (r) => panel(
                InkWell(
                  onTap:
                      saving || r.record == null
                          ? null
                          : () => openRecordDetail(r.record!),
                  child: Row(
                    children: [
                      Expanded(child: Text(tr(context, dateLabel(r.time)))),
                      Text(
                        tr(context, '${r.value.toStringAsFixed(1)} $unit'),
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      IconButton(
                        tooltip: tr(
                          context,
                          r.record?.keepKey != null
                              ? 'Keep 记录'
                              : r.record?.healthKey != null
                              ? '系统记录'
                              : '查看详情',
                        ),
                        onPressed:
                            saving || r.record == null
                                ? null
                                : () => openRecordDetail(r.record!),
                        icon: Icon(
                          r.record?.keepKey != null
                              ? Icons.link
                              : r.record?.healthKey != null
                              ? Icons.cloud_done_outlined
                              : CupertinoIcons.chevron_forward,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget settingGroup(String caption, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 0, 6),
        child: Text(
          tr(context, caption),
          style: TextStyle(fontSize: 12, color: paletteOf(context).secondary),
        ),
      ),
      Card(
        margin: EdgeInsets.only(bottom: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: paletteOf(context).line, width: .6),
        ),
        child: ListTileTheme(
          data: ListTileThemeData(
            dense: true,
            minTileHeight: 52,
            minVerticalPadding: 8,
            horizontalTitleGap: 12,
          ),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  child: rows[i],
                ),
                if (i < rows.length - 1)
                  Padding(
                    padding: EdgeInsets.only(left: 62),
                    child: Divider(height: 1, thickness: .6),
                  ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
  Widget settingsPage() => ListView(
    padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
    children: [
      sectionHeading('个人设置', '让记录更适合你的日常。', compact: true),
      settingGroup('偏好设置', [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Text(tr(context, '语言'), style: TextStyle(fontSize: 13)),
              ),
              Expanded(
                child: AppleSegments<AppLanguage>(
                  value: widget.language,
                  items: {
                    AppLanguage.zh: '中文',
                    AppLanguage.en: 'English',
                    AppLanguage.system: tr(context, '跟随系统'),
                  },
                  onChanged: (value) async {
                    final ok =
                        await widget.onLanguageChanged?.call(value) ?? false;
                    if (!ok && mounted) message(tr(context, '语言设置保存失败，请重试'));
                  },
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Text(tr(context, '外观'), style: TextStyle(fontSize: 13)),
              ),
              Expanded(
                child: AppleSegments<ThemeMode>(
                  value: widget.appearanceMode,
                  items: {
                    ThemeMode.light: '浅色',
                    ThemeMode.dark: '深色',
                    ThemeMode.system: '跟随系统',
                  },
                  onChanged: (value) async {
                    final ok =
                        await widget.onAppearanceChanged?.call(value) ?? false;
                    if (!ok) message('外观设置保存失败，请重试');
                  },
                ),
              ),
            ],
          ),
        ),
      ]),
      settingGroup('数据来源', [
        ListTile(
          key: const ValueKey('settings-ble-scale'),
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(
            CupertinoIcons.radiowaves_right,
            const Color(0xFF1F9D8B),
          ),
          title: Text(tr(context, '蓝牙体脂秤')),
          subtitle: Text(tr(context, '直连 Fitdays · 小米 · 轻牛 · 云麦 · 华为/荣耀')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: saving ? null : _openBleScalePage,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(CupertinoIcons.doc_text, Color(0xFF4D7DD9)),
          title: Text(tr(context, '导入 Fitdays 文件')),
          subtitle: Text(tr(context, 'Excel 历史记录与全部指标')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap:
              saving
                  ? null
                  : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => FileImportPage(initial: data, onSave: save),
                    ),
                  ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(CupertinoIcons.heart_fill, Color(0xFFDE6D85)),
          title: Text(tr(context, '健康数据')),
          subtitle: Text(tr(context, 'Health Connect · HealthKit')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap:
              saving
                  ? null
                  : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => HealthPage(
                            initial: data,
                            onSave: save,
                            service: healthService,
                          ),
                    ),
                  ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const KeepIcon(),
          title: Text(tr(context, 'Keep 身体记录')),
          subtitle: Text(tr(context, '授权读取体重、体脂与身体档案')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap:
              saving
                  ? null
                  : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => KeepPage(initial: data, onSave: save),
                    ),
                  ),
        ),
      ]),
      settingGroup('身体档案', [
        Builder(
          builder: (context) {
            final age = viewData.ageAt(DateTime.now());
            final profileParts = [
              '${viewData.height.toStringAsFixed(0)} cm',
              '${viewData.displayWeight(viewData.goal).toStringAsFixed(1)} ${viewData.unit}',
              if (viewData.isMale != null)
                tr(context, viewData.isMale! ? '男' : '女'),
              if (age != null) tr(context, '$age 岁'),
            ];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: settingIcon(CupertinoIcons.person, Color(0xFF8B78BA)),
              title: Text(tr(context, '身高与目标体重')),
              subtitle: Text(profileParts.join(' · ')),
              trailing: Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: paletteOf(context).secondary,
              ),
              onTap: saving ? null : settings,
            );
          },
        ),
        if (!isEnglish(context))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, '使用斤显示')),
            value: data.jin,
            onChanged: saving ? null : (v) => save(data.copyWith(jin: v)),
          ),
      ]),
      settingGroup('轻衡 AI', [
        ListTile(
          key: const ValueKey('settings-ai-config'),
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(
            CupertinoIcons.sparkles,
            paletteOf(context).accentColor,
          ),
          title: Text(tr(context, 'AI 模型与 API Key')),
          subtitle: Text(
            _aiHasKey
                ? '${tr(context, '已配置')} · ${tr(context, _aiConfig.meta.label)} · ${_aiConfig.model}'
                : tr(context, '支持 Gemini / GPT / DeepSeek 等常见模型'),
          ),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: openAiConfig,
        ),
        SwitchListTile(
          key: const ValueKey('settings-ai-pin-switch'),
          contentPadding: EdgeInsets.zero,
          secondary: settingIcon(
            CupertinoIcons.chat_bubble_2,
            paletteOf(context).accentColor,
          ),
          title: Text(tr(context, '常驻 AI 聊天窗口')),
          subtitle: Text(tr(context, '在底部导航「趋势」右侧显示 AI 图标，隐藏悬浮球')),
          value: _aiPinned,
          onChanged: _setAiPinned,
        ),
      ]),
      settingGroup('数据备份', [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(
            CupertinoIcons.arrow_up_doc,
            paletteOf(context).accentColor,
          ),
          title: Text(tr(context, '导出 JSON 备份')),
          subtitle: Text(
            tr(
              context,
              '本地 ${data.records.length} 条 · 健康 ${data.healthSamples.length} 条 · Keep ${data.keepSamples.length} 天',
            ),
          ),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: backup,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(
            CupertinoIcons.arrow_down_doc,
            Color(0xFF4D7DD9),
          ),
          title: Text(tr(context, '导入 JSON 备份')),
          subtitle: Text(tr(context, '校验后替换当前数据')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: saving ? null : restore,
        ),
      ]),
      panel(
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.only(bottom: 10),
          shape: Border(),
          collapsedShape: Border(),
          leading: Icon(
            CupertinoIcons.lock,
            size: 20,
            color: paletteOf(context).secondary,
          ),
          title: Text(
            tr(context, '数据与隐私'),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          children: [
            Text(
              tr(
                context,
                '导入记录保存在当前设备。连接 Keep 时会向 Keep 发送授权和查询请求，不上传你的其他健康记录；登录凭据不进入 JSON 备份。卸载或清理数据可能丢失记录，请定期备份。智能秤直连尚未接入。',
              ),
            ),
            SizedBox(height: 10),
            Text(
              tr(context, '体脂率需来自测量或手动填写；BMI 和趋势用于个人记录，不作诊断依据。'),
              style: TextStyle(
                fontSize: 12,
                color: paletteOf(context).secondary,
              ),
            ),
            SizedBox(height: 10),
            Text(
              tr(
                context,
                '轻衡 AI 为可选功能，仅在你发送提问时向你配置的 AI 接口发送汇总后的身体数据；API Key 按服务商加密保存在本机，对话记录与 Key 均不进入 JSON 备份。',
              ),
              style: TextStyle(
                fontSize: 12,
                color: paletteOf(context).secondary,
              ),
            ),
          ],
        ),
      ),
      if (data.records.isEmpty &&
          data.healthSamples.isEmpty &&
          data.keepSamples.isEmpty)
        OutlinedButton.icon(
          onPressed: saving ? null : demo,
          icon: Icon(CupertinoIcons.chart_bar, size: 18),
          label: Text(tr(context, '载入演示数据（非真实测量）')),
        ),
      TextButton(
        onPressed:
            saving ||
                    (data.records.isEmpty &&
                        data.healthSamples.isEmpty &&
                        data.keepSamples.isEmpty)
                ? null
                : () async {
                  if (await confirm(
                    '清空所有记录？',
                    '此操作无法撤销，并会关闭自动同步。建议先导出备份；身高和目标设置会保留，系统健康原始记录不会删除。',
                  )) {
                    try {
                      await HealthSyncSettings.setEnabled(false);
                      if (!mounted) return;
                      await save(
                        data.copyWith(
                          records: [],
                          healthSamples: [],
                          keepSamples: [],
                        ),
                      );
                    } catch (_) {
                      message('自动同步设置保存失败，请重试。');
                    }
                  }
                },
        child: Text(
          tr(context, '清空所有记录'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
      settingGroup('支持 Poise', [
        ListTile(
          leading: settingIcon(CupertinoIcons.gift, Color(0xFFC99532)),
          title: Text(tr(context, '赞赏作者')),
          subtitle: Text(tr(context, '感谢你的支持')),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: () => showAuthorSupport(context),
        ),
      ]),
      Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          tr(context, '轻衡 $_appVersion · 身体记录'),
          textAlign: TextAlign.center,
          style: TextStyle(color: paletteOf(context).secondary, fontSize: 11),
        ),
      ),
    ],
  );
  Future<void> openRecordDetail(Measurement record) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => RecordDetailPage(
              record: record,
              data: data,
              onEdit: (current) async => edit(current),
              onDelete: (current) async {
                if (!await confirm('删除这条记录？', '删除后无法撤销。')) return false;
                return save(
                  data.copyWith(
                    records:
                        data.records.where((r) => r.id != current.id).toList(),
                  ),
                );
              },
              onCompare:
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => ComparisonPage(
                            data: data,
                            initialDay: dayOf(record.time),
                          ),
                    ),
                  ),
            ),
      ),
    );
  }

  Future<Measurement?> edit([Measurement? existing]) async {
    if (existing?.keepKey != null) {
      await openRecordDetail(existing!);
      return null;
    }
    if (existing?.healthKey != null) {
      await openRecordDetail(existing!);
      return null;
    }
    final view = viewData;
    final form = GlobalKey<FormState>();
    final weight = TextEditingController(
      text:
          existing == null
              ? ''
              : view.displayWeight(existing.kg).toStringAsFixed(2),
    );
    final fat = TextEditingController(text: existing?.fat?.toString() ?? '');
    final note = TextEditingController(text: existing?.note ?? '');
    var time =
        existing?.time ??
        DateTime(
          selected.year,
          selected.month,
          selected.day,
          DateTime.now().hour,
          DateTime.now().minute,
        );
    String? timeError;
    final result = await showModalBottomSheet<Object>(
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      context: context,
      builder:
          (c) => StatefulBuilder(
            builder:
                (c, refresh) => FormSheet(
                  title: Text(
                    tr(context, existing == null ? '记录身体变化' : '编辑记录'),
                  ),
                  actions: [
                    if (existing == null)
                      IconButton(
                        key: const ValueKey('editor-ble-scale-btn'),
                        tooltip: tr(context, '蓝牙秤读取'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Navigator.pop(c);
                          unawaited(_openBleScalePage());
                        },
                        icon: const Icon(
                          CupertinoIcons.radiowaves_right,
                          size: 18,
                        ),
                      ),
                    if (existing != null)
                      TextButton(
                        onPressed: () => Navigator.pop(c, 'delete'),
                        child: Text(
                          tr(context, '删除'),
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(tr(context, '取消')),
                    ),
                    TextButton(
                      key: const ValueKey('form-submit'),
                      style: TextButton.styleFrom(
                        textStyle: const TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          final error = manualTimeError(time, DateTime.now());
                          if (error != null) {
                            refresh(() => timeError = error);
                            return;
                          }
                          Navigator.pop(
                            c,
                            Measurement(
                              id:
                                  existing?.id ??
                                  '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
                              time: time,
                              kg:
                                  double.parse(weight.text) /
                                  (view.jin ? 2 : 1),
                              fat: double.tryParse(fat.text),
                              note: note.text.trim(),
                              extras: existing?.extras ?? {},
                            ),
                          );
                        }
                      },
                      child: Text(tr(context, '保存')),
                    ),
                  ],
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(
                      child: Form(
                        key: form,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (existing != null && existing.extras.isNotEmpty)
                              ExpansionTile(
                                title: Text(tr(context, '查看表格全部数据')),
                                subtitle: Text(
                                  tr(context, '以下为文件原始值，修改体重不会改写原始字段'),
                                ),
                                children:
                                    existing.extras.entries
                                        .map(
                                          (e) => Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 9,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    tr(context, e.key),
                                                  ),
                                                ),
                                                SizedBox(width: 12),
                                                Flexible(
                                                  child: SelectableText(
                                                    localizedExtraValue(
                                                      e.value,
                                                      english: isEnglish(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                        .toList(),
                              ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tr(context, '体重'),
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  view.unit,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: paletteOf(c).secondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              key: const ValueKey('manual-weight'),
                              controller: weight,
                              textInputAction: TextInputAction.next,
                              style: const TextStyle(
                                fontSize: 22,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                              ),
                              autofocus: existing == null,
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                hintText: '0.00',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.never,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                              ),
                              validator: (v) {
                                final n = double.tryParse(v ?? '');
                                final kg =
                                    n == null ? null : n / (view.jin ? 2 : 1);
                                return kg == null ||
                                        !kg.isFinite ||
                                        kg < 10 ||
                                        kg > 500
                                    ? tr(
                                      context,
                                      '请输入 ${view.jin ? '20–1000 斤' : '10–500 kg'}',
                                    )
                                    : null;
                              },
                            ),
                            SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                tr(context, '体脂率 %（选填）'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: fat,
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                hintText: '—',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.never,
                                suffixText: '%',
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return null;
                                final n = double.tryParse(v);
                                return n == null ||
                                        !n.isFinite ||
                                        n <= 0 ||
                                        n >= 100
                                    ? tr(context, '请输入大于 0、小于 100 的体脂率')
                                    : null;
                              },
                            ),
                            SizedBox(height: 8),
                            ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              title: Text(tr(context, dateLabel(time))),
                              trailing: Icon(Icons.calendar_today_outlined),
                              onTap: () async {
                                final d = await showDatePicker(
                                  context: c,
                                  initialDate:
                                      time.isAfter(DateTime.now())
                                          ? DateTime.now()
                                          : time,
                                  firstDate: DateTime(1900),
                                  lastDate: DateTime.now(),
                                );
                                if (d != null) {
                                  refresh(() {
                                    time = DateTime(
                                      d.year,
                                      d.month,
                                      d.day,
                                      time.hour,
                                      time.minute,
                                    );
                                    timeError = manualTimeError(
                                      time,
                                      DateTime.now(),
                                    );
                                  });
                                }
                              },
                            ),
                            ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                tr(
                                  context,
                                  '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                                ),
                              ),
                              trailing: Icon(Icons.schedule),
                              onTap: () async {
                                final t = await showTimePicker(
                                  context: c,
                                  initialTime: TimeOfDay.fromDateTime(time),
                                );
                                if (t != null) {
                                  refresh(() {
                                    time = DateTime(
                                      time.year,
                                      time.month,
                                      time.day,
                                      t.hour,
                                      t.minute,
                                    );
                                    timeError = manualTimeError(
                                      time,
                                      DateTime.now(),
                                    );
                                  });
                                }
                              },
                            ),
                            if (timeError != null)
                              Padding(
                                padding: EdgeInsets.only(bottom: 12),
                                child: Text(
                                  tr(context, timeError!),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(c).colorScheme.error,
                                  ),
                                ),
                              ),
                            Padding(
                              padding: EdgeInsets.only(bottom: 12),
                              child: Text(
                                tr(context, '测量时间不能晚于当前时间'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: paletteOf(c).secondary,
                                ),
                              ),
                            ),
                            TextFormField(
                              controller: note,
                              maxLength: 500,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted:
                                  (_) => FocusScope.of(c).unfocus(),
                              maxLines: 2,
                              decoration: InputDecoration(
                                hintText: tr(context, '备注（选填）'),
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.never,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ),
    );
    // Controllers are released after the dialog route finishes its exit animation.
    Future.delayed(Duration(seconds: 1), () {
      weight.dispose();
      fat.dispose();
      note.dispose();
    });
    if (!mounted) return null;
    if (result == 'delete' && existing != null) {
      if (await confirm('删除这条记录？', '删除后无法撤销。')) {
        await save(
          data.copyWith(
            records: data.records.where((r) => r.id != existing.id).toList(),
          ),
        );
      }
      return null;
    } else if (result is Measurement) {
      final ok = await save(
        data.copyWith(
          records: [...data.records.where((r) => r.id != result.id), result],
        ),
      );
      if (ok && mounted) {
        setState(() {
          selected = dayOf(result.time);
          month = DateTime(selected.year, selected.month);
        });
        return result;
      }
    }
    return null;
  }

  Future<void> settings() async {
    final view = viewData;
    final form = GlobalKey<FormState>();
    final h = TextEditingController(text: view.height.toString());
    final g = TextEditingController(
      text: view.displayWeight(view.goal).toStringAsFixed(1),
    );
    final b = TextEditingController(text: view.birthYear?.toString() ?? '');
    bool? selectedMale = view.isMale;
    String? birthError;
    final next = await showModalBottomSheet<BodyData>(
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      context: context,
      builder:
          (c) => StatefulBuilder(
            builder:
                (c, setSheetState) => FormSheet(
                  title: Text(tr(context, '身体档案')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(tr(context, '取消')),
                    ),
                    TextButton(
                      key: const ValueKey('form-submit'),
                      style: TextButton.styleFrom(
                        textStyle: const TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () {
                        final formValid = form.currentState!.validate();
                        final rawBirth = b.text.trim();
                        final parsedBirth =
                            rawBirth.isEmpty
                                ? null
                                : validBirthYear(int.tryParse(rawBirth));
                        final nextBirthError =
                            rawBirth.isNotEmpty && parsedBirth == null
                                ? tr(context, '请输入有效出生年份')
                                : null;
                        if (nextBirthError != birthError) {
                          setSheetState(() => birthError = nextBirthError);
                        }
                        if (formValid && nextBirthError == null) {
                          Navigator.pop(
                            c,
                            data.copyWith(
                              height: double.parse(h.text),
                              goal: double.parse(g.text) / (view.jin ? 2 : 1),
                              isMale: selectedMale,
                              clearIsMale: selectedMale == null,
                              birthYear: parsedBirth,
                              clearBirthYear: parsedBirth == null,
                            ),
                          );
                        }
                      },
                      child: Text(tr(context, '保存')),
                    ),
                  ],
                  child: SingleChildScrollView(
                    child: Form(
                      key: form,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '身高 cm'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: h,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              hintText: '170',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.never,
                            ),
                            validator: (v) {
                              final n = double.tryParse(v ?? '');
                              return n == null ||
                                      !n.isFinite ||
                                      n < 80 ||
                                      n > 250
                                  ? tr(context, '请输入 80–250 cm')
                                  : null;
                            },
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '目标体重 ${view.unit}'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: g,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              hintText: '—',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.never,
                            ),
                            validator: (v) {
                              final n = double.tryParse(v ?? '');
                              final kg =
                                  n == null ? null : n / (view.jin ? 2 : 1);
                              return kg == null ||
                                      !kg.isFinite ||
                                      kg < 10 ||
                                      kg > 500
                                  ? tr(context, '请输入有效目标体重')
                                  : null;
                            },
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '性别'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SegmentedButton<bool>(
                              key: const ValueKey('profile-sex-segment'),
                              style: const ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(
                                  value: true,
                                  label: Text(tr(context, '男')),
                                ),
                                ButtonSegment(
                                  value: false,
                                  label: Text(tr(context, '女')),
                                ),
                              ],
                              selected:
                                  selectedMale == null
                                      ? const <bool>{}
                                      : <bool>{selectedMale!},
                              emptySelectionAllowed: true,
                              onSelectionChanged:
                                  (s) => setSheetState(
                                    () =>
                                        selectedMale =
                                            s.isEmpty ? null : s.first,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '出生年份'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey('profile-birthyear'),
                            controller: b,
                            textInputAction: TextInputAction.done,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              hintText: '1995',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.never,
                              errorText: birthError,
                            ),
                            onChanged: (_) {
                              if (birthError != null) {
                                setSheetState(() => birthError = null);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ),
    );
    Future.delayed(Duration(seconds: 1), () {
      h.dispose();
      g.dispose();
      b.dispose();
    });
    if (next != null) await save(next);
  }

  Future<void> backup() async {
    await showDialog<void>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(tr(context, '导出备份')),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: SelectableText(data.encode()),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(context, '关闭')),
              ),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: data.encode()));
                    message('已复制备份，请粘贴到安全位置保存');
                  } catch (_) {
                    message('复制失败，请直接选择文本复制');
                  }
                },
                icon: Icon(Icons.copy),
                label: Text(tr(context, '复制 JSON')),
              ),
            ],
          ),
    );
  }

  Future<void> restore() async {
    final text = TextEditingController();
    String? error;
    final next = await showModalBottomSheet<BodyData>(
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      context: context,
      builder:
          (c) => StatefulBuilder(
            builder:
                (c, refresh) => FormSheet(
                  title: Text(tr(context, '导入备份')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(tr(context, '取消')),
                    ),
                    TextButton(
                      key: const ValueKey('form-submit'),
                      style: TextButton.styleFrom(
                        textStyle: const TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () {
                        try {
                          if (text.text.length > 10000000) {
                            throw FormatException('备份超过 10 MB');
                          }
                          final d = BodyData.decode(text.text);
                          Navigator.pop(c, d);
                        } catch (_) {
                          refresh(() => error = '备份格式或数值不合法，请检查完整 JSON');
                        }
                      },
                      child: Text(tr(context, '校验备份')),
                    ),
                  ],
                  child: SingleChildScrollView(
                    child: SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: text,
                        minLines: 4,
                        maxLines: 6,
                        decoration: InputDecoration(
                          hintText: tr(context, '粘贴轻衡 JSON 备份'),
                          errorMaxLines: 3,
                          errorText: error == null ? null : tr(context, error!),
                        ),
                      ),
                    ),
                  ),
                ),
          ),
    );
    Future.delayed(Duration(seconds: 1), text.dispose);
    if (next == null || !mounted) return;
    if (await confirm(
      '替换当前数据？',
      '导入 ${next.records.length} 条手动记录、${next.healthSamples.length} 条健康数据和 ${next.keepSamples.length} 天 Keep 数据，替换当前全部记录和设置。请先备份现有数据。',
    )) {
      if (await save(next)) message('备份已导入');
    }
  }

  Future<void> demo() async {
    if (!await confirm('载入演示数据？', '将生成近 45 天的虚构记录，仅用于体验界面，不代表你的身体数据。')) return;
    await save(buildDemoBodyData(data));
  }
}
