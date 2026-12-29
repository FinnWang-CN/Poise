import 'activity_charts.dart';
import 'activity_core.dart';
import 'activity_page.dart';
import 'activity_service.dart';
import 'ai_chart.dart';
import 'ai_chat_page.dart';
import 'ai_config_sheet.dart';
import 'ai_floating_button.dart';
import 'ai_scheduler.dart';
import 'ai_service.dart';
import 'annual_report.dart';
import 'app_updater.dart';
import 'app_version.dart';
import 'calendar_export.dart';
import 'calendar_month_transition.dart';
import 'comparison_page.dart';
import 'food_ai_sheet.dart';
import 'food_charts.dart';
import 'food_page.dart';
import 'meal_photo_store.dart';
import 'nutrition_core.dart';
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
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'design.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

/// Returns the year to promote on Home during year-end (Dec 15 – Jan 15).
int? activeAnnualPromoYear(DateTime now) {
  if (now.month == 12 && now.day >= 15) return now.year;
  if (now.month == 1 && now.day <= 15) return now.year - 1;
  return null;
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
  final ActivityService? activityService;
  final GeminiBodyService? aiService;
  final AiScheduler? aiScheduler;
  final BleScaleTransport? bleScaleTransport;
  final AppUpdater? appUpdater;
  final Uri? initialUri;
  const BodyApp({
    super.key,
    this.healthService,
    this.activityService,
    this.aiService,
    this.aiScheduler,
    this.bleScaleTransport,
    this.appUpdater,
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
    onGenerateTitle: (context) => tr(context, 'Poise · 身体记录'),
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
              activityService: widget.activityService,
              aiService: widget.aiService,
              aiScheduler: widget.aiScheduler,
              bleScaleTransport: widget.bleScaleTransport,
              appUpdater: widget.appUpdater,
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
  final ActivityService? activityService;
  final GeminiBodyService? aiService;
  final AiScheduler? aiScheduler;
  final BleScaleTransport? bleScaleTransport;
  final AppUpdater? appUpdater;
  final AppLanguage language;
  final Future<bool> Function(AppLanguage)? onLanguageChanged;
  final ThemeMode appearanceMode;
  final Future<bool> Function(ThemeMode)? onAppearanceChanged;
  final bool autoLoadDemo;
  const Home({
    super.key,
    this.healthService,
    this.activityService,
    this.aiService,
    this.aiScheduler,
    this.bleScaleTransport,
    this.appUpdater,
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
  late final activityService = widget.activityService ?? ActivityService();
  late final AppUpdater _appUpdater = widget.appUpdater ?? AppUpdater();
  late final bool _ownsAppUpdater = widget.appUpdater == null;
  late final GeminiBodyService aiService =
      widget.aiService ?? GeminiBodyService();
  late final bool _ownsAiService = widget.aiService == null;
  late final BleScaleAutoController _bleAuto;
  bool _bleSheetShowing = false;
  String _appVersion = kAppVersion;
  AppReleaseInfo? _availableUpdate;
  bool _checkingUpdate = false;
  Timer? _updateCheckTimer;
  int? _dismissedAnnualPromoYear;
  static const String _kAnnualPromoDismissedKey =
      'poise.annual_promo_dismissed_year';
  AiConfig _aiConfig = const AiConfig();
  bool _aiHasKey = false;
  bool _aiPinned = false;
  bool _foodEnabled = false;
  bool _calendarCalorieMode = false;
  DateTime? _foodFocusedDay;
  int _foodFocusVersion = 0;
  final FoodStore _foodStore = FoodStore();
  FoodData _foodData = FoodData();
  final ActivityStore _activityStore = ActivityStore();
  ActivityData _activityData = ActivityData();
  ActivitySettings _activitySettings = const ActivitySettings();
  bool _activitySyncing = false;
  DateTime? _lastActivityAttempt;
  bool get _showActivityUi =>
      _activityData.hasAnyData ||
      _activitySettings.pedometerEnabled ||
      _activitySettings.healthConnected;
  int _aiConfigVersion = 0;
  int _aiDockedRange = 30;
  int get _foodPageIndex => _foodEnabled ? 1 : -1;
  int get _trendPageIndex => _foodEnabled ? 2 : 1;
  int get _aiPageIndex => _aiPinned ? (_trendPageIndex + 1) : -1;
  bool get _isFoodTab => _foodEnabled && page == _foodPageIndex;
  bool get _isAiTab => _aiPinned && page == _aiPageIndex;
  int get _stackIndex {
    if (page == 0) return 0;
    if (_isFoodTab) return _aiPinned ? 4 : 3;
    if (page == _trendPageIndex) return 1;
    if (_isAiTab) return 3;
    return 2;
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
    if (!mounted) return;
    if (version != _appVersion) {
      setState(() => _appVersion = version);
    }
    if (!kIsWeb && (widget.appUpdater != null || kReleaseMode)) {
      _updateCheckTimer?.cancel();
      _updateCheckTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) unawaited(_checkForAppUpdate(manual: false));
      });
    }
  }

  Future<void> _checkForAppUpdate({required bool manual}) async {
    if (_checkingUpdate || !mounted || kIsWeb) return;
    setState(() => _checkingUpdate = true);
    try {
      final res = await _appUpdater.checkForUpdate(
        currentVersion: _appVersion,
        manual: manual,
        preferGitCode: !isEnglish(context),
      );
      if (!mounted) return;
      if (res.hasUpdate && res.latest != null) {
        setState(() => _availableUpdate = res.latest);
        if (manual || !res.skipped) {
          await showAppUpdateDialog(
            context,
            currentVersion: _appVersion,
            info: res.latest!,
            updater: _appUpdater,
          );
        }
      } else if (manual) {
        if (res.error != null) {
          message(res.error!);
        } else {
          message('当前已是最新版本 v$_appVersion');
        }
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _bleAuto.dispose();
    if (_ownsAiService) aiService.dispose();
    if (_ownsAppUpdater) _appUpdater.dispose();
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
    var foodEnabled = _foodEnabled;
    try {
      foodEnabled = await _foodStore.loadEnabled();
    } catch (_) {}
    int? dismissedAnnualYear = _dismissedAnnualPromoYear;
    try {
      final prefs = await SharedPreferences.getInstance();
      dismissedAnnualYear = prefs.getInt(_kAnnualPromoDismissedKey);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _dismissedAnnualPromoYear = dismissedAnnualYear;
      _aiConfig = config;
      _aiHasKey = hasKey;
      _aiConfigVersion++;
      if (pinned != _aiPinned) {
        final oldAiIndex = _aiPinned ? (_foodEnabled ? 3 : 2) : -1;
        final insertAt = _foodEnabled ? 3 : 2;
        if (pinned && page >= insertAt) {
          page = page + 1;
        } else if (!pinned && oldAiIndex >= 0) {
          if (page == oldAiIndex) {
            page = 0;
          } else if (page > oldAiIndex) {
            page = page - 1;
          }
        }
        _aiPinned = pinned;
      }
      if (foodEnabled != _foodEnabled) {
        if (foodEnabled && page >= 1) {
          page = page + 1;
        } else if (!foodEnabled) {
          if (page == 1) {
            page = 0;
          } else if (page > 1) {
            page = page - 1;
          }
        }
        _foodEnabled = foodEnabled;
      }
    });
  }

  Future<void> _setFoodEnabled(bool value) async {
    if (value == _foodEnabled) return;
    setState(() {
      if (value && page >= 1) {
        page = page + 1;
      } else if (!value) {
        if (page == 1) {
          page = 0;
        } else if (page > 1) {
          page = page - 1;
        }
        if (_foodData.totalEntries == 0) {
          _calendarCalorieMode = false;
          if (metric == 4) metric = 0;
        }
      }
      _foodEnabled = value;
    });
    try {
      await _foodStore.saveEnabled(value);
    } catch (_) {}
  }

  void openFoodOnDay(DateTime day) {
    final target = dayOf(day);
    setState(() {
      _foodFocusedDay = target;
      _foodFocusVersion++;
      if (!_foodEnabled) {
        _foodEnabled = true;
        unawaited(_foodStore.saveEnabled(true).catchError((_) {}));
      }
      page = 1;
    });
  }

  Future<bool> _saveActivityData(ActivityData next) async {
    setState(() => _activityData = next);
    try {
      await _activityStore.save(next);
      return true;
    } catch (_) {
      message('运动数据保存失败，请检查设备存储后重试');
      return false;
    }
  }

  Future<void> _refreshActivitySettings() async {
    try {
      final loaded = await ActivitySettings.load();
      if (mounted) setState(() => _activitySettings = loaded);
    } catch (_) {}
  }

  Future<void> _openActivityPage() async {
    final all = data.allRecords.toList()..sort(compareMeasurements);
    final weightKg = all.isEmpty ? data.goal : all.last.kg;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => ActivityPage(
              initial: _activityData,
              referenceWeightKg: weightKg,
              service: activityService,
              onSave: _saveActivityData,
              onSettingsChanged: _refreshActivitySettings,
            ),
      ),
    );
    await _refreshActivitySettings();
  }

  Future<void> autoSyncActivity() async {
    if (!mounted ||
        loading ||
        loadError != null ||
        _activitySyncing ||
        !activityService.supported ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final now = DateTime.now();
    if (_lastActivityAttempt != null &&
        now.difference(_lastActivityAttempt!) < const Duration(minutes: 1)) {
      return;
    }
    _activitySyncing = true;
    try {
      final settings = await ActivitySettings.load();
      if (!mounted) return;
      _activitySettings = settings;
      if (!settings.pedometerEnabled &&
          !(settings.healthAutoSync && settings.healthConnected)) {
        return;
      }
      _lastActivityAttempt = now;
      final result = await activityService.syncEnabledSources(
        settings: settings,
        now: now,
      );
      if (!mounted || result.days.isEmpty) return;
      final merged = _activityData.mergeDays(result.days);
      if (merged.encode() != _activityData.encode()) {
        await _saveActivityData(merged);
      }
    } catch (_) {
    } finally {
      _activitySyncing = false;
    }
  }

  Future<void> _saveFoodData(FoodData next) async {
    final previous = _foodData;
    setState(() => _foodData = next);
    try {
      await _foodStore.save(next);
      final removed = collectReferencedMealPhotoIds(
        previous,
      ).difference(collectReferencedMealPhotoIds(next));
      if (removed.isNotEmpty) {
        unawaited(MealPhotoStore.instance.deletePhotos(removed));
      }
    } catch (_) {
      message('饮食数据保存失败，请检查设备存储后重试');
    }
  }

  Future<bool> _appendFoodEntries(
    DateTime day,
    List<FoodEntry> entries, {
    bool saveToFavorites = false,
  }) async {
    if (entries.isEmpty) return false;
    final key = dateLabel(dayOf(day));
    final currentLog = _foodData.day(key);
    var nextData = _foodData.withDay(
      currentLog.copyWith(entries: [...currentLog.entries, ...entries]),
    );
    if (saveToFavorites) {
      for (final e in entries) {
        nextData = nextData.withFavorite(e);
      }
    }
    await _saveFoodData(nextData);
    if (!_foodEnabled) {
      await _setFoodEnabled(true);
    }
    return true;
  }

  MealType _defaultMealForTime() {
    final hour = DateTime.now().hour;
    if (hour < 10) return MealType.breakfast;
    if (hour < 14) return MealType.lunch;
    if (hour < 20) return MealType.dinner;
    return MealType.snack;
  }

  Future<void> _openQuickAddFood(
    DateTime day, {
    bool popBeforeOpenDay = false,
  }) async {
    final target = dayOf(day);
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (c) {
        final p = paletteOf(c);
        Widget optionTile({
          required Key tileKey,
          required IconData icon,
          required Color color,
          required String title,
          required String subtitle,
          required String value,
        }) => Container(
          decoration: poiseCardDecoration(c, radius: 18),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: tileKey,
              onTap: () => Navigator.pop(c, value),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    settingIcon(icon, color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tr(c, title),
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: p.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr(c, subtitle),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: p.secondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${tr(c, '记饮食')} · ${dateLabel(target)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                optionTile(
                  tileKey: const ValueKey('home-food-quick-ai'),
                  icon: CupertinoIcons.sparkles,
                  color: p.accentColor,
                  title: 'AI 记餐（拍照 / 一句话）',
                  subtitle: '自动压缩大图，支持识别标签与估算营养',
                  value: 'ai',
                ),
                const SizedBox(height: 10),
                optionTile(
                  tileKey: const ValueKey('home-food-quick-manual'),
                  icon: Icons.edit_outlined,
                  color: p.warmAccent,
                  title: '手动添加食物',
                  subtitle: '直接填写餐次、食物名称与热量',
                  value: 'manual',
                ),
                const SizedBox(height: 10),
                optionTile(
                  tileKey: const ValueKey('home-food-quick-open-day'),
                  icon: Icons.restaurant_outlined,
                  color: p.cyanAccent,
                  title: '查看当日饮食明细',
                  subtitle: '进入饮食页管理三餐、常用餐与校准',
                  value: 'open',
                ),
              ],
            ),
          ),
        );
      },
    );

    if (choice == null || !mounted) return;
    if (choice == 'open') {
      if (popBeforeOpenDay && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      openFoodOnDay(target);
      return;
    }
    if (choice == 'ai') {
      final result = await showAiFoodEstimateSheet(
        context: context,
        aiService: aiService,
        initialMeal: _defaultMealForTime(),
        onOpenAiConfig: openAiConfig,
      );
      if (result == null || result.entries.isEmpty || !mounted) return;
      await _appendFoodEntries(
        target,
        result.entries,
        saveToFavorites: result.saveToFavorites,
      );
      if (!mounted) return;
      message('已记录 ${result.entries.length} 项食物');
      return;
    }
    if (choice == 'manual') {
      final result = await showManualFoodEntrySheet(
        context: context,
        initialMeal: _defaultMealForTime(),
      );
      if (result == null || !mounted) return;
      await _appendFoodEntries(
        target,
        [result.entry],
        saveToFavorites: result.saveToFavorites,
      );
      if (!mounted) return;
      message('已记录 1 项食物');
    }
  }

  Future<void> _setAiPinned(bool value) async {
    if (value == _aiPinned) return;
    setState(() {
      final insertAt = _foodEnabled ? 3 : 2;
      if (value && page >= insertAt) {
        page = page + 1;
      } else if (!value) {
        if (page == insertAt) {
          page = 0;
        } else if (page > insertAt) {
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
      autoSyncActivity();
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
      FoodData loadedFood = FoodData();
      try {
        loadedFood = await _foodStore.load();
      } catch (_) {}
      if (widget.autoLoadDemo && loadedFood.totalEntries == 0) {
        loadedFood = buildDemoFoodData();
        unawaited(_foodStore.save(loadedFood).catchError((_) {}));
      }
      ActivityData loadedActivity = ActivityData();
      ActivitySettings loadedActivitySettings = const ActivitySettings();
      try {
        loadedActivity = await _activityStore.load();
        loadedActivitySettings = await ActivitySettings.load();
      } catch (_) {}
      if (widget.autoLoadDemo && !loadedActivity.hasAnyData) {
        loadedActivity = buildDemoActivityData();
        unawaited(_activityStore.save(loadedActivity).catchError((_) {}));
      }
      if (mounted) {
        setState(() {
          data = d;
          _foodData = loadedFood;
          _activityData = loadedActivity;
          _activitySettings = loadedActivitySettings;
          loading = false;
          loadError = null;
        });
        autoSyncHealth();
        autoSyncActivity();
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
                          foodData:
                              _foodEnabled || _foodData.totalEntries > 0
                                  ? _foodData
                                  : null,
                          initialRange: _aiDockedRange,
                          service: aiService,
                          scheduler: widget.aiScheduler,
                          embedded: true,
                          configVersion: _aiConfigVersion,
                          onConfigUpdated: _refreshAiStatus,
                          onSaveFoodEntries:
                              (day, entries) =>
                                  _appendFoodEntries(day, entries),
                        ),
                      if (_foodEnabled)
                        FoodPage(
                          key: const ValueKey('docked-food-page'),
                          bodyData: viewData,
                          foodData: _foodData,
                          activityData: _activityData,
                          autoFillActivityBurn:
                              _activitySettings.autoFillFoodBurn,
                          aiService: aiService,
                          onSave: _saveFoodData,
                          onOpenAiConfig: openAiConfig,
                          onOpenProfile: settings,
                          focusedDay: _foodFocusedDay,
                          focusVersion: _foodFocusVersion,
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
                  toolbarHeight: 46,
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
                          tr(context, 'Poise'),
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
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                BrandMark(size: 36),
                                SizedBox(width: 10),
                                Text(
                                  tr(context, 'Poise'),
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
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
                            showFoodTab: _foodEnabled,
                          );
                          final tabIcons = FrostedTabs.iconsFor(
                            showAiTab: _aiPinned,
                            showFoodTab: _foodEnabled,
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
                  showFoodTab: _foodEnabled,
                  onChanged: (i) => setState(() => page = i),
                ),
      );
    },
  );
  Widget panel(Widget child, {double padding = 16, bool tinted = false}) =>
      Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: EdgeInsets.all(padding),
        decoration: poiseCardDecoration(context, radius: 22, tinted: tinted),
        child: child,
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
        builder:
            (_) => ComparisonPage(
              data: data,
              initialDay: selected,
              scheduler: widget.aiScheduler,
            ),
      ),
    );
  }

  void openAiChat({int? initialRange}) {
    if (_aiPinned) {
      setState(() {
        _aiDockedRange = initialRange ?? range;
        page = _aiPageIndex;
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => AiChatPage(
              data: data,
              foodData:
                  _foodEnabled || _foodData.totalEntries > 0 ? _foodData : null,
              initialRange: initialRange ?? range,
              service: aiService,
              scheduler: widget.aiScheduler,
              onConfigUpdated: _refreshAiStatus,
              onSaveFoodEntries:
                  (day, entries) => _appendFoodEntries(day, entries),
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
      foodData: (_foodEnabled || _foodData.totalEntries > 0) ? _foodData : null,
      initialCalorieMode:
          (_foodEnabled || _foodData.totalEntries > 0) && _calendarCalorieMode,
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

  void _openMonthCalendar() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (routeCtx) => StatefulBuilder(
              builder: (ctx, setModalState) {
                final p = paletteOf(ctx);
                void syncSet(VoidCallback fn) {
                  setState(fn);
                  if (routeCtx.mounted) setModalState(() {});
                }

                return Scaffold(
                  backgroundColor: p.background,
                  appBar: AppBar(
                    title: Text(tr(ctx, '月度日历')),
                    actions: [
                      IconButton(
                        key: const ValueKey('calendar-export-btn'),
                        tooltip: tr(ctx, '导出日历'),
                        onPressed: () => openCalendarExport(month),
                        icon: Icon(
                          CupertinoIcons.share,
                          size: 19,
                          color: p.accentColor,
                        ),
                      ),
                      IconButton(
                        tooltip: tr(ctx, '数据对比'),
                        onPressed: openComparison,
                        icon: Icon(
                          CupertinoIcons.arrow_right_arrow_left,
                          size: 18,
                          color: p.accentColor,
                        ),
                      ),
                    ],
                  ),
                  body: SafeArea(
                    top: false,
                    child: _monthCalendarBody(
                      ctx,
                      syncSet: syncSet,
                      onAddWeight: () async {
                        await edit();
                        if (routeCtx.mounted) setModalState(() {});
                      },
                      onAddFood: () async {
                        await _openQuickAddFood(
                          selected,
                          popBeforeOpenDay: true,
                        );
                        if (routeCtx.mounted) setModalState(() {});
                      },
                    ),
                  ),
                );
              },
            ),
      ),
    );
  }

  Widget _roundHeaderIcon({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) => PoiseRoundHeaderIcon(
    key: key,
    icon: icon,
    tooltip: tooltip,
    onPressed: onPressed,
    color: color,
  );

  Widget _softCircleIcon(IconData icon, Color color, {double size = 28}) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: size * 0.54, color: color),
      );

  Widget calendarPage() {
    final p = paletteOf(context);
    final d = viewData;
    final today = dayOf(DateTime.now());
    final selectedRecords = d.onDay(selected, Period.all).reversed.toList();
    final allSorted = d.allRecords.toList()..sort(compareMeasurements);
    final heroRecord =
        selectedRecords.isNotEmpty
            ? selectedRecords.first
            : (allSorted.isNotEmpty ? allSorted.last : null);
    final heroIsSelectedDay = selectedRecords.isNotEmpty && heroRecord != null;
    Measurement? prevRecord;
    if (heroRecord != null) {
      final idx = allSorted.indexWhere((r) => r.id == heroRecord.id);
      if (idx > 0) prevRecord = allSorted[idx - 1];
    }
    final weightDeltaDisplay =
        (heroRecord != null && prevRecord != null)
            ? d.displayWeight(heroRecord.kg) - d.displayWeight(prevRecord.kg)
            : null;
    final heroBmi = heroRecord?.bmi(d.height);
    final sparkSeries =
        d
            .trend(
              0,
              DateTime(selected.year, selected.month, selected.day - 29),
              selected,
            )
            .map((e) => e.value)
            .toList();
    final sparkValues =
        sparkSeries.length > 14
            ? sparkSeries.sublist(sparkSeries.length - 14)
            : sparkSeries;
    final goalDisplay = d.displayWeight(d.goal);
    final gapToGoal =
        heroRecord == null
            ? null
            : d.displayWeight(heroRecord.kg) - goalDisplay;
    final goalProgress = () {
      if (heroRecord == null || allSorted.isEmpty) return 0.0;
      final startKg = allSorted.first.kg;
      final totalDist = (startKg - d.goal).abs();
      if (totalDist < 0.2) {
        return (heroRecord.kg - d.goal).abs() <= 0.3 ? 1.0 : 0.5;
      }
      final done = (startKg - heroRecord.kg) * (startKg >= d.goal ? 1 : -1);
      return (done / totalDist).clamp(0.06, 1.0);
    }();

    final fatRecords = allSorted.where((r) => r.fat != null).toList();
    final latestFatEntry =
        heroRecord?.fat != null
            ? heroRecord
            : (fatRecords.isNotEmpty ? fatRecords.last : null);
    final latestFat = latestFatEntry?.fat;
    Measurement? prevFatRecord;
    if (latestFatEntry != null) {
      final fIdx = fatRecords.indexWhere((r) => r.id == latestFatEntry.id);
      if (fIdx > 0) prevFatRecord = fatRecords[fIdx - 1];
    }
    final fatDelta =
        (latestFat != null && prevFatRecord?.fat != null)
            ? latestFat - prevFatRecord!.fat!
            : null;

    final showFoodControls = _foodEnabled || _foodData.totalEntries > 0;
    final targets =
        showFoodControls ? calculateNutritionTargets(data: d) : null;
    final calorieTarget = targets?.calorie;
    final selectedFood =
        showFoodControls ? _foodData.summaryForDate(dateLabel(selected)) : null;
    final foodKcal = selectedFood?.totalKcal;
    final hasFood = foodKcal != null && foodKcal > 0;
    final foodStatus =
        (hasFood && calorieTarget != null)
            ? evaluateNutrientStatus(foodKcal, calorieTarget)
            : null;
    final targetMid =
        calorieTarget == null
            ? null
            : (calorieTarget.low + calorieTarget.high) / 2.0;
    final foodProgress =
        !hasFood
            ? 0.0
            : (targetMid != null && targetMid > 0)
            ? (foodKcal / targetMid).clamp(0.10, 1.0)
            : 0.72;

    final trend7 = d.trend(
      0,
      DateTime(selected.year, selected.month, selected.day - 6),
      selected,
    );
    final delta7 =
        trend7.length > 1 ? trend7.last.value - trend7.first.value : null;

    final weekStart = DateTime(
      selected.year,
      selected.month,
      selected.day - (selected.weekday % 7),
    );
    const weekdays = ['日', '一', '二', '三', '四', '五', '六'];

    return ListView(
      key: const ValueKey('calendar-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        // 1. Compact header + Month calendar trigger.
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        tr(
                          context,
                          MaterialLocalizations.of(
                            context,
                          ).formatMonthYear(selected),
                        ),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: p.text,
                        ),
                      ),
                    ),
                  ),
                  if (selected != today) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        backgroundColor: p.accentColor.withValues(alpha: 0.12),
                        shape: const StadiumBorder(),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed:
                          () => setState(() {
                            selected = today;
                            month = DateTime(today.year, today.month);
                          }),
                      child: Text(
                        tr(context, '今天'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.accentColor,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _roundHeaderIcon(
              key: const ValueKey('calendar-open-month-btn'),
              icon: CupertinoIcons.calendar,
              tooltip: tr(context, '月度日历'),
              onPressed: _openMonthCalendar,
              color: p.accentColor,
            ),
            const SizedBox(width: 8),
            _roundHeaderIcon(
              key: const ValueKey('calendar-export-btn'),
              icon: CupertinoIcons.share,
              tooltip: tr(context, '导出日历'),
              onPressed: () => openCalendarExport(month),
            ),
            const SizedBox(width: 8),
            _roundHeaderIcon(
              icon: CupertinoIcons.arrow_right_arrow_left,
              tooltip: tr(context, '数据对比'),
              onPressed: openComparison,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 2. Lightweight 7-day week strip.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: poiseCardDecoration(context, radius: 18),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 36,
                  ),
                  onPressed:
                      () => setState(() {
                        selected = DateTime(
                          selected.year,
                          selected.month,
                          selected.day - 7,
                        );
                        month = DateTime(selected.year, selected.month);
                      }),
                  icon: Icon(
                    CupertinoIcons.chevron_left,
                    size: 14,
                    color: p.secondary,
                  ),
                ),
              ),
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: () {
                    final day = DateTime(
                      weekStart.year,
                      weekStart.month,
                      weekStart.day + i,
                    );
                    final isSel = day == selected;
                    final isToday = day == today;
                    final hasWeight = d.onDay(day, Period.all).isNotEmpty;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap:
                          () => setState(() {
                            selected = day;
                            month = DateTime(day.year, day.month);
                          }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tr(context, weekdays[i]),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                color: isSel ? p.accentColor : p.secondary,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Container(
                              width: 29,
                              height: 29,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color:
                                    isSel
                                        ? p.accentColor
                                        : isToday
                                        ? p.accentColor.withValues(alpha: 0.12)
                                        : Colors.transparent,
                              ),
                              child: Text(
                                '${day.day}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight:
                                      isSel || isToday
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                  color: isSel ? Colors.white : p.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color:
                                    hasWeight
                                        ? p.accentColor.withValues(
                                          alpha: isSel ? 0.9 : 0.48,
                                        )
                                        : Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }(),
                ),
              SizedBox(
                width: 24,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 36,
                  ),
                  onPressed:
                      () => setState(() {
                        selected = DateTime(
                          selected.year,
                          selected.month,
                          selected.day + 7,
                        );
                        month = DateTime(selected.year, selected.month);
                      }),
                  icon: Icon(
                    CupertinoIcons.chevron_right,
                    size: 14,
                    color: p.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2.5 Year-end Annual Report promo banner (Dec 15 – Jan 15, dismissible per year).
        () {
          final promoYear = activeAnnualPromoYear(DateTime.now());
          if (promoYear == null || _dismissedAnnualPromoYear == promoYear) {
            return const SizedBox.shrink();
          }
          if (!availableAnnualYears(data).contains(promoYear)) {
            return const SizedBox.shrink();
          }
          final aStats = computeAnnualReportStats(
            data: data,
            year: promoYear,
            english: isEnglish(context),
          );
          if (aStats.totalLoggedDays == 0) {
            return const SizedBox.shrink();
          }
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final subtitle =
              aStats.weightDelta != null && aStats.weightDelta!.abs() >= 0.05
                  ? tr(
                    context,
                    '记录 ${aStats.totalLoggedDays} 天 · 变化 ${formatPoiseDelta(aStats.weightDelta!, unit: aStats.weightUnit)}',
                  )
                  : tr(context, '点击回顾你的年度变化');
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              key: const ValueKey('home-annual-report-banner'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors:
                      isDark
                          ? const [Color(0xFF142A23), Color(0xFF131D22)]
                          : const [Color(0xFFE7F9F2), Color(0xFFECF6F9)],
                ),
                border: Border.all(
                  color: p.accentColor.withValues(alpha: isDark ? .34 : .26),
                  width: .8,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap:
                      () => _openAnnualReportSheet(
                        initialYear: promoYear,
                        initialFormat: AnnualPosterFormat.cardDeck,
                      ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(13, 11, 6, 11),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accentColor.withValues(
                              alpha: isDark ? .20 : .14,
                            ),
                            border: Border.all(
                              color: p.accentColor.withValues(alpha: .35),
                              width: .7,
                            ),
                          ),
                          child: Icon(
                            CupertinoIcons.rosette,
                            size: 18,
                            color: p.accentColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tr(context, '$promoYear 年度身体报告已生成'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.text,
                                ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.secondary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.accentColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tr(context, '查看'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.onAccent,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('home-annual-report-dismiss'),
                          tooltip: tr(context, '关闭'),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                            width: 28,
                            height: 28,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            CupertinoIcons.xmark,
                            size: 13,
                            color: p.secondary.withValues(alpha: .75),
                          ),
                          onPressed: () async {
                            setState(
                              () => _dismissedAnnualPromoYear = promoYear,
                            );
                            try {
                              final prefs =
                                  await SharedPreferences.getInstance();
                              await prefs.setInt(
                                _kAnnualPromoDismissedKey,
                                promoYear,
                              );
                            } catch (_) {}
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }(),

        // 3. Hero Weight & Sparkline card.
        Container(
          decoration: poiseCardDecoration(context, radius: 24, tinted: true),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap:
                  saving
                      ? null
                      : () {
                        if (heroRecord != null) {
                          openRecordDetail(heroRecord);
                        } else {
                          edit();
                        }
                      },
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _softCircleIcon(CupertinoIcons.gauge, p.accentColor),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr(context, '体重'),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.text,
                            ),
                          ),
                        ),
                        if (weightDeltaDisplay != null)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: p.accentColor.withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  tr(
                                    context,
                                    '较上次 ${weightDeltaDisplay > 0 ? '+' : ''}${weightDeltaDisplay.toStringAsFixed(1)} ${d.unit}',
                                  ),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.accentColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_forward,
                          size: 15,
                          color: p.secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      heroRecord == null
                                          ? '—'
                                          : d
                                              .displayWeight(heroRecord.kg)
                                              .toStringAsFixed(2),
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -1.0,
                                        color: p.text,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      d.unit,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                heroRecord == null
                                    ? tr(context, '添加第一条体重记录')
                                    : [
                                      if (!heroIsSelectedDay)
                                        tr(
                                          context,
                                          '最新 ${dateLabel(heroRecord.time).substring(5)}',
                                        ),
                                      'BMI ${heroBmi!.toStringAsFixed(1)}',
                                    ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (sparkValues.length >= 2) ...[
                          const SizedBox(width: 10),
                          HeroMiniSparkline(
                            values: sparkValues,
                            color: p.accentColor,
                            width: 104,
                            height: 46,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: goalProgress,
                        minHeight: 6,
                        backgroundColor: p.accentColor.withValues(alpha: 0.13),
                        valueColor: AlwaysStoppedAnimation(p.accentColor),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${tr(context, '目标')} ${goalDisplay.toStringAsFixed(1)} ${d.unit}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.secondary,
                            ),
                          ),
                        ),
                        if (gapToGoal != null)
                          Text(
                            gapToGoal.abs() < 0.05
                                ? tr(context, '已达目标')
                                : tr(
                                  context,
                                  '距目标 ${gapToGoal.abs().toStringAsFixed(1)} ${d.unit}',
                                ),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.text,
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
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 4. Two-column Bento metric cards.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _bentoCard(
                  icon: CupertinoIcons.percent,
                  iconColor: p.cyanAccent,
                  label: '体脂率',
                  value:
                      latestFat == null
                          ? '—'
                          : '${latestFat.toStringAsFixed(1)}%',
                  caption:
                      fatDelta != null
                          ? tr(
                            context,
                            '较上次 ${fatDelta > 0 ? '+' : ''}${fatDelta.toStringAsFixed(1)}%',
                          )
                          : latestFat != null
                          ? tr(context, '点体重卡看 20 项')
                          : tr(context, '暂无体脂数据'),
                  onTap:
                      heroRecord != null
                          ? () => openRecordDetail(heroRecord)
                          : () => setState(() => page = _trendPageIndex),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child:
                    showFoodControls
                        ? _bentoCard(
                          icon: CupertinoIcons.flame_fill,
                          iconColor: p.warmAccent,
                          label: '热量',
                          value: hasFood ? '${foodKcal.round()}' : '—',
                          trailing: AppleRing(
                            size: 32,
                            strokeWidth: 3.4,
                            progress: foodProgress,
                            color:
                                hasFood
                                    ? foodStatusColor(foodStatus, p)
                                    : p.accentColor,
                          ),
                          caption:
                              selectedFood?.protein != null
                                  ? tr(
                                    context,
                                    '蛋白 ${selectedFood!.protein!.round()} g',
                                  )
                                  : calorieTarget != null
                                  ? tr(
                                    context,
                                    '热量目标 ${calorieTarget.low.round()}–${calorieTarget.high.round()}',
                                  )
                                  : tr(context, '点击查看饮食明细'),
                          onTap: () => openFoodOnDay(selected),
                        )
                        : _bentoCard(
                          icon: CupertinoIcons.chart_bar_fill,
                          iconColor: p.accentColor,
                          label: '近 7 天变化',
                          value:
                              delta7 == null
                                  ? '—'
                                  : '${delta7 > 0 ? '+' : ''}${delta7.toStringAsFixed(1)}',
                          caption:
                              trend7.length > 1
                                  ? '${d.unit} · ${tr(context, '记录 ${trend7.length} 天')}'
                                  : tr(context, '记录 7 天查看趋势'),
                          onTap: () => setState(() => page = _trendPageIndex),
                        ),
              ),
            ],
          ),
        ),

        // 5. Today's Macro Ratio Card (only when Food is enabled or has entries).
        if (showFoodControls) ...[
          const SizedBox(height: 12),
          Container(
            decoration: poiseCardDecoration(context, radius: 22),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('calendar-day-food-bar'),
                onTap: () => openFoodOnDay(selected),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _softCircleIcon(
                            Icons.restaurant_outlined,
                            p.accentColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(context, '今日饮食'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                            ),
                          ),
                          Text(
                            hasFood ? '${foodKcal.round()} kcal' : '— kcal',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 14,
                            color: p.secondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      MacroRatioBar(
                        protein: selectedFood?.protein,
                        carbs: selectedFood?.carbs,
                        fat: selectedFood?.fat,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        if (_showActivityUi) ...[
          () {
            final actDay = _activityData.day(dateLabel(selected));
            final actSteps = actDay.steps;
            final actGoal = _activityData.stepGoal;
            final actProgress =
                actSteps == null || actGoal <= 0
                    ? 0.0
                    : (actSteps / actGoal).clamp(0.0, 1.0);
            final allRecs = d.allRecords.toList()..sort(compareMeasurements);
            final refKg = allRecs.isEmpty ? d.goal : allRecs.last.kg;
            final actBurn = actDay.effectiveBurnKcal(weightKg: refKg);
            final isSelToday = dayOf(selected) == today;
            final actTitle =
                isSelToday
                    ? tr(context, '今日步数')
                    : tr(
                      context,
                      '${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')} 步数',
                    );
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Container(
                decoration: poiseCardDecoration(context, radius: 22),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const ValueKey('today-activity-card'),
                    onTap: _openActivityPage,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          AppleRing(
                            size: 40,
                            strokeWidth: 4.2,
                            progress: actProgress,
                            color: p.accentColor,
                            child: Icon(
                              Icons.directions_walk_rounded,
                              size: 18,
                              color: p.accentColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  actTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.text,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (actBurn != null)
                                      '${actBurn.round()} kcal${actDay.isBurnEstimated ? ' (${tr(context, '估')})' : ''}',
                                    if (actDay.workouts.isNotEmpty)
                                      tr(
                                        context,
                                        '${actDay.workouts.length} 次锻炼',
                                      ),
                                    if (actBurn == null &&
                                        actDay.workouts.isEmpty)
                                      '${tr(context, '目标')} ${formatSteps(actGoal)}',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                actSteps == null
                                    ? '—'
                                    : formatSteps(actSteps),
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                  color: p.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                tr(context, '步'),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 14,
                            color: p.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }(),
        ],
        const SizedBox(height: 16),

        // 6. Selected day measurement records.
        ...() {
          final isSelectedToday = dayOf(selected) == today;
          final dayTitle =
              isSelectedToday
                  ? tr(context, '今日记录')
                  : tr(
                    context,
                    '${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')} 记录',
                  );
          Widget titleWithBadge({bool showCount = false}) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  dayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
              ),
              if (showCount) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6.5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: p.raised,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${selectedRecords.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.secondary,
                      height: 1.2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          );

          if (selectedRecords.isEmpty) {
            return <Widget>[
              Padding(
                key: const ValueKey('day-records'),
                padding: const EdgeInsets.only(bottom: 8, left: 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: titleWithBadge(),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                decoration: poiseCardDecoration(context, radius: 20),
                child: Column(
                  children: [
                    Text(
                      tr(context, '这一天还没有记录'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _dayRecordQuickAddPills(
                      context,
                      p,
                      compact: false,
                      alignment: WrapAlignment.center,
                    ),
                  ],
                ),
              ),
            ];
          }
          return <Widget>[
            LayoutBuilder(
              key: const ValueKey('day-records'),
              builder: (ctx, constraints) {
                final textScale = MediaQuery.textScalerOf(ctx).scale(1);
                final inlineActions =
                    constraints.maxWidth >= 300 && textScale <= 1.15;
                if (inlineActions) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10, left: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: titleWithBadge(showCount: true)),
                        const SizedBox(width: 8),
                        _dayRecordQuickAddPills(
                          ctx,
                          p,
                          compact: true,
                          alignment: WrapAlignment.end,
                        ),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10, left: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleWithBadge(showCount: true),
                      const SizedBox(height: 8),
                      _dayRecordQuickAddPills(
                        ctx,
                        p,
                        compact: true,
                        alignment: WrapAlignment.start,
                      ),
                    ],
                  ),
                );
              },
            ),
            for (final r in selectedRecords) recordCard(r, compact: true),
          ];
        }(),
      ],
    );
  }

  Widget _dayRecordQuickAddPills(
    BuildContext context,
    AppPalette p, {
    required bool compact,
    required WrapAlignment alignment,
  }) {
    final minH = compact ? 28.0 : 36.0;
    final hPad = compact ? 10.0 : 14.0;
    final vPad = compact ? 4.0 : 8.0;
    final iconSize = compact ? 13.0 : 15.0;
    final fontSize = compact ? 12.0 : 13.0;
    return Wrap(
      spacing: compact ? 8 : 10,
      runSpacing: compact ? 6 : 8,
      alignment: alignment,
      children: [
        FilledButton.tonalIcon(
          key: const ValueKey('day-records-add-weight'),
          onPressed: () => edit(),
          style: FilledButton.styleFrom(
            backgroundColor: p.accentColor.withValues(alpha: .14),
            foregroundColor: p.accentColor,
            minimumSize: Size(0, minH),
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: compact ? VisualDensity.compact : null,
            textStyle: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: Icon(CupertinoIcons.add, size: iconSize),
          label: Text(tr(context, '记体重')),
        ),
        FilledButton.tonalIcon(
          key: const ValueKey('day-records-add-food'),
          onPressed: () => _openQuickAddFood(selected),
          style: FilledButton.styleFrom(
            backgroundColor: p.warmAccent.withValues(alpha: .14),
            foregroundColor: p.warmAccent,
            minimumSize: Size(0, minH),
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: compact ? VisualDensity.compact : null,
            textStyle: TextStyle(
              fontFamily: 'NotoSansSC',
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: Icon(Icons.restaurant_outlined, size: iconSize),
          label: Text(tr(context, '记饮食')),
        ),
      ],
    );
  }

  Widget _bentoCard({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required String caption,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    final p = paletteOf(context);
    return Container(
      decoration: poiseCardDecoration(context, radius: 22),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    _softCircleIcon(icon, iconColor, size: 26),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        tr(context, label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: p.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 6),
                      trailing,
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _monthCalendarBody(
    BuildContext context, {
    required void Function(VoidCallback) syncSet,
    VoidCallback? onAddWeight,
    VoidCallback? onAddFood,
  }) {
    final records = data.onDay(selected, period).reversed.toList();
    final calendarMonth = month;
    final first = DateTime(calendarMonth.year, calendarMonth.month, 1);
    final last = DateTime(calendarMonth.year, calendarMonth.month + 1, 0);
    final offset = first.weekday % 7;
    final length = last.day;
    final cells = ((offset + length) / 7).ceil() * 7;
    final showFoodControls = _foodEnabled || _foodData.totalEntries > 0;
    final calorieMode = showFoodControls && _calendarCalorieMode;
    final targets =
        showFoodControls ? calculateNutritionTargets(data: viewData) : null;
    final calorieTarget = targets?.calorie;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = paletteOf(context);
    final monthStats =
        calorieMode
            ? collectFoodSeries(
              foodData: _foodData,
              start: first,
              end: last,
              calorieTarget: calorieTarget,
            )
            : null;
    final selectedFoodSummary =
        showFoodControls ? _foodData.summaryForDate(dateLabel(selected)) : null;
    final selectedFoodStatus =
        (selectedFoodSummary?.totalKcal != null &&
                selectedFoodSummary!.totalKcal! > 0 &&
                calorieTarget != null)
            ? evaluateNutrientStatus(
              selectedFoodSummary.totalKcal!,
              calorieTarget,
            )
            : null;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 650;
        final weeks = cells / 7;
        return Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, upperBox) {
                  final reserved =
                      compact
                          ? (showFoodControls ? 202 : 162)
                          : (showFoodControls ? 214 : 172);
                  final rowHeight = ((upperBox.maxHeight - reserved) / weeks)
                      .clamp(
                        calorieMode ? 44.0 : 34.0,
                        calorieMode ? 68.0 : 62.0,
                      );
                  final ringSize = (rowHeight - 22.0).clamp(24.0, 34.0);
                  final targetMid =
                      calorieTarget == null
                          ? null
                          : (calorieTarget.low + calorieTarget.high) / 2.0;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  tr(
                                    context,
                                    MaterialLocalizations.of(
                                      context,
                                    ).formatMonthYear(month),
                                  ),
                                  style: TextStyle(
                                    fontSize: compact ? 20 : 23,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                    color: p.text,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: tr(context, '上个月'),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(
                                width: 32,
                                height: 32,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed:
                                  () => syncSet(() => changeCalendarMonth(-1)),
                              icon: Icon(
                                CupertinoIcons.chevron_left,
                                size: 18,
                                color: p.secondary,
                              ),
                            ),
                            IconButton(
                              tooltip: tr(context, '下个月'),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(
                                width: 32,
                                height: 32,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed:
                                  () => syncSet(() => changeCalendarMonth(1)),
                              icon: Icon(
                                CupertinoIcons.chevron_right,
                                size: 18,
                                color: p.secondary,
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 30),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed:
                                  () => syncSet(() {
                                    selected = dayOf(DateTime.now());
                                    month = DateTime(
                                      selected.year,
                                      selected.month,
                                    );
                                  }),
                              child: Text(
                                tr(context, '今天'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (showFoodControls) ...[
                          AppleSegments<bool>(
                            key: const ValueKey('calendar-mode-toggle'),
                            value: calorieMode,
                            items: const {false: '体重', true: '热量'},
                            onChanged:
                                (v) => syncSet(() => _calendarCalorieMode = v),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (!calorieMode)
                          AppleSegments<Period>(
                            value: period,
                            items: {for (final p in Period.values) p: p.label},
                            onChanged: (p) => syncSet(() => period = p),
                          )
                        else
                          Container(
                            key: const ValueKey(
                              'calendar-month-calorie-summary',
                            ),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: poiseCardDecoration(
                              context,
                              radius: 18,
                            ),
                            child:
                                monthStats!.loggedDays == 0
                                    ? Text(
                                      tr(context, '本月还没有饮食记录'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: p.secondary,
                                      ),
                                    )
                                    : Row(
                                      children: [
                                        Expanded(
                                          child: _calStatCell(
                                            context,
                                            '${monthStats.avgKcal!.round()}',
                                            '日均摄入',
                                            p.text,
                                          ),
                                        ),
                                        Expanded(
                                          child: _calStatCell(
                                            context,
                                            calorieTarget != null
                                                ? '${monthStats.idealDays}/${monthStats.loggedDays}'
                                                : '${monthStats.loggedDays}',
                                            calorieTarget != null
                                                ? '目标达标率'
                                                : '记录天数',
                                            p.accentColor,
                                          ),
                                        ),
                                        Expanded(
                                          child: _calStatCell(
                                            context,
                                            monthStats.avgProtein == null
                                                ? '—'
                                                : '${monthStats.avgProtein!.round()} g',
                                            '日均蛋白',
                                            p.text,
                                          ),
                                        ),
                                      ],
                                    ),
                          ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                          decoration: poiseCardDecoration(context, radius: 22),
                          child: GestureDetector(
                            key: const ValueKey('calendar-month-swipe'),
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
                                syncSet(
                                  () =>
                                      changeCalendarMonth(distance < 0 ? 1 : -1),
                                );
                              }
                            },
                            child: Column(
                              children: [
                                Row(
                                  children:
                                      ['日', '一', '二', '三', '四', '五', '六']
                                          .map(
                                            (s) => Expanded(
                                              child: Center(
                                                child: Text(
                                                  tr(context, s),
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: p.secondary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                ),
                                const SizedBox(height: 6),
                                CalendarMonthTransition(
                                  month: calendarMonth,
                                  child: GridView.builder(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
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
                                      final list =
                                          calorieMode
                                              ? const <Measurement>[]
                                              : data.onDay(day, period);
                                      final foodKcal =
                                          showFoodControls
                                              ? _foodData
                                                  .summaryForDate(
                                                    dateLabel(day),
                                                  )
                                                  .totalKcal
                                              : null;
                                      final hasFood =
                                          foodKcal != null && foodKcal > 0;
                                      final dayFoodStatus =
                                          (hasFood && calorieTarget != null)
                                              ? evaluateNutrientStatus(
                                                foodKcal,
                                                calorieTarget,
                                              )
                                              : null;
                                      final active = day == selected;
                                      final isToday =
                                          day == dayOf(DateTime.now());
                                      final ringColor =
                                          hasFood
                                              ? foodStatusColor(
                                                dayFoodStatus,
                                                p,
                                              )
                                              : p.line;
                                      final ringProgress =
                                          !hasFood
                                              ? 0.0
                                              : (targetMid != null &&
                                                  targetMid > 0)
                                              ? (foodKcal / targetMid).clamp(
                                                0.14,
                                                1.0,
                                              )
                                              : 0.78;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap:
                                            () => syncSet(() {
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
                                            child:
                                                calorieMode
                                                    ? Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Opacity(
                                                          opacity:
                                                              inMonth
                                                                  ? 1.0
                                                                  : 0.35,
                                                          child: AppleRing(
                                                            size: ringSize,
                                                            strokeWidth: 2.4,
                                                            progress:
                                                                ringProgress,
                                                            color: ringColor,
                                                            trackColor:
                                                                hasFood
                                                                    ? ringColor
                                                                        .withValues(
                                                                          alpha:
                                                                              isDark
                                                                                  ? .24
                                                                                  : .18,
                                                                        )
                                                                    : (isDark
                                                                        ? Colors
                                                                            .white
                                                                            .withValues(
                                                                              alpha:
                                                                                  .08,
                                                                            )
                                                                        : Colors
                                                                            .black
                                                                            .withValues(
                                                                              alpha:
                                                                                  .06,
                                                                            )),
                                                            child: Container(
                                                              width:
                                                                  ringSize -
                                                                  9.0,
                                                              height:
                                                                  ringSize -
                                                                  9.0,
                                                              alignment:
                                                                  Alignment
                                                                      .center,
                                                              decoration: BoxDecoration(
                                                                shape:
                                                                    BoxShape
                                                                        .circle,
                                                                color:
                                                                    active
                                                                        ? p.accentColor
                                                                        : isToday
                                                                        ? p.accentColor
                                                                            .withValues(
                                                                              alpha:
                                                                                  .14,
                                                                            )
                                                                        : Colors
                                                                            .transparent,
                                                              ),
                                                              child: Text(
                                                                tr(
                                                                  context,
                                                                  '${day.day}',
                                                                ),
                                                                style: TextStyle(
                                                                  fontSize:
                                                                      11.5,
                                                                  fontWeight:
                                                                      active ||
                                                                              isToday
                                                                          ? FontWeight
                                                                              .w700
                                                                          : FontWeight
                                                                              .w500,
                                                                  color:
                                                                      active
                                                                          ? Colors
                                                                              .white
                                                                          : p.text,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          hasFood
                                                              ? '${foodKcal.round()}'
                                                              : '',
                                                          style: TextStyle(
                                                            fontSize: 9.0,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            color:
                                                                active
                                                                    ? p.accentColor
                                                                    : inMonth
                                                                    ? p.secondary
                                                                    : p.secondary
                                                                        .withValues(
                                                                          alpha:
                                                                              .35,
                                                                        ),
                                                            fontFeatures: const [
                                                              FontFeature.tabularFigures(),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    )
                                                    : Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Container(
                                                          width: 28,
                                                          height: 28,
                                                          alignment:
                                                              Alignment.center,
                                                          decoration: BoxDecoration(
                                                            shape:
                                                                BoxShape.circle,
                                                            color:
                                                                active
                                                                    ? p.accentColor
                                                                    : isToday
                                                                    ? p.accentColor
                                                                        .withValues(
                                                                          alpha:
                                                                              .14,
                                                                        )
                                                                    : Colors
                                                                        .transparent,
                                                          ),
                                                          child: Text(
                                                            tr(
                                                              context,
                                                              '${day.day}',
                                                            ),
                                                            style: TextStyle(
                                                              fontSize: 13.5,
                                                              fontWeight:
                                                                  active ||
                                                                          isToday
                                                                      ? FontWeight
                                                                          .w700
                                                                      : FontWeight
                                                                          .w500,
                                                              color:
                                                                  active
                                                                      ? Colors
                                                                          .white
                                                                      : inMonth
                                                                      ? p.text
                                                                      : p.secondary
                                                                          .withValues(
                                                                            alpha:
                                                                                .4,
                                                                          ),
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 1,
                                                        ),
                                                        Text(
                                                          tr(
                                                            context,
                                                            list.isEmpty
                                                                ? ''
                                                                : viewData
                                                                    .displayWeight(
                                                                      list
                                                                          .last
                                                                          .kg,
                                                                    )
                                                                    .toStringAsFixed(
                                                                      1,
                                                                    ),
                                                          ),
                                                          style: TextStyle(
                                                            fontSize: 9.5,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            color:
                                                                inMonth
                                                                    ? p.accentColor
                                                                    : p.secondary
                                                                        .withValues(
                                                                          alpha:
                                                                              .35,
                                                                        ),
                                                            fontFeatures: const [
                                                              FontFeature.tabularFigures(),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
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
            if (calorieMode)
              _calendarCalorieDayCard(
                context,
                day: selected,
                summary: selectedFoodSummary!,
                status: selectedFoodStatus,
                targetBand: calorieTarget,
                popBeforeOpenFood: true,
              )
            else
              DailyRecordsPane(
                key: ValueKey('daily-$selected-$period-${records.length}'),
                day: selected,
                period: period,
                records: records,
                unit: viewData.unit,
                maxHeight: box.maxHeight * .65,
                recordBuilder: (r) => recordCard(r, compact: true),
                measureRecord: (width) => compactRecordHeight(context, width),
                onAddWeight: onAddWeight,
                onAddFood: onAddFood,
              ),
          ],
        );
      },
    );
  }

  Widget _calStatCell(
    BuildContext context,
    String value,
    String label,
    Color color,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          maxLines: 1,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      const SizedBox(height: 1),
      Text(
        tr(context, label),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 10.5, color: paletteOf(context).secondary),
      ),
    ],
  );

  Widget _calendarCalorieDayCard(
    BuildContext context, {
    required DateTime day,
    required FoodDaySummary summary,
    required NutrientStatus? status,
    required NutrientBand? targetBand,
    bool popBeforeOpenFood = false,
  }) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kcal = summary.totalKcal;
    final hasFood = kcal != null && kcal > 0;
    final ringColor = hasFood ? foodStatusColor(status, p) : p.accentColor;
    final targetMid =
        targetBand == null ? null : (targetBand.low + targetBand.high) / 2.0;
    final ringProgress =
        !hasFood
            ? 0.0
            : (targetMid != null && targetMid > 0)
            ? (kcal / targetMid).clamp(0.12, 1.0)
            : 0.78;
    return Padding(
      key: const ValueKey('calendar-calorie-day-card'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Container(
        decoration: poiseCardDecoration(context, radius: 20),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('calendar-calorie-open-food'),
            onTap: () {
              if (popBeforeOpenFood) {
                Navigator.of(context).pop();
              }
              openFoodOnDay(day);
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  AppleRing(
                    size: 48,
                    strokeWidth: 5.2,
                    progress: ringProgress,
                    color: ringColor,
                    trackColor: ringColor.withValues(alpha: isDark ? .22 : .16),
                    child: Icon(
                      CupertinoIcons.flame_fill,
                      size: 16,
                      color: hasFood ? ringColor : p.secondary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                dateLabel(day),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: p.secondary,
                                ),
                              ),
                            ),
                            if (status != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                tr(context, status.label),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: ringColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 1),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                hasFood ? '${kcal.round()}' : '—',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.6,
                                  color: p.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'kcal',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (hasFood)
                          Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            children: [
                              if (summary.protein != null)
                                Text(
                                  tr(
                                    context,
                                    '蛋白 ${summary.protein!.round()} g',
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                              if (summary.carbs != null)
                                Text(
                                  tr(
                                    context,
                                    '碳水 ${summary.carbs!.round()} g',
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                              if (summary.fat != null)
                                Text(
                                  tr(context, '脂肪 ${summary.fat!.round()} g'),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                            ],
                          )
                        else
                          Text(
                            targetBand != null
                                ? '${tr(context, '目标')} ${targetBand.low.round()}–${targetBand.high.round()} kcal'
                                : tr(context, '当日未记饮食 · 去记一餐'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: p.secondary),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                    color: p.secondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
          if (r.note.isNotEmpty ||
              (r.extras[kWeighStateExtraKey]?.trim().isNotEmpty == true))
            Padding(
              padding: EdgeInsets.only(top: compact ? 6 : 12),
              child: Row(
                children: [
                  if (r.extras[kWeighStateExtraKey]?.trim().isNotEmpty ==
                      true) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: paletteOf(
                          context,
                        ).accentColor.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tr(context, r.extras[kWeighStateExtraKey]!.trim()),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: paletteOf(context).accentColor,
                        ),
                      ),
                    ),
                    if (r.note.isNotEmpty) const SizedBox(width: 6),
                  ],
                  if (r.note.isNotEmpty)
                    Expanded(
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
        ],
      ),
    ),
    padding: compact ? 12 : 18,
  );
  Widget valueCell(String value, String label) {
    final p = paletteOf(context);
    final translated = tr(context, value).trim();
    final match = RegExp(
      r'^([+-]?\d[\d.,]*|—)(?:\s+(.+)|(%))$',
    ).firstMatch(translated);
    final numText = match?.group(1) ?? translated;
    final unitText = (match?.group(2) ?? match?.group(3))?.trim() ?? '';
    final unitGap = unitText == '%' ? '' : ' ';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child:
              unitText.isEmpty
                  ? Text(
                    numText,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.35,
                      color: p.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                  : Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: numText,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -.35,
                            color: p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        TextSpan(
                          text: '$unitGap$unitText',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: p.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
        ),
        const SizedBox(height: 3),
        Text(
          tr(context, label),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: p.secondary, fontSize: 11),
        ),
      ],
    );
  }
  Future<void> _openMoreMetricsSheet(List<String> extras, String? chosen) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) {
        final p = paletteOf(sheet);
        final isDark = Theme.of(sheet).brightness == Brightness.dark;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(sheet, '更多身体指标'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr(sheet, '关闭'),
                      onPressed: () => Navigator.pop(sheet),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final key in extras)
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => Navigator.pop(sheet, key),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    metric == 3 && chosen == key
                                        ? p.accentColor.withValues(
                                          alpha: isDark ? .20 : .13,
                                        )
                                        : p.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color:
                                      metric == 3 && chosen == key
                                          ? p.accentColor.withValues(alpha: .45)
                                          : p.line,
                                  width: .7,
                                ),
                              ),
                              child: Text(
                                tr(
                                  sheet,
                                  key == 'BMI' ? 'BMI（文件原值）' : key,
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight:
                                      metric == 3 && chosen == key
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                  color:
                                      metric == 3 && chosen == key
                                          ? p.accentColor
                                          : p.text,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        extraMetric = picked;
        metric = 3;
      });
    }
  }

  Widget _trendUnderlineTab({
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool hasDropdown = false,
  }) {
    final p = paletteOf(context);
    return Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? p.text : p.secondary,
                        ),
                      ),
                      if (hasDropdown) ...[
                        const SizedBox(width: 2),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 11,
                          color: selected ? p.accentColor : p.secondary,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 18,
                height: 2.5,
                decoration: BoxDecoration(
                  color: selected ? p.accentColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _trendHeroSummary({
    required String label,
    required String valueText,
    required String unitText,
    required int loggedDays,
    String? badgeText,
    IconData? badgeIcon,
    Color? badgeColor,
    String? targetText,
    Color? targetDotColor,
  }) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: p.secondary),
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child:
                        unitText.isEmpty
                            ? Text(
                              valueText,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                                color: p.text,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            )
                            : Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: valueText,
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.7,
                                      color: p.text,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' $unitText',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: p.secondary,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                            ),
                  ),
                  if (badgeText != null && badgeColor != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: isDark ? .18 : .12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (badgeIcon != null) ...[
                              Icon(badgeIcon, size: 10.5, color: badgeColor),
                              const SizedBox(width: 2),
                            ],
                            Text(
                              badgeText,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: badgeColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 116),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  tr(context, '记录 $loggedDays 天'),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: p.secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (targetText != null) ...[
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (targetDotColor != null) ...[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: targetDotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        targetText,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 11,
                          color: p.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _trendRangeBar() => AppleSegments<int>(
    value: range,
    items: {
      for (final r in [7, 30, 90, 365]) r: r == 365 ? '近一年' : '近 $r 天',
    },
    onChanged: (r) => setState(() => range = r),
  );

  void _openAnnualReportSheet({
    int? initialYear,
    AnnualPosterFormat initialFormat = AnnualPosterFormat.longPoster,
  }) {
    final scheduler = widget.aiScheduler ?? const PlatformAiScheduler();
    showAnnualReportSheet(
      context: context,
      data: data,
      initialYear: initialYear,
      initialFormat: initialFormat,
      aiService: aiService,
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
      onSavePngBatch: (images) async {
        var savedCount = 0;
        var unsupported = false;
        for (final item in images) {
          final res = await scheduler.saveChartImage(item.bytes, item.fileName);
          if (res.outcome == AiScheduleOutcome.added) {
            savedCount++;
          } else if (res.outcome == AiScheduleOutcome.unsupportedPlatform) {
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
          openedShareSheet: res.outcome == AiScheduleOutcome.openedSystemUi,
          unsupportedPlatform:
              res.outcome == AiScheduleOutcome.unsupportedPlatform,
          images: images,
        );
      },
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
    final showFoodMetric = _foodEnabled || _foodData.totalEntries > 0;
    final showStepsMetric = _showActivityUi;
    final activeMetric =
        (metric == 3 && chosen == null) ||
                (metric == 4 && !showFoodMetric) ||
                (metric == 5 && !showStepsMetric)
            ? 0
            : metric;
    final isCalorieMetric = activeMetric == 4;
    final isStepsMetric = activeMetric == 5;
    final daily =
        (isCalorieMetric || isStepsMetric)
            ? const <TrendEntry>[]
            : activeMetric == 3 && chosen != null
            ? d.extraTrend(chosen, start, now)
            : d.trend(activeMetric, start, now);
    final activityStats =
        isStepsMetric
            ? summarizeActivityPeriod(
              data: _activityData,
              start: start,
              end: now,
            )
            : null;
    final activityBuckets =
        isStepsMetric
            ? buildActivityTrendBuckets(
              data: _activityData,
              start: start,
              end: now,
              rangeDays: range,
              english: english,
            )
            : const <ActivityTrendBucket>[];
    final calorieTargets =
        isCalorieMetric ? calculateNutritionTargets(data: d, now: now) : null;
    final calorieBand = calorieTargets?.calorie;
    final calorieStats =
        isCalorieMetric
            ? collectFoodSeries(
              foodData: _foodData,
              start: start,
              end: now,
              calorieTarget: calorieBand,
            )
            : null;
    final calorieBuckets =
        isCalorieMetric
            ? aggregateFoodBuckets(
              daily: calorieStats!.daily,
              start: start,
              end: now,
              rangeDays: range,
              english: english,
              calorieTarget: calorieBand,
            )
            : const <FoodBucketPoint>[];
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
    final cp = PoiseChartPalette.fromBrightness(Theme.of(context).brightness);
    void openPosterSheet() {
      final scheduler = widget.aiScheduler ?? const PlatformAiScheduler();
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
      );
    }

    void openAnnualSheet() => _openAnnualReportSheet();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        // 1. Unified Plan A header row matching Today tab.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  tr(context, '变化趋势'),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: p.text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (!_aiPinned) ...[
              _roundHeaderIcon(
                key: const ValueKey('trends-ai-btn'),
                icon: CupertinoIcons.sparkles,
                tooltip: tr(context, 'Poise AI'),
                color: p.accentColor,
                onPressed: openAiAnalysis,
              ),
              const SizedBox(width: 8),
            ],
            _roundHeaderIcon(
              key: const ValueKey('trends-compare-btn'),
              icon: CupertinoIcons.arrow_right_arrow_left,
              tooltip: tr(context, '数据对比'),
              onPressed: openComparison,
            ),
            if (data.allRecords.isNotEmpty) ...[
              const SizedBox(width: 8),
              _roundHeaderIcon(
                key: const ValueKey('trends-annual-report'),
                icon: CupertinoIcons.rosette,
                tooltip: tr(context, '年度总结'),
                onPressed: openAnnualSheet,
              ),
            ],
            if (!isCalorieMetric && !isStepsMetric && daily.isNotEmpty) ...[
              const SizedBox(width: 8),
              _roundHeaderIcon(
                key: const ValueKey('trends-export-poster'),
                icon: CupertinoIcons.photo,
                tooltip: tr(context, '导出海报'),
                color: p.accentColor,
                onPressed: openPosterSheet,
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),

        // 2. Clean underline metric tab bar (Apple / Huawei Health style).
        Column(
          children: [
            Row(
              children: [
                _trendUnderlineTab(
                  label: tr(context, '体重'),
                  selected: activeMetric == 0,
                  onTap: () => setState(() => metric = 0),
                ),
                _trendUnderlineTab(
                  label: tr(context, '体脂率'),
                  selected: activeMetric == 1,
                  onTap: () => setState(() => metric = 1),
                ),
                _trendUnderlineTab(
                  label: 'BMI',
                  selected: activeMetric == 2,
                  onTap: () => setState(() => metric = 2),
                ),
                if (showFoodMetric)
                  _trendUnderlineTab(
                    label: tr(context, '热量'),
                    selected: activeMetric == 4,
                    onTap: () => setState(() => metric = 4),
                  ),
                if (showStepsMetric)
                  _trendUnderlineTab(
                    label: tr(context, '步数'),
                    selected: activeMetric == 5,
                    onTap: () => setState(() => metric = 5),
                  ),
                if (extras.isNotEmpty)
                  _trendUnderlineTab(
                    key: const ValueKey('trends-more-metrics'),
                    label:
                        activeMetric == 3 && chosen != null
                            ? tr(context, chosen)
                            : tr(context, '更多'),
                    selected: activeMetric == 3 && chosen != null,
                    hasDropdown: true,
                    onTap: () => _openMoreMetricsSheet(extras, chosen),
                  ),
              ],
            ),
            Divider(
              height: 1,
              thickness: .6,
              color: p.line.withValues(alpha: .55),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (isStepsMetric) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _trendRangeBar(),
                const SizedBox(height: 14),
                _trendHeroSummary(
                  label: '日均步数',
                  valueText:
                      activityStats!.avgSteps == null
                          ? '—'
                          : formatSteps(activityStats.avgSteps!.round()),
                  unitText: '',
                  loggedDays: activityStats.loggedDays,
                  badgeText:
                      activityStats.goalHitPercent == null
                          ? null
                          : tr(
                            context,
                            '达标 ${activityStats.goalHitPercent}%',
                          ),
                  badgeColor: p.accentColor,
                  targetText: tr(
                    context,
                    '目标 ${formatSteps(_activityData.stepGoal)}',
                  ),
                ),
                const SizedBox(height: 10),
                if (activityStats.loggedDays == 0)
                  empty('这个区间还没有步数记录', '在「设置 → 运动与步数」开启同步或本机计步。')
                else
                  SizedBox(
                    height: 200,
                    child: ActivityStepsBarChart(
                      buckets: activityBuckets,
                      stepGoal: _activityData.stepGoal,
                      palette: cp,
                      english: english,
                      isDaily: range <= 30,
                    ),
                  ),
                if (range >= 90) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      context,
                      range <= 90
                          ? '近 90 天按周均值汇总，缺记不补零。'
                          : '近一年按月均值汇总，缺记不补零。',
                    ),
                    style: TextStyle(fontSize: 11, color: p.secondary),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr(context, '近期运动记录'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (activityStats.daily.isNotEmpty)
            Container(
              decoration: poiseCardDecoration(context, radius: 20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (
                    var i = 0;
                    i < activityStats.daily.reversed.take(15).length;
                    i++
                  ) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: p.line.withValues(alpha: .55),
                      ),
                    () {
                      final day = activityStats.daily.reversed
                          .take(15)
                          .elementAt(i);
                      return InkWell(
                        onTap: _openActivityPage,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                margin: const EdgeInsets.only(right: 8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      (day.steps ?? 0) >= _activityData.stepGoal
                                          ? p.greenAccent
                                          : p.secondary.withValues(alpha: 0.45),
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      day.date,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    if (day.workouts.isNotEmpty)
                                      Text(
                                        tr(
                                          context,
                                          '${day.workouts.length} 次锻炼',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.secondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                flex: 4,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    day.steps == null
                                        ? '—'
                                        : '${formatSteps(day.steps!)} ${tr(context, '步')}',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                CupertinoIcons.chevron_forward,
                                size: 15,
                                color: p.secondary,
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            ),
        ] else if (isCalorieMetric) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _trendRangeBar(),
                const SizedBox(height: 14),
                _trendHeroSummary(
                  label: '日均摄入',
                  valueText:
                      calorieStats!.avgKcal == null
                          ? '—'
                          : '${calorieStats.avgKcal!.round()}',
                  unitText: calorieStats.avgKcal == null ? '' : 'kcal',
                  loggedDays: calorieStats.loggedDays,
                  badgeText:
                      calorieStats.targetHitPercent != null
                          ? tr(
                            context,
                            '达标 ${calorieStats.targetHitPercent}%',
                          )
                          : calorieStats.avgProtein != null
                          ? '${tr(context, '日均蛋白')} ${calorieStats.avgProtein!.round()} g'
                          : null,
                  badgeColor: p.warmAccent,
                  targetText:
                      calorieBand == null
                          ? null
                          : tr(
                            context,
                            '目标 ${calorieBand.low.round()}–${calorieBand.high.round()}',
                          ),
                ),
                const SizedBox(height: 10),
                if (calorieStats.loggedDays == 0)
                  empty('这个区间还没有饮食记录', '在「饮食」页记餐后，这里会展示你的热量趋势。')
                else
                  SizedBox(
                    height: 200,
                    child: FoodCalorieBarChart(
                      buckets: calorieBuckets,
                      targetBand: calorieBand,
                      palette: cp,
                      english: english,
                      isDaily: range <= 30,
                    ),
                  ),
                if (range >= 90) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      context,
                      range <= 90
                          ? '近 90 天按周均值汇总，缺记不补零。'
                          : '近一年按月均值汇总，缺记不补零。',
                    ),
                    style: TextStyle(fontSize: 11, color: p.secondary),
                  ),
                ],
              ],
            ),
          ),
          if (range >= 90)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      context,
                      range >= 365 ? '年度饮食热力图' : '90 天饮食热力图',
                    ),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FoodYearHeatmap(
                    foodData: _foodData,
                    start: start,
                    end: now,
                    targetBand: calorieBand,
                    english: english,
                  ),
                ],
              ),
            ),
          _trendCalibrationCard(context),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr(context, '近期饮食记录'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (calorieStats.daily.isNotEmpty)
            Container(
              decoration: poiseCardDecoration(context, radius: 20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (
                    var i = 0;
                    i < calorieStats.daily.reversed.take(15).length;
                    i++
                  ) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: p.line.withValues(alpha: .55),
                      ),
                    () {
                      final pt = calorieStats.daily.reversed
                          .take(15)
                          .elementAt(i);
                      return InkWell(
                        onTap: () => openFoodOnDay(pt.date),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                margin: const EdgeInsets.only(right: 8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: foodStatusColor(pt.status, p),
                                ),
                              ),
                              Expanded(
                                flex: 5,
                                child: Text(
                                  dateLabel(pt.date),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                flex: 4,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    '${pt.kcal.round()} kcal',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                CupertinoIcons.chevron_forward,
                                size: 15,
                                color: p.secondary,
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            ),
        ] else ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _trendRangeBar(),
                const SizedBox(height: 14),
                _trendHeroSummary(
                  label: '最近记录',
                  valueText:
                      values.isEmpty ? '—' : values.last.toStringAsFixed(1),
                  unitText: values.isEmpty ? '' : unit,
                  loggedDays: daily.length,
                  badgeText:
                      delta == null
                          ? null
                          : '${delta.abs().toStringAsFixed(1)}${unit.isEmpty ? '' : ' $unit'}',
                  badgeIcon:
                      delta == null
                          ? null
                          : delta < 0
                          ? CupertinoIcons.arrow_down
                          : delta > 0
                          ? CupertinoIcons.arrow_up
                          : null,
                  badgeColor:
                      delta == null
                          ? null
                          : delta < 0
                          ? p.accentColor
                          : delta > 0
                          ? (Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF818CF8)
                              : const Color(0xFF6366F1))
                          : p.secondary,
                  targetText:
                      activeMetric == 0
                          ? tr(
                            context,
                            '目标 ${goal.toStringAsFixed(1)} ${d.unit}',
                          )
                          : null,
                  targetDotColor:
                      activeMetric == 0 ? const Color(0xFFF59E0B) : null,
                ),
                const SizedBox(height: 10),
                if (daily.isEmpty)
                  empty(
                    '这个区间还没有数据',
                    activeMetric == 1 ? '填写体脂率后，就能在这里看见趋势。' : '添加记录后，变化会在这里呈现。',
                  )
                else
                  SizedBox(
                    height: 196,
                    child: PoiseTrendCanvas(
                      points: daily,
                      unit: unit,
                      goalValue: activeMetric == 0 ? goal : null,
                      english: isEnglish(context),
                      palette: cp,
                    ),
                  ),
                if (activeMetric != 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      context,
                      activeMetric == 3
                          ? '按所选指标每天最后一次有效记录显示，缺测不补零。'
                          : activeMetric == 2
                          ? 'BMI 按当前身高 ${data.height.toStringAsFixed(0)} cm 计算'
                          : '体脂率仅使用已填写的数据',
                    ),
                    style: TextStyle(fontSize: 11, color: p.secondary),
                  ),
                ],
              ],
            ),
          ),
          if (showFoodMetric) _trendCalibrationCard(context),
          Text(
            tr(context, '测量记录'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              context,
              data.keepSamples.isNotEmpty
                  ? 'Keep 日期记录不含测量时间；同日有精确时间的记录优先，缺测不补零。'
                  : '趋势取每天最后一次测量，缺测不补零。',
            ),
            style: TextStyle(fontSize: 11.5, color: paletteOf(context).secondary),
          ),
          const SizedBox(height: 10),
          if (daily.isNotEmpty)
            Container(
              decoration: poiseCardDecoration(context, radius: 20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < daily.reversed.take(15).length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: p.line.withValues(alpha: .55),
                      ),
                    () {
                      final r = daily.reversed.take(15).elementAt(i);
                      return InkWell(
                        onTap:
                            saving || r.record == null
                                ? null
                                : () => openRecordDetail(r.record!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: Text(
                                  tr(context, dateLabel(r.time)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                flex: 4,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    tr(
                                      context,
                                      '${r.value.toStringAsFixed(1)} $unit',
                                    ),
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: tr(
                                  context,
                                  r.record?.keepKey != null
                                      ? 'Keep 记录'
                                      : r.record?.healthKey != null
                                      ? '系统记录'
                                      : '查看详情',
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints.tightFor(
                                  width: 28,
                                  height: 28,
                                ),
                                padding: EdgeInsets.zero,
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
                                  size: 15,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            ),
        ],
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
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: poiseCardDecoration(context, radius: 20),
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
                    child: Divider(
                      height: 1,
                      thickness: .6,
                      color: paletteOf(context).line.withValues(alpha: .6),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
  Widget settingsPage() {
    final p = paletteOf(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            tr(context, '个人设置'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: p.text,
            ),
          ),
        ),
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
          key: const ValueKey('settings-activity-tile'),
          contentPadding: EdgeInsets.zero,
          leading: settingIcon(
            Icons.directions_walk_rounded,
            const Color(0xFF00A870),
          ),
          title: Text(tr(context, '运动与步数')),
          subtitle: Text(
            () {
              final todaySteps =
                  _activityData.day(dateLabel(dayOf(DateTime.now()))).steps;
              if (todaySteps != null && todaySteps > 0) {
                return '${tr(context, '今日')} ${formatSteps(todaySteps)} ${tr(context, '步')} · ${tr(context, 'Health Connect · HealthKit · 本机计步')}';
              }
              return tr(context, 'Health Connect · HealthKit · 本机计步');
            }(),
          ),
          trailing: Icon(
            CupertinoIcons.chevron_forward,
            size: 15,
            color: paletteOf(context).secondary,
          ),
          onTap: saving ? null : _openActivityPage,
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
            final targets = calculateNutritionTargets(data: viewData);
            final profileParts = [
              '${viewData.height.toStringAsFixed(0)} cm',
              '${viewData.displayWeight(viewData.goal).toStringAsFixed(1)} ${viewData.unit}',
              if (viewData.isMale != null)
                tr(context, viewData.isMale! ? '男' : '女'),
              if (age != null) tr(context, '$age 岁'),
              if (viewData.bodyMode != null)
                tr(context, viewData.bodyMode!.label),
            ];
            final targetLine =
                targets == null
                    ? null
                    : '${targets.calorie.low.round()}–${targets.calorie.high.round()} kcal · ${tr(context, '蛋白')} ${targets.protein.low.round()}–${targets.protein.high.round()} g';
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: settingIcon(CupertinoIcons.person, Color(0xFF8B78BA)),
              title: Text(tr(context, '身高与目标体重')),
              subtitle:
                  targetLine == null
                      ? Text(profileParts.join(' · '))
                      : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(profileParts.join(' · ')),
                          const SizedBox(height: 2),
                          Text(
                            targetLine,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: paletteOf(context).accentColor,
                            ),
                          ),
                        ],
                      ),
              trailing: Icon(
                CupertinoIcons.chevron_forward,
                size: 15,
                color: paletteOf(context).secondary,
              ),
              onTap: saving ? null : settings,
            );
          },
        ),
        SwitchListTile(
          key: const ValueKey('settings-food-enable-switch'),
          contentPadding: EdgeInsets.zero,
          secondary: settingIcon(
            Icons.restaurant_outlined,
            paletteOf(context).accentColor,
          ),
          title: Text(tr(context, '启用饮食记录')),
          subtitle: Text(tr(context, '在底部导航显示「饮食」，支持 AI 记餐与热量校准')),
          value: _foodEnabled,
          onChanged: _setFoodEnabled,
        ),
        if (!isEnglish(context))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, '使用斤显示')),
            value: data.jin,
            onChanged: saving ? null : (v) => save(data.copyWith(jin: v)),
          ),
      ]),
      settingGroup('Poise AI', [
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
          title: Text(tr(context, '底栏显示 AI 入口')),
          subtitle: Text(tr(context, '在底部导航固定 AI 标签，并隐藏悬浮球')),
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
                'Poise AI 为可选功能，仅在你发送提问时向你配置的 AI 接口发送汇总后的身体数据；API Key 按服务商加密保存在本机，对话记录与 Key 均不进入 JSON 备份。',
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
        if (!kIsWeb)
          ListTile(
            key: const ValueKey('settings-check-update-tile'),
            leading: settingIcon(
              CupertinoIcons.arrow_down_circle_fill,
              const Color(0xFF00B578),
            ),
            title: Row(
              children: [
                Flexible(child: Text(tr(context, '检查更新'))),
                if (_availableUpdate != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              _checkingUpdate
                  ? tr(context, '正在检查更新…')
                  : _availableUpdate != null
                  ? tr(context, '发现新版本 v${_availableUpdate!.version}')
                  : tr(context, '当前版本 v$_appVersion'),
            ),
            trailing:
                _checkingUpdate
                    ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Icon(
                      CupertinoIcons.chevron_forward,
                      size: 15,
                      color: paletteOf(context).secondary,
                    ),
            onTap:
                _checkingUpdate
                    ? null
                    : () => _checkForAppUpdate(manual: true),
          ),
      ]),
      Padding(
        padding: EdgeInsets.all(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: kIsWeb ? null : () => _checkForAppUpdate(manual: true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
            child: Text(
              tr(context, 'Poise $_appVersion · 身体记录'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: paletteOf(context).secondary,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ),
    ],
  );
  }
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
                            scheduler: widget.aiScheduler,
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
    WeighState? selectedWeighState = WeighStateInfo.fromLabel(
      existing?.extras[kWeighStateExtraKey],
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
                              extras: {
                                ...(existing?.extras ?? {}),
                                if (selectedWeighState != null)
                                  kWeighStateExtraKey:
                                      selectedWeighState!.label,
                              }..removeWhere(
                                (k, _) =>
                                    k == kWeighStateExtraKey &&
                                    selectedWeighState == null,
                              ),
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
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                tr(context, '称重状态（选填）'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final state in WeighState.values)
                                    ChoiceChip(
                                      key: ValueKey(
                                        'editor-weigh-state-${state.name}',
                                      ),
                                      label: Text(tr(context, state.label)),
                                      selected: selectedWeighState == state,
                                      visualDensity: VisualDensity.compact,
                                      onSelected:
                                          (on) => refresh(
                                            () =>
                                                selectedWeighState =
                                                    on ? state : null,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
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
    BodyGoalMode? selectedBodyMode = view.bodyMode;
    ActivityLevel? selectedActivity = view.activityLevel;
    SpecialCondition selectedCondition = view.specialCondition;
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
                              bodyMode: selectedBodyMode,
                              clearBodyMode: selectedBodyMode == null,
                              activityLevel: selectedActivity,
                              clearActivityLevel: selectedActivity == null,
                              specialCondition: selectedCondition,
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
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '目标模式'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final m in BodyGoalMode.values)
                                  ChoiceChip(
                                    key: ValueKey('profile-mode-${m.name}'),
                                    label: Text(tr(context, m.label)),
                                    selected: selectedBodyMode == m,
                                    visualDensity: VisualDensity.compact,
                                    onSelected:
                                        (on) => setSheetState(
                                          () =>
                                              selectedBodyMode = on ? m : null,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '活动等级'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final lv in ActivityLevel.values)
                                  ChoiceChip(
                                    key: ValueKey(
                                      'profile-activity-${lv.name}',
                                    ),
                                    label: Text(tr(context, lv.shortLabel)),
                                    selected: selectedActivity == lv,
                                    visualDensity: VisualDensity.compact,
                                    onSelected:
                                        (on) => setSheetState(
                                          () =>
                                              selectedActivity = on ? lv : null,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(context, '特殊情况'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final cond in SpecialCondition.values)
                                  ChoiceChip(
                                    key: ValueKey(
                                      'profile-condition-${cond.name}',
                                    ),
                                    label: Text(tr(context, cond.shortLabel)),
                                    selected: selectedCondition == cond,
                                    visualDensity: VisualDensity.compact,
                                    onSelected:
                                        (_) => setSheetState(
                                          () => selectedCondition = cond,
                                        ),
                                  ),
                              ],
                            ),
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
                          hintText: tr(context, '粘贴 Poise JSON 备份'),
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

  Widget _trendCalibrationCard(BuildContext context) {
    final p = paletteOf(context);
    final cal = calculateTrendCalibration(
      data: viewData,
      foodData: _foodData,
    );
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.gauge, size: 17, color: p.accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(context, '热量趋势校准'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (cal.ready && cal.adjustment != null)
                Text(
                  '${cal.adjustment! >= 0 ? '+' : ''}${cal.adjustment} kcal',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.accentColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!cal.ready)
            Text(
              tr(context, cal.message),
              style: TextStyle(fontSize: 12, color: p.secondary),
            )
          else ...[
            Builder(
              builder: (context) {
                Widget calCell(String numText, String unitText, String label) =>
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                numText,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.3,
                                  color: p.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (unitText.isNotEmpty) ...[
                                const SizedBox(width: 2),
                                Text(
                                  tr(context, unitText),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: p.secondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          tr(context, label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.secondary),
                        ),
                      ],
                    );

                return Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: calCell(
                          '${cal.weeklyKg! >= 0 ? '+' : ''}${viewData.displayWeight(cal.weeklyKg!).toStringAsFixed(2)}',
                          viewData.unit,
                          '周均变化',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: calCell(
                          cal.averageIntake == null
                              ? '—'
                              : '${cal.averageIntake}',
                          cal.averageIntake == null ? '' : 'kcal',
                          '平均摄入',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: calCell(
                          cal.inferredExpenditure == null
                              ? '—'
                              : '${cal.inferredExpenditure}',
                          cal.inferredExpenditure == null ? '' : 'kcal',
                          '推算消耗',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              tr(context, cal.message),
              style: TextStyle(fontSize: 11, height: 1.4, color: p.secondary),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> demo() async {
    if (!await confirm('载入演示数据？', '将生成近 45 天的虚构记录，仅用于体验界面，不代表你的身体数据。')) return;
    await save(buildDemoBodyData(data));
    if (_foodData.totalEntries == 0) {
      await _saveFoodData(buildDemoFoodData());
    }
  }
}
