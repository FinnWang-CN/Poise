import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'model.dart';
import 'nutrition_core.dart';

const defaultGeminiModel = 'gemini-4-hydrogen';
const defaultGeminiBaseUrl = 'https://generativelanguage.googleapis.com';
const presetGeminiModels = [
  'gemini-4-hydrogen',
  'gemini-4-carbon',
  'gemini-4-neon',
];
const _deprecatedGeminiModels = {
  'gemini-2.5-flash',
  'gemini-2.5-pro',
  'gemini-2.5-flash-lite',
};
const _deprecatedDeepSeekModels = {
  'deepseek-chat',
  'deepseek-reasoner',
};

enum AiProtocol { gemini, openAiCompatible }

enum AiProvider { gemini, openai, deepseek, qwen, customOpenAi }

class AiProviderMeta {
  final AiProvider provider;
  final String label;
  final AiProtocol protocol;
  final String defaultBaseUrl;
  final String defaultModel;
  final List<String> presetModels;
  final String keyHint;

  const AiProviderMeta({
    required this.provider,
    required this.label,
    required this.protocol,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.presetModels,
    required this.keyHint,
  });
}

const aiProviders = <AiProviderMeta>[
  AiProviderMeta(
    provider: AiProvider.gemini,
    label: 'Gemini',
    protocol: AiProtocol.gemini,
    defaultBaseUrl: defaultGeminiBaseUrl,
    defaultModel: defaultGeminiModel,
    presetModels: presetGeminiModels,
    keyHint: 'AQ... / AIza...',
  ),
  AiProviderMeta(
    provider: AiProvider.openai,
    label: 'OpenAI (GPT)',
    protocol: AiProtocol.openAiCompatible,
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-5.4',
    presetModels: ['gpt-5.4', 'gpt-5.2', 'gpt-6.1-sol', 'gpt-6.3-astra'],
    keyHint: 'sk-...',
  ),
  AiProviderMeta(
    provider: AiProvider.deepseek,
    label: 'DeepSeek',
    protocol: AiProtocol.openAiCompatible,
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-flash',
    presetModels: ['deepseek-flash', 'deepseek-v4-pro'],
    keyHint: 'sk-...',
  ),
  AiProviderMeta(
    provider: AiProvider.qwen,
    label: '通义千问',
    protocol: AiProtocol.openAiCompatible,
    defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    presetModels: ['qwen-plus', 'qwen-max', 'qwen-flash'],
    keyHint: 'sk-...',
  ),
  AiProviderMeta(
    provider: AiProvider.customOpenAi,
    label: '自定义 (OpenAI 兼容)',
    protocol: AiProtocol.openAiCompatible,
    defaultBaseUrl: '',
    defaultModel: '',
    presetModels: [],
    keyHint: 'sk-...',
  ),
];

AiProviderMeta aiProviderMeta(AiProvider provider) => aiProviders.firstWhere(
  (m) => m.provider == provider,
  orElse: () => aiProviders.first,
);

class AiException implements Exception {
  final String message;
  const AiException(this.message);
  @override
  String toString() => message;
}

abstract class AiKeyVault {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class SecureAiKeyVault implements AiKeyVault {
  static const key = 'poise.ai.gemini_api_key.v1';
  final FlutterSecureStorage storage;
  const SecureAiKeyVault({
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    ),
  });

  @override
  Future<String?> read() async {
    try {
      return await storage.read(key: key);
    } catch (_) {
      throw const AiException('设备安全存储不可用，请检查系统后重试。');
    }
  }

  @override
  Future<void> write(String value) async {
    try {
      await storage.write(key: key, value: value);
    } catch (_) {
      throw const AiException('设备安全存储不可用，请检查系统后重试。');
    }
  }

  @override
  Future<void> delete() async {
    try {
      await storage.delete(key: key);
    } catch (_) {
      throw const AiException('设备安全存储不可用，请检查系统后重试。');
    }
  }
}

String normalizeAiBaseUrl(String raw, {required AiProvider provider}) {
  var text = raw.trim();
  if (text.isEmpty) {
    text = aiProviderMeta(provider).defaultBaseUrl;
  }
  if (text.isEmpty) {
    throw const AiException('请填写自定义接口地址（以 https:// 开头）。');
  }
  while (text.endsWith('/')) {
    text = text.substring(0, text.length - 1);
  }
  final uri = Uri.tryParse(text);
  final validScheme =
      uri != null &&
      (uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              (uri.host == 'localhost' || uri.host == '127.0.0.1')));
  if (uri == null ||
      !validScheme ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    throw const AiException('接口地址格式无效，请使用 https:// 开头的地址。');
  }
  return text;
}

String normalizeGeminiBaseUrl(String raw) =>
    normalizeAiBaseUrl(raw, provider: AiProvider.gemini);

String normalizeAiModel(String raw) {
  var text = raw.trim();
  if (text.startsWith('models/')) {
    text = text.substring('models/'.length);
  }
  if (text.isEmpty ||
      text.contains('..') ||
      text.startsWith('/') ||
      text.endsWith('/') ||
      !RegExp(r'^[a-zA-Z0-9._:/-]{1,120}$').hasMatch(text)) {
    throw const AiException('模型名称格式无效。');
  }
  return text;
}

String normalizeGeminiModel(String raw) => normalizeAiModel(raw);

String maskApiKey(String key) {
  final trimmed = key.trim();
  if (trimmed.length < 8) return '••••';
  return '${trimmed.substring(0, 4)}••••${trimmed.substring(trimmed.length - 4)}';
}

class AiConfig {
  final AiProvider provider;
  final String model;
  final String baseUrl;
  final String profileNote;

  const AiConfig({
    this.provider = AiProvider.gemini,
    this.model = defaultGeminiModel,
    this.baseUrl = defaultGeminiBaseUrl,
    this.profileNote = '',
  });

  AiProviderMeta get meta => aiProviderMeta(provider);

  String get effectiveBaseUrl =>
      baseUrl.trim().isNotEmpty ? baseUrl.trim() : meta.defaultBaseUrl;

  AiConfig copyWith({
    AiProvider? provider,
    String? model,
    String? baseUrl,
    String? profileNote,
  }) => AiConfig(
    provider: provider ?? this.provider,
    model: model ?? this.model,
    baseUrl: baseUrl ?? this.baseUrl,
    profileNote: profileNote ?? this.profileNote,
  );

  Map<String, dynamic> toJson() => {
    'provider': provider.name,
    'model': model,
    'baseUrl': baseUrl,
    'profileNote': profileNote,
  };

  factory AiConfig.fromJson(Map<String, dynamic> j) {
    final providerName = j['provider'];
    final provider =
        providerName is String
            ? AiProvider.values.firstWhere(
              (p) => p.name == providerName,
              orElse: () => AiProvider.gemini,
            )
            : AiProvider.gemini;
    final meta = aiProviderMeta(provider);

    var model = meta.defaultModel;
    final rawModel = j['model'];
    if (rawModel is String) {
      try {
        final normalized = normalizeAiModel(rawModel);
        model =
            (provider == AiProvider.gemini &&
                        _deprecatedGeminiModels.contains(normalized)) ||
                    (provider == AiProvider.deepseek &&
                        _deprecatedDeepSeekModels.contains(normalized))
                ? meta.defaultModel
                : normalized;
      } catch (_) {}
    }

    var baseUrl = meta.defaultBaseUrl;
    final rawBaseUrl = j['baseUrl'];
    if (rawBaseUrl is String) {
      try {
        baseUrl = normalizeAiBaseUrl(rawBaseUrl, provider: provider);
      } catch (_) {}
    }

    final rawNote = j['profileNote'];
    final note = rawNote is String ? rawNote.trim() : '';
    return AiConfig(
      provider: provider,
      model: model,
      baseUrl: baseUrl,
      profileNote: note.length > 300 ? note.substring(0, 300) : note,
    );
  }
}

typedef AiImageAttachment = ({String base64, String mimeType});

class AiChatMessage {
  final String id;
  final String role; // 'user' | 'model'
  final String text;
  final DateTime createdAt;
  final int rangeDays;
  final String model;
  final String providerName;
  final bool isError;
  final bool hasImage;
  final int imageCount;
  final Map<String, String> actionStatuses;

  const AiChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    required this.rangeDays,
    required this.model,
    this.providerName = '',
    this.isError = false,
    this.hasImage = false,
    this.imageCount = 0,
    this.actionStatuses = const {},
  });

  AiChatMessage copyWith({
    String? text,
    String? model,
    String? providerName,
    bool? isError,
    bool? hasImage,
    int? imageCount,
    Map<String, String>? actionStatuses,
  }) => AiChatMessage(
    id: id,
    role: role,
    text: text ?? this.text,
    createdAt: createdAt,
    rangeDays: rangeDays,
    model: model ?? this.model,
    providerName: providerName ?? this.providerName,
    isError: isError ?? this.isError,
    hasImage: hasImage ?? this.hasImage,
    imageCount: imageCount ?? this.imageCount,
    actionStatuses: actionStatuses ?? this.actionStatuses,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role,
    'text': text,
    'createdAt': createdAt.toIso8601String(),
    'rangeDays': rangeDays,
    'model': model,
    if (providerName.isNotEmpty) 'providerName': providerName,
    if (isError) 'isError': true,
    if (hasImage) 'hasImage': true,
    if (imageCount > 1) 'imageCount': imageCount,
    if (actionStatuses.isNotEmpty) 'actionStatuses': actionStatuses,
  };

  factory AiChatMessage.fromJson(Map<String, dynamic> j) {
    final rawStatuses = j['actionStatuses'];
    final statuses = <String, String>{};
    if (rawStatuses is Map) {
      for (final entry in rawStatuses.entries) {
        final k = entry.key.toString();
        final v = entry.value?.toString() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          statuses[k] = v;
        }
      }
    }
    final rawCount = (j['imageCount'] as num?)?.toInt() ?? 0;
    final hasImg = j['hasImage'] == true || rawCount > 0;
    return AiChatMessage(
      id: j['id'] as String? ?? '${DateTime.now().microsecondsSinceEpoch}',
      role: j['role'] == 'user' ? 'user' : 'model',
      text: j['text'] as String? ?? '',
      createdAt: DateTime.parse(j['createdAt'] as String).toLocal(),
      rangeDays: (j['rangeDays'] as num?)?.toInt() ?? 30,
      model: j['model'] as String? ?? defaultGeminiModel,
      providerName: j['providerName'] as String? ?? '',
      isError: j['isError'] as bool? ?? false,
      hasImage: hasImg,
      imageCount: rawCount > 0 ? rawCount : (hasImg ? 1 : 0),
      actionStatuses: statuses,
    );
  }
}

class AiBodyReport {
  final DateTime generatedAt;
  final int rangeDays;
  final String model;
  final String summary;
  final List<String> trendInsights;
  final List<String> dietSuggestions;
  final List<String> exerciseSuggestions;
  final List<String> focusWatchouts;
  final String disclaimer;

  const AiBodyReport({
    required this.generatedAt,
    required this.rangeDays,
    required this.model,
    required this.summary,
    required this.trendInsights,
    required this.dietSuggestions,
    required this.exerciseSuggestions,
    required this.focusWatchouts,
    required this.disclaimer,
  });

  Map<String, dynamic> toJson() => {
    'generatedAt': generatedAt.toIso8601String(),
    'rangeDays': rangeDays,
    'model': model,
    'summary': summary,
    'trendInsights': trendInsights,
    'dietSuggestions': dietSuggestions,
    'exerciseSuggestions': exerciseSuggestions,
    'focusWatchouts': focusWatchouts,
    'disclaimer': disclaimer,
  };

  factory AiBodyReport.fromJson(Map<String, dynamic> j) => AiBodyReport(
    generatedAt: DateTime.parse(j['generatedAt'] as String).toLocal(),
    rangeDays: (j['rangeDays'] as num?)?.toInt() ?? 30,
    model: j['model'] as String? ?? defaultGeminiModel,
    summary: j['summary'] as String? ?? '',
    trendInsights: _stringList(j['trendInsights']),
    dietSuggestions: _stringList(j['dietSuggestions']),
    exerciseSuggestions: _stringList(j['exerciseSuggestions']),
    focusWatchouts: _stringList(j['focusWatchouts']),
    disclaimer: j['disclaimer'] as String? ?? '',
  );

  factory AiBodyReport.fromModelText(
    String text, {
    required int rangeDays,
    required String model,
    required DateTime now,
  }) {
    final cleaned = _stripCodeFence(text.trim());
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) {
        final summary = (decoded['summary'] as String? ?? '').trim();
        final trendInsights = _stringList(decoded['trendInsights']);
        final dietSuggestions = _stringList(decoded['dietSuggestions']);
        final exerciseSuggestions = _stringList(decoded['exerciseSuggestions']);
        final focusWatchouts = _stringList(decoded['focusWatchouts']);
        final disclaimer = (decoded['disclaimer'] as String? ?? '').trim();
        if (summary.isNotEmpty ||
            trendInsights.isNotEmpty ||
            dietSuggestions.isNotEmpty ||
            exerciseSuggestions.isNotEmpty ||
            focusWatchouts.isNotEmpty) {
          return AiBodyReport(
            generatedAt: now,
            rangeDays: rangeDays,
            model: model,
            summary: summary,
            trendInsights: trendInsights,
            dietSuggestions: dietSuggestions,
            exerciseSuggestions: exerciseSuggestions,
            focusWatchouts: focusWatchouts,
            disclaimer: disclaimer,
          );
        }
      }
    } catch (_) {}
    return AiBodyReport(
      generatedAt: now,
      rangeDays: rangeDays,
      model: model,
      summary: text.trim(),
      trendInsights: const [],
      dietSuggestions: const [],
      exerciseSuggestions: const [],
      focusWatchouts: const [],
      disclaimer: '',
    );
  }

  String toPlainText({required bool english}) {
    final b = StringBuffer();
    b.writeln(
      english
          ? 'Poise AI Body Analysis ($model · Last $rangeDays days)'
          : 'Poise AI 身体分析（$model · 近 $rangeDays 天）',
    );
    b.writeln(dateLabel(generatedAt));
    void section(String title, List<String> items) {
      if (items.isEmpty) return;
      b.writeln();
      b.writeln(title);
      for (final item in items) {
        b.writeln('- $item');
      }
    }

    if (summary.trim().isNotEmpty) {
      b.writeln();
      b.writeln(english ? 'Summary' : '综合评估');
      b.writeln(summary.trim());
    }
    section(english ? 'Trend Insights' : '趋势洞察', trendInsights);
    section(english ? 'Nutrition Suggestions' : '饮食建议', dietSuggestions);
    section(
      english ? 'Exercise & Recovery' : '运动与作息建议',
      exerciseSuggestions,
    );
    section(english ? 'What to Watch' : '近期关注点', focusWatchouts);
    if (disclaimer.trim().isNotEmpty) {
      b.writeln();
      b.writeln(disclaimer.trim());
    }
    return b.toString().trim();
  }
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value
      .whereType<String>()
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

String _stripCodeFence(String text) {
  final match = RegExp(
    r'^```(?:json)?\s*([\s\S]*?)\s*```$',
    caseSensitive: false,
  ).firstMatch(text);
  return match != null ? match.group(1)!.trim() : text;
}

class AiConfigStore {
  static const configKey = 'poise.ai.config.v1';
  static const reportKey = 'poise.ai.last_report.v1';
  static const chatHistoryKey = 'poise.ai.chat_history.v1';
  static const pinnedTabKey = 'poise.ai.pinned_tab.v1';
  static const maxChatHistory = 50;

  Future<bool> loadPinnedTab() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(pinnedTabKey) ?? false;
  }

  Future<void> savePinnedTab(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(pinnedTabKey, value);
  }

  Future<AiConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(configKey);
    if (raw == null || raw.isEmpty) return const AiConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AiConfig.fromJson(decoded);
      }
    } catch (_) {}
    return const AiConfig();
  }

  Future<void> saveConfig(AiConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final ok = await prefs.setString(configKey, jsonEncode(config.toJson()));
    if (!ok) throw const AiException('保存 AI 设置失败，请重试。');
  }

  Future<AiBodyReport?> loadLastReport() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(reportKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AiBodyReport.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveLastReport(AiBodyReport report) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(reportKey, jsonEncode(report.toJson()));
  }

  Future<void> clearLastReport() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(reportKey);
  }

  Future<List<AiChatMessage>> loadChatHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(chatHistoryKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = <AiChatMessage>[];
        for (final entry in decoded) {
          if (entry is Map<String, dynamic>) {
            try {
              items.add(AiChatMessage.fromJson(entry));
            } catch (_) {}
          }
        }
        return items.length > maxChatHistory
            ? items.sublist(items.length - maxChatHistory)
            : items;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveChatHistory(List<AiChatMessage> messages) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed =
        messages.length > maxChatHistory
            ? messages.sublist(messages.length - maxChatHistory)
            : messages;
    await prefs.setString(
      chatHistoryKey,
      jsonEncode(trimmed.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> clearChatHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(chatHistoryKey);
  }
}

class AiPromptPayload {
  final String systemInstruction;
  final String userPrompt;
  final int dayCount;
  final int extraMetricCount;
  final bool hasBodyFat;

  const AiPromptPayload({
    required this.systemInstruction,
    required this.userPrompt,
    required this.dayCount,
    required this.extraMetricCount,
    required this.hasBodyFat,
  });
}

({
  String summaryText,
  int dayCount,
  int extraMetricCount,
  bool hasBodyFat,
}) _buildBodySummary({
  required BodyData data,
  required int rangeDays,
  required String profileNote,
  required DateTime anchor,
  FoodData? foodData,
  bool english = false,
}) {
  final viewData = data.forLanguage(english: english);
  final start = DateTime(
    anchor.year,
    anchor.month,
    anchor.day - (rangeDays - 1),
  );
  final weightTrend = viewData.trend(0, start, anchor);
  final fatTrend = viewData.trend(1, start, anchor);
  final bmiTrend = viewData.trend(2, start, anchor);
  final dailyRecords = viewData.daily(start, anchor);
  final unitLabel = viewData.jin ? 'jin (0.5 kg)' : 'kg';

  final extraLines = <String>[];
  for (final key in viewData.extraMetricKeys) {
    if (extraLines.length >= 12) break;
    final series = viewData.extraTrend(key, start, anchor);
    if (series.isEmpty) continue;
    final unit = viewData.extraUnit(key);
    final suffix = unit.isEmpty ? '' : ' $unit';
    final latest = series.last.value.toStringAsFixed(1);
    if (series.length > 1) {
      final diff = series.last.value - series.first.value;
      final sign = diff > 0 ? '+' : '';
      extraLines.add(
        '- $key: latest $latest$suffix (range change $sign${diff.toStringAsFixed(1)}$suffix, ${series.length} days)',
      );
    } else {
      extraLines.add('- $key: $latest$suffix');
    }
  }

  final sampled = _downsampleMeasurements(dailyRecords, 60);
  final recordLines = <String>[];
  for (final r in sampled) {
    final w = viewData.displayWeight(r.kg).toStringAsFixed(2);
    final bmi = r.bmi(viewData.height).toStringAsFixed(1);
    final parts = <String>[
      '${dateLabel(r.time)}: weight $w ${viewData.jin ? 'jin' : 'kg'} (${r.kg.toStringAsFixed(2)} kg)',
      if (r.fat != null) 'body_fat ${r.fat!.toStringAsFixed(1)}%',
      'BMI $bmi',
      if (r.extras[kWeighStateExtraKey]?.trim().isNotEmpty == true)
        'state: ${r.extras[kWeighStateExtraKey]!.trim()}',
    ];
    final cleanNote = r.note.trim();
    if (cleanNote.isNotEmpty && !cleanNote.contains('演示数据')) {
      final truncated =
          cleanNote.length > 60 ? '${cleanNote.substring(0, 60)}...' : cleanNote;
      parts.add('note: "$truncated"');
    }
    recordLines.add('- ${parts.join(', ')}');
  }

  final stats = StringBuffer();
  stats.writeln(
    'Analysis window: ${dateLabel(start)} to ${dateLabel(anchor)} ($rangeDays days)',
  );
  stats.writeln('Display unit: $unitLabel');
  stats.writeln('Height: ${viewData.height.toStringAsFixed(0)} cm');
  stats.writeln(
    'Goal weight: ${viewData.displayWeight(viewData.goal).toStringAsFixed(1)} ${viewData.jin ? 'jin' : 'kg'} (${viewData.goal.toStringAsFixed(1)} kg)',
  );
  if (viewData.bodyMode != null) {
    stats.writeln('Goal mode: ${viewData.bodyMode!.name} (${viewData.bodyMode!.label})');
  }
  if (viewData.activityLevel != null) {
    stats.writeln(
      'Activity level: ${viewData.activityLevel!.name} (factor ${viewData.activityLevel!.factor})',
    );
  }
  if (viewData.specialCondition != SpecialCondition.none) {
    stats.writeln(
      'Special condition: ${viewData.specialCondition.name} (${viewData.specialCondition.label})',
    );
  }
  final targets = calculateNutritionTargets(data: viewData, now: anchor);
  if (targets != null) {
    stats.writeln(
      'Estimated BMR: ${targets.bmrKcal} kcal/day, TDEE: ${targets.tdeeKcal} kcal/day',
    );
    stats.writeln(
      'Daily nutrition targets: ${targets.calorie.low.round()}-${targets.calorie.high.round()} kcal, '
      'protein ${targets.protein.low.round()}-${targets.protein.high.round()} g, '
      'carbs ${targets.carbs.low.round()}-${targets.carbs.high.round()} g, '
      'fat ${targets.fat.low.round()}-${targets.fat.high.round()} g',
    );
    if (targets.restrictions.isNotEmpty) {
      stats.writeln(
        'Safety restriction: ${targets.restrictions.join(' ')}',
      );
    }
  }

  final trimmedProfile = profileNote.trim();
  if (trimmedProfile.isNotEmpty) {
    final clipped =
        trimmedProfile.length > 300
            ? trimmedProfile.substring(0, 300)
            : trimmedProfile;
    stats.writeln('User profile context: $clipped');
  }

  if (weightTrend.isNotEmpty) {
    final values = weightTrend.map((e) => e.value).toList();
    final first = values.first;
    final latest = values.last;
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final avgVal = values.reduce((a, b) => a + b) / values.length;
    final delta = latest - first;
    final goalDisplay = viewData.displayWeight(viewData.goal);
    final gapToGoal = latest - goalDisplay;
    final unit = viewData.jin ? 'jin' : 'kg';
    final spanDays = math.max(
      1,
      dayOf(weightTrend.last.time)
          .difference(dayOf(weightTrend.first.time))
          .inDays,
    );
    final weeklyRate = delta / spanDays * 7;

    stats.writeln(
      'Weight summary (${weightTrend.length} recorded days): '
      'start ${first.toStringAsFixed(2)} $unit, '
      'latest ${latest.toStringAsFixed(2)} $unit, '
      'change ${delta > 0 ? '+' : ''}${delta.toStringAsFixed(2)} $unit '
      '(${weeklyRate > 0 ? '+' : ''}${weeklyRate.toStringAsFixed(2)} $unit/week), '
      'min ${minVal.toStringAsFixed(2)} $unit, '
      'max ${maxVal.toStringAsFixed(2)} $unit, '
      'avg ${avgVal.toStringAsFixed(2)} $unit, '
      'gap to goal ${gapToGoal > 0 ? '+' : ''}${gapToGoal.toStringAsFixed(2)} $unit.',
    );
  } else {
    stats.writeln('Weight summary: no entries recorded in this window.');
  }

  if (fatTrend.isNotEmpty) {
    final firstFat = fatTrend.first.value;
    final latestFat = fatTrend.last.value;
    final deltaFat = latestFat - firstFat;
    stats.writeln(
      'Body fat summary (${fatTrend.length} recorded days): '
      'start ${firstFat.toStringAsFixed(1)}%, '
      'latest ${latestFat.toStringAsFixed(1)}%, '
      'change ${deltaFat > 0 ? '+' : ''}${deltaFat.toStringAsFixed(1)} percentage points.',
    );
  }

  if (bmiTrend.isNotEmpty) {
    stats.writeln(
      'Latest BMI (computed from current height): ${bmiTrend.last.value.toStringAsFixed(1)}.',
    );
  }

  if (extraLines.isNotEmpty) {
    stats.writeln();
    stats.writeln('Additional imported body composition metrics:');
    for (final line in extraLines) {
      stats.writeln(line);
    }
  }

  if (foodData != null) {
    final foodStart = DateTime(anchor.year, anchor.month, anchor.day - 13);
    final intakeValues = <double>[];
    final proteinValues = <double>[];
    for (
      var d = foodStart;
      !d.isAfter(anchor);
      d = d.add(const Duration(days: 1))
    ) {
      final s = foodData.summaryForDate(dateLabel(d));
      if (s.totalKcal != null && s.totalKcal! > 0) {
        intakeValues.add(s.totalKcal!);
      }
      if (s.protein != null && s.protein! > 0) {
        proteinValues.add(s.protein!);
      }
    }
    if (intakeValues.isNotEmpty) {
      final avgKcal =
          (intakeValues.reduce((a, b) => a + b) / intakeValues.length).round();
      final avgPro =
          proteinValues.isEmpty
              ? null
              : (proteinValues.reduce((a, b) => a + b) / proteinValues.length)
                  .round();
      stats.writeln();
      stats.writeln(
        'Recent 14-day food log (${intakeValues.length} logged days): '
        'avg intake $avgKcal kcal/day'
        '${avgPro == null ? '' : ', avg protein $avgPro g/day'}.',
      );
    }
    final cal = calculateTrendCalibration(
      data: viewData,
      foodData: foodData,
      referenceDate: anchor,
    );
    if (cal.ready && cal.inferredExpenditure != null) {
      stats.writeln(
        'Adaptive TDEE calibration (${cal.spanDays}-day span, ${cal.days} weigh-ins, ${cal.intakeDays} food days): '
        'weekly change ${cal.weeklyKg! > 0 ? '+' : ''}${cal.weeklyKg} kg/wk, '
        'inferred TDEE ${cal.inferredExpenditure} kcal/day'
        '${cal.adjustment == null ? '' : ' (adjustment ${cal.adjustment! > 0 ? '+' : ''}${cal.adjustment} kcal vs formula)'}.',
      );
    }
  }

  if (recordLines.isNotEmpty) {
    stats.writeln();
    stats.writeln(
      'Daily measurements (${recordLines.length} of ${dailyRecords.length} days shown, chronological):',
    );
    for (final line in recordLines) {
      stats.writeln(line);
    }
  }

  return (
    summaryText: stats.toString().trim(),
    dayCount: dailyRecords.length,
    extraMetricCount: extraLines.length,
    hasBodyFat: fatTrend.isNotEmpty,
  );
}

AiPromptPayload buildBodyAnalysisPrompt({
  required BodyData data,
  required int rangeDays,
  required bool english,
  FoodData? foodData,
  String profileNote = '',
  DateTime? now,
}) {
  final anchor = dayOf(now ?? DateTime.now());
  final viewData = data.forLanguage(english: english);
  final summary = _buildBodySummary(
    data: viewData,
    rangeDays: rangeDays,
    profileNote: profileNote,
    anchor: anchor,
    foodData: foodData,
    english: english,
  );

  final langName = english ? 'English' : 'Simplified Chinese';
  final systemInstruction = '''
You are a calm, objective, evidence-informed personal wellness and body-composition analyst inside the Poise body journal app.
Analyze ONLY the provided measurements, trend metrics, and optional user context. Do not invent missing measurements or medical history. Do not diagnose medical conditions.
Respond in $langName.
Return strictly valid JSON with exactly these keys:
{
  "summary": "2-4 sentence holistic assessment grounded in the user's actual numbers and goal progress",
  "trendInsights": ["2-4 concrete observations about trend direction, volatility, body fat vs weight/BMI, or imported composition metrics"],
  "dietSuggestions": ["2-4 practical, sustainable nutrition habits tailored to the observed trend and goal"],
  "exerciseSuggestions": ["2-4 actionable exercise, NEAT, or sleep/recovery suggestions"],
  "focusWatchouts": ["1-3 things to monitor (e.g., weigh-in consistency, rate of change, missing body fat data, hydration/plateau signals)"],
  "disclaimer": "1 concise sentence reminding that AI insights are for personal wellness tracking only and not medical advice"
}
Use the user's display unit (${viewData.jin ? '斤' : 'kg'}) when referencing weights.''';

  return AiPromptPayload(
    systemInstruction: systemInstruction.trim(),
    userPrompt: summary.summaryText,
    dayCount: summary.dayCount,
    extraMetricCount: summary.extraMetricCount,
    hasBodyFat: summary.hasBodyFat,
  );
}

AiPromptPayload buildBodyChatContext({
  required BodyData data,
  required int rangeDays,
  required bool english,
  FoodData? foodData,
  String profileNote = '',
  DateTime? now,
}) {
  final anchor = dayOf(now ?? DateTime.now());
  final viewData = data.forLanguage(english: english);
  final summary = _buildBodySummary(
    data: viewData,
    rangeDays: rangeDays,
    profileNote: profileNote,
    anchor: anchor,
    foodData: foodData,
    english: english,
  );
  final langName = english ? 'English' : 'Simplified Chinese';
  final unit = viewData.jin ? '斤' : 'kg';
  const weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final todayIso = dateLabel(anchor);
  final todayWeekday = weekdayNames[(anchor.weekday - 1).clamp(0, 6)];
  final extraKeys = viewData.extraMetricKeys.take(10);
  final extraKeysNote =
      extraKeys.isEmpty
          ? 'none'
          : extraKeys.join(', ');
  final systemInstruction = '''
You are the personal body-composition and wellness assistant inside the Poise body journal app.
Current local date: $todayIso ($todayWeekday, ISO weekday ${anchor.weekday} where 1=Mon..7=Sun).
Available imported extra metrics in this account: $extraKeysNote.
Engage in helpful, calm, objective multi-turn conversation grounded strictly in the user's provided body measurements, trends, and optional context.
- Respond in $langName.
- Reference weights in the user's display unit ($unit) and cite real numbers/dates from the provided snapshot when relevant.
- Never invent missing measurements or medical history, and never diagnose medical conditions.
- Format responses cleanly using concise Markdown (short ### headings, **bold** key numbers, and `- ` bullet lists; avoid giant tables or ASCII/Unicode text bar charts).
- End or integrate naturally without repeating lengthy disclaimers on every turn, while remaining conservative for health safety.

Visual Charts (Rendered directly by Poise from real local records):
- Poise renders native high-resolution interactive charts directly inside the chat bubble (and lets the user save them as PNG images) whenever you include a ```poise-charts fenced block. NEVER claim you cannot generate charts or trend graphs!
- Include ONE fenced block tagged ```poise-charts when the user asks for a chart, trend graph, monthly comparison, or visual curve of their body data. Do NOT draw ASCII bar charts when a real chart applies.
- Inside ```poise-charts, output strict JSON matching:
  {"charts":[{"type":"line","title":"...","metric":"weight","rangeDays":$rangeDays,"showGoal":true}]}
  Supported fields:
  - "type": "line" (single trend curve), "dual_line" (compare two metrics, e.g. weight + fat), "monthly_bar" (monthly averages bar chart, ideal for 90-365 days), or "annual_summary" (full collector's annual review long poster with heatmap, habits & milestones — use whenever the user asks for an annual summary / year-in-review / 年度总结 / 长海报).
  - "metric": "weight", "fat", "bmi", or an exact name from the available extra metrics above.
  - "secondaryMetric": optional second metric for "dual_line" (e.g. "fat").
  - "rangeDays": integer days (e.g. 30, 90, 365) or 0 for all recorded history; optional "startDate"/"endDate" as YYYY-MM-DD.
  - "year": optional integer year (e.g. ${anchor.year}) for "annual_summary".
  - "reflection": optional concise 2-sentence warm annual reflection for "annual_summary".
  - "showGoal": boolean (default true for weight). Max 3 charts per response.

System Calendar & Alarm Actions:
- The Poise app can add system calendar events and system alarms ONLY AFTER the user reviews and clicks Confirm on interactive cards generated from your response.
- Include ONE fenced code block tagged ```poise-actions at the very end of your response ONLY when:
  1) the user asks to add/set a calendar event, schedule, reminder, or alarm; OR
  2) you propose a concrete time-based workout schedule or sleep/weigh-in routine that the user may want to add to their calendar or clock.
- Do NOT include ```poise-actions for general weight analysis, diet tips, or Q&A without scheduling.
- Never claim you have already added the events or alarms; briefly let the user know they can review and confirm the schedule/alarm cards below.
- Inside ```poise-actions, output strict JSON matching:
  {"actions":[{"type":"calendar_event","title":"...","date":"YYYY-MM-DD","time":"HH:mm","durationMinutes":40,"repeatDays":[1,3,5],"repeatWeeks":1,"reminderMinutes":15,"note":"..."},{"type":"alarm","title":"...","time":"07:00","repeatDays":[1,2,3,4,5,6,7]}]}
  Rules: max 10 items; "type" is "calendar_event" or "alarm"; "time" is 24-hour "HH:mm"; "date" is YYYY-MM-DD on or after $todayIso (required for one-time calendar events, optional for recurring); "repeatDays" uses ISO integers 1=Mon..7=Sun (empty or omitted for one-time); omit "repeatWeeks" for ongoing weekly schedules or set to 1 for next-week-only plans.

Meal Logging Actions (poise-food):
- Whenever the user shares food/drink/nutrition-label photo(s) OR asks to log/record a meal, read any visible calorie/nutrition labels directly (e.g. cup stickers or packaging; set "confidence":"high" when directly labeled) and include ONE fenced code block tagged ```poise-food at the end of your response:
  {"date":"$todayIso","meal":"breakfast","items":[{"name":"...","amount":1,"unit":"杯","kcal":40,"protein":null,"carbs":null,"fat":null,"fiber":null,"sodium":null,"potassium":null,"calcium":null,"vitC":null,"confidence":"high","note":"..."}],"notes":"..."}
  Rules:
  - "meal" is one of "breakfast", "lunch", "dinner", or "snack" (default to the user's request or appropriate meal).
  - Multiple photos are attached in order (Image 1, Image 2, ...). Always interpret them together with the user's text description:
    * BEFORE / AFTER COMPARISON (e.g. Image 1 is the meal before eating and Image 2 shows leftovers after eating): do NOT double-count them as two separate meals! Identify the full dish from the "before" image, compare what remains in the "after" image, estimate the ACTUAL consumed fraction, report kcal and macros for the CONSUMED portion ONLY, set "confidence":"medium" or "low", and clearly note the estimated eaten/leftover ratio in "note" and "notes".
    * Dish + nutrition label: prefer exact label values for the consumed amount.
    * Multiple angles of the same dish: do NOT double-count. Different dishes in separate photos: combine them cleanly.
  - Maximum 8 items. Do NOT include cups, wrappers, or table objects.
  - All numeric nutrition values are TOTALS for the specified/consumed amount (not per 100g).
  - Unknown nutrients MUST be null (NEVER guess micronutrients as 0).
  - Never claim the meal is already saved; briefly let the user know they can review and confirm the meal card below.''';

  return AiPromptPayload(
    systemInstruction: systemInstruction.trim(),
    userPrompt: summary.summaryText,
    dayCount: summary.dayCount,
    extraMetricCount: summary.extraMetricCount,
    hasBodyFat: summary.hasBodyFat,
  );
}

List<Measurement> _downsampleMeasurements(
  List<Measurement> records,
  int maxCount,
) {
  if (records.length <= maxCount) return records;
  final result = <Measurement>[];
  final lastIdx = records.length - 1;
  for (var i = 0; i < maxCount; i++) {
    final idx = (i * lastIdx / (maxCount - 1)).round();
    if (result.isEmpty || result.last.id != records[idx].id) {
      result.add(records[idx]);
    }
  }
  if (result.last.id != records.last.id) {
    result[result.length - 1] = records.last;
  }
  return result;
}

class GeminiBodyService {
  final http.Client _client;
  final bool _ownsClient;
  final AiKeyVault vault;
  final AiConfigStore configStore;

  GeminiBodyService({
    http.Client? client,
    AiKeyVault? vault,
    AiConfigStore? configStore,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       vault = vault ?? const SecureAiKeyVault(),
       configStore = configStore ?? AiConfigStore();

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<Map<AiProvider, String>> loadAllApiKeys() async {
    final raw = (await vault.read())?.trim();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['keys'] is Map) {
        final rawKeys = decoded['keys'] as Map;
        final result = <AiProvider, String>{};
        for (final entry in rawKeys.entries) {
          final provider = AiProvider.values.where(
            (p) => p.name == entry.key.toString(),
          );
          if (provider.isEmpty) continue;
          final val = entry.value?.toString().trim() ?? '';
          if (val.isNotEmpty) {
            result[provider.first] = val;
          }
        }
        return result;
      }
    } catch (_) {}
    // Backward compatibility: legacy single-key Gemini string.
    return {AiProvider.gemini: raw};
  }

  Future<void> _writeAllApiKeys(Map<AiProvider, String> keys) async {
    final cleaned = <String, String>{};
    for (final entry in keys.entries) {
      final v = entry.value.trim();
      if (v.isNotEmpty) cleaned[entry.key.name] = v;
    }
    if (cleaned.isEmpty) {
      await vault.delete();
      return;
    }
    await vault.write(jsonEncode({'v': 2, 'keys': cleaned}));
  }

  Future<String?> loadApiKey({AiProvider provider = AiProvider.gemini}) async {
    final all = await loadAllApiKeys();
    final value = all[provider]?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> saveApiKey(
    String apiKey, {
    AiProvider provider = AiProvider.gemini,
  }) async {
    final all = await loadAllApiKeys();
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      all.remove(provider);
    } else {
      all[provider] = trimmed;
    }
    await _writeAllApiKeys(all);
  }

  Future<void> clearApiKey({AiProvider provider = AiProvider.gemini}) async {
    final all = await loadAllApiKeys();
    all.remove(provider);
    await _writeAllApiKeys(all);
  }

  Future<AiConfig> loadConfig() => configStore.loadConfig();

  Future<void> saveConfig(AiConfig config) => configStore.saveConfig(config);

  Future<bool> loadPinnedTab() => configStore.loadPinnedTab();

  Future<void> savePinnedTab(bool value) => configStore.savePinnedTab(value);

  Future<AiBodyReport?> loadLastReport() => configStore.loadLastReport();

  Future<void> clearLastReport() => configStore.clearLastReport();

  Future<List<AiChatMessage>> loadChatHistory() => configStore.loadChatHistory();

  Future<void> saveChatHistory(List<AiChatMessage> messages) =>
      configStore.saveChatHistory(messages);

  Future<void> clearChatHistory() => configStore.clearChatHistory();

  Future<String> testConnection({
    required String apiKey,
    required AiConfig config,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const AiException('请先配置 AI 模型与 API Key。');
    }
    final baseUrl = normalizeAiBaseUrl(
      config.baseUrl,
      provider: config.provider,
    );
    final model = normalizeAiModel(config.model);

    if (config.meta.protocol == AiProtocol.gemini) {
      final uri = Uri.parse('$baseUrl/v1beta/models/$model');
      late final http.Response res;
      try {
        res = await _client
            .get(uri, headers: {'x-goog-api-key': key})
            .timeout(const Duration(seconds: 15));
      } on AiException {
        rethrow;
      } on SocketException {
        throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
      } on TimeoutException {
        throw const AiException('连接 AI 服务超时，请检查网络后重试。');
      } on http.ClientException {
        throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
      }

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw _mapHttpError(
          res.statusCode,
          res.body,
          providerLabel: config.meta.label,
        );
      }

      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final displayName = decoded['displayName'] as String?;
          final name = decoded['name'] as String?;
          if (displayName != null && displayName.trim().isNotEmpty) {
            return displayName.trim();
          }
          if (name != null && name.trim().isNotEmpty) {
            return name.trim();
          }
        }
      } catch (_) {}
      return model;
    }

    // OpenAI-compatible: first try GET /models (free), fallback to minimal chat completion if unsupported.
    final modelsUri = Uri.parse('$baseUrl/models');
    late final http.Response modelsRes;
    try {
      modelsRes = await _client
          .get(modelsUri, headers: {'Authorization': 'Bearer $key'})
          .timeout(const Duration(seconds: 15));
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('连接 AI 服务超时，请检查网络后重试。');
    } on http.ClientException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    }

    if (modelsRes.statusCode >= 200 && modelsRes.statusCode < 300) {
      return model;
    }
    if (modelsRes.statusCode != 404 && modelsRes.statusCode != 405) {
      throw _mapHttpError(
        modelsRes.statusCode,
        modelsRes.body,
        providerLabel: config.meta.label,
      );
    }

    final chatUri = Uri.parse('$baseUrl/chat/completions');
    late final http.Response chatRes;
    try {
      chatRes = await _client
          .post(
            chatUri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $key',
            },
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'user', 'content': 'hi'},
              ],
              'max_tokens': 5,
              'stream': false,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('连接 AI 服务超时，请检查网络后重试。');
    } on http.ClientException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    }

    if (chatRes.statusCode < 200 || chatRes.statusCode >= 300) {
      throw _mapHttpError(
        chatRes.statusCode,
        chatRes.body,
        providerLabel: config.meta.label,
      );
    }
    return model;
  }

  Stream<String> sendChatMessageStream({
    required BodyData data,
    required int rangeDays,
    required bool english,
    required List<AiChatMessage> history,
    required String userMessage,
    FoodData? foodData,
    List<AiImageAttachment>? images,
    String? imageBase64,
    String? imageMimeType,
    String? apiKeyOverride,
    AiConfig? configOverride,
    DateTime? now,
  }) async* {
    final trimmedMessage = userMessage.trim();
    final attachedImages = <AiImageAttachment>[
      if (images != null)
        for (final img in images)
          if (img.base64.isNotEmpty)
            (
              base64: img.base64,
              mimeType:
                  img.mimeType.trim().isEmpty
                      ? 'image/jpeg'
                      : img.mimeType.trim(),
            ),
      if ((images == null || images.isEmpty) &&
          imageBase64 != null &&
          imageBase64.isNotEmpty)
        (
          base64: imageBase64,
          mimeType:
              (imageMimeType == null || imageMimeType.trim().isEmpty)
                  ? 'image/jpeg'
                  : imageMimeType.trim(),
        ),
    ].take(kMaxMealPhotos).toList();
    final hasImage = attachedImages.isNotEmpty;
    if (trimmedMessage.isEmpty && !hasImage) {
      throw const AiException('请输入想问的问题。');
    }
    final effectiveMessage =
        trimmedMessage.isEmpty
            ? (attachedImages.length > 1
                ? (english
                    ? 'Please examine these ${attachedImages.length} photos in order, identify the food (avoid double-counting; if they show before/after eating, estimate only the consumed portion), and estimate calories and nutrition for meal logging.'
                    : '请按顺序结合这 ${attachedImages.length} 张照片识别食物（避免重复计算；若是吃前吃后对比请按实际摄入估算），估算营养成分以便记餐。')
                : (english
                    ? 'Please identify the food in this photo and estimate calories and nutrition for meal logging.'
                    : '请识别照片里的食物或饮品（如有标签请直接读取热量），估算营养成分以便记餐。'))
            : trimmedMessage;
    final config = configOverride ?? await loadConfig();
    final key =
        (apiKeyOverride ?? await loadApiKey(provider: config.provider))
            ?.trim() ??
        '';
    if (key.isEmpty) {
      throw const AiException('请先配置 AI 模型与 API Key。');
    }
    final baseUrl = normalizeAiBaseUrl(
      config.baseUrl,
      provider: config.provider,
    );
    final model = normalizeAiModel(config.model);
    final contextPayload = buildBodyChatContext(
      data: data,
      rangeDays: rangeDays,
      english: english,
      foodData: foodData,
      profileNote: config.profileNote,
      now: now,
    );

    final validHistory =
        history
            .where((m) => !m.isError && m.text.trim().isNotEmpty)
            .toList();
    final recentHistory =
        validHistory.length > 16
            ? validHistory.sublist(validHistory.length - 16)
            : validHistory;

    final systemPromptWithData =
        '${contextPayload.systemInstruction}\n\nUser body data snapshot:\n${contextPayload.userPrompt}';

    late final Uri uri;
    late final Map<String, String> headers;
    late final String requestBody;

    if (config.meta.protocol == AiProtocol.gemini) {
      uri = Uri.parse(
        '$baseUrl/v1beta/models/$model:streamGenerateContent?alt=sse',
      );
      headers = {
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'x-goog-api-key': key,
      };
      requestBody = jsonEncode({
        'systemInstruction': {
          'parts': [
            {'text': systemPromptWithData},
          ],
        },
        'contents': [
          for (final m in recentHistory)
            {
              'role': m.role == 'user' ? 'user' : 'model',
              'parts': [
                {'text': m.text},
              ],
            },
          {
            'role': 'user',
            'parts': [
              {'text': effectiveMessage},
              for (final img in attachedImages)
                {
                  'inlineData': {'mimeType': img.mimeType, 'data': img.base64},
                },
            ],
          },
        ],
        'generationConfig': {'temperature': 0.5},
      });
    } else {
      uri = Uri.parse('$baseUrl/chat/completions');
      headers = {
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'Authorization': 'Bearer $key',
      };
      requestBody = jsonEncode({
        'model': model,
        'stream': true,
        'temperature': 0.5,
        'messages': [
          {'role': 'system', 'content': systemPromptWithData},
          for (final m in recentHistory)
            {
              'role': m.role == 'user' ? 'user' : 'assistant',
              'content': m.text,
            },
          {
            'role': 'user',
            'content':
                hasImage
                    ? <Map<String, dynamic>>[
                      {'type': 'text', 'text': effectiveMessage},
                      for (final img in attachedImages)
                        {
                          'type': 'image_url',
                          'image_url': {
                            'url': 'data:${img.mimeType};base64,${img.base64}',
                          },
                        },
                    ]
                    : effectiveMessage,
          },
        ],
      });
    }

    final req = http.Request('POST', uri)
      ..headers.addAll(headers)
      ..body = requestBody;

    late final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(const Duration(seconds: 45));
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('请求 AI 服务超时，请稍后重试。');
    } on http.ClientException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    }

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw _mapHttpError(
        streamed.statusCode,
        errBody,
        providerLabel: config.meta.label,
      );
    }

    var emittedAny = false;
    final rawFallback = StringBuffer();
    try {
      await for (final line in streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (rawFallback.length < 200000) {
          rawFallback.writeln(line);
        }
        final trimmedLine = line.trim();
        if (trimmedLine.isEmpty || trimmedLine.startsWith(':')) continue;
        if (!trimmedLine.startsWith('data:')) continue;
        final payload = trimmedLine.substring('data:'.length).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;

        final chunk =
            config.meta.protocol == AiProtocol.gemini
                ? _extractGeminiText(payload)
                : _extractOpenAiDeltaText(payload);
        if (chunk.isNotEmpty) {
          emittedAny = true;
          yield chunk;
        }
      }
    } on TimeoutException {
      if (!emittedAny) {
        throw const AiException('请求 AI 服务超时，请稍后重试。');
      }
    } on SocketException {
      if (!emittedAny) {
        throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
      }
    } on http.ClientException {
      if (!emittedAny) {
        throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
      }
    }

    if (!emittedAny) {
      final raw = rawFallback.toString().trim();
      final fallback =
          config.meta.protocol == AiProtocol.gemini
              ? _extractGeminiText(raw)
              : _extractOpenAiFullText(raw);
      if (fallback.isNotEmpty) {
        yield fallback;
        return;
      }
      throw const AiException('AI 未返回有效内容，请稍后重试。');
    }
  }

  Future<AiFoodDraft> estimateFoodDraft({
    required MealType meal,
    required String description,
    required bool english,
    List<AiImageAttachment>? images,
    String? imageBase64,
    String? imageMimeType,
    String? apiKeyOverride,
    AiConfig? configOverride,
  }) async {
    final trimmed = description.trim();
    final attachedImages = <AiImageAttachment>[
      if (images != null)
        for (final img in images)
          if (img.base64.isNotEmpty)
            (
              base64: img.base64,
              mimeType:
                  img.mimeType.trim().isEmpty
                      ? 'image/jpeg'
                      : img.mimeType.trim(),
            ),
      if ((images == null || images.isEmpty) &&
          imageBase64 != null &&
          imageBase64.isNotEmpty)
        (
          base64: imageBase64,
          mimeType:
              (imageMimeType == null || imageMimeType.trim().isEmpty)
                  ? 'image/jpeg'
                  : imageMimeType.trim(),
        ),
    ].take(kMaxMealPhotos).toList();
    final hasImage = attachedImages.isNotEmpty;
    if (trimmed.isEmpty && !hasImage) {
      throw const AiException('请输入餐食描述或选择一张食物照片。');
    }
    final config = configOverride ?? await loadConfig();
    final key =
        (apiKeyOverride ?? await loadApiKey(provider: config.provider))
            ?.trim() ??
        '';
    if (key.isEmpty) {
      throw const AiException('请先配置 AI 模型与 API Key。');
    }
    final baseUrl = normalizeAiBaseUrl(
      config.baseUrl,
      provider: config.provider,
    );
    final model = normalizeAiModel(config.model);
    final langName = english ? 'English' : 'Simplified Chinese';
    final systemInstruction = '''
You are a conservative nutrition logging assistant inside the Poise body journal app.
Estimate the user's meal (${meal.name}) from the text description and/or photo(s).
Rules:
1. Return STRICTLY valid JSON (no markdown commentary) with exactly two keys:
   {"items":[{"name":"...","amount":1,"unit":"碗","kcal":450,"protein":22,"carbs":55,"fat":14,"fiber":null,"sodium":null,"potassium":null,"calcium":null,"vitC":null,"confidence":"medium","note":""}],"notes":"..."}
2. Maximum 8 food items. Do NOT include plates, wrappers, or table objects.
3. All numeric nutrition values are TOTALS for the specified/consumed amount (not per 100g).
4. Multiple photos are attached in order (Image 1, Image 2, ...). Interpret them together with the user's description:
   - BEFORE / AFTER COMPARISON (e.g. Image 1 is the meal before eating and Image 2 is leftovers after eating): do NOT double-count them as two meals. Identify the full dish from the "before" photo, compare the remaining portion in the "after" photo, estimate the ACTUAL consumed fraction, return calories and macros for the CONSUMED portion ONLY, set confidence to "low" or "medium", and clearly state the estimated eaten/leftover ratio in note/notes.
   - Dish + nutrition label: prefer exact label values for the consumed amount.
   - Different dishes across photos: combine them. Multiple angles of the same dish: avoid double-counting.
5. If a nutrient cannot be reliably inferred from common food data or a visible label, output null. NEVER guess micronutrients as 0.
6. Photos cannot be weighed. Use conservative estimates when no scale reference is given, set confidence to "low" or "medium", and note that portions should be checked before saving.
7. Respond with food names, units, and notes in $langName.
8. Output is for everyday food tracking only, not medical diagnosis.''';
    final userPrompt =
        trimmed.isEmpty
            ? (attachedImages.length > 1
                ? 'Please examine these ${attachedImages.length} photos in order and estimate the actual food consumed (avoid double-counting; if before/after eating, subtract leftovers).'
                : 'Please identify and estimate the food items in this photo.')
            : trimmed;

    late final http.Response res;
    try {
      if (config.meta.protocol == AiProtocol.gemini) {
        final uri = Uri.parse('$baseUrl/v1beta/models/$model:generateContent');
        final parts = <Map<String, dynamic>>[
          {'text': userPrompt},
          for (final img in attachedImages)
            {
              'inlineData': {'mimeType': img.mimeType, 'data': img.base64},
            },
        ];
        res = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': key,
              },
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': systemInstruction.trim()},
                  ],
                },
                'contents': [
                  {'role': 'user', 'parts': parts},
                ],
                'generationConfig': {
                  'temperature': 0.2,
                  'responseMimeType': 'application/json',
                },
              }),
            )
            .timeout(const Duration(seconds: 45));
      } else {
        final uri = Uri.parse('$baseUrl/chat/completions');
        final content =
            hasImage
                ? <Map<String, dynamic>>[
                  {'type': 'text', 'text': userPrompt},
                  for (final img in attachedImages)
                    {
                      'type': 'image_url',
                      'image_url': {
                        'url': 'data:${img.mimeType};base64,${img.base64}',
                      },
                    },
                ]
                : userPrompt;
        res = await _client
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $key',
              },
              body: jsonEncode({
                'model': model,
                'temperature': 0.2,
                'stream': false,
                'messages': [
                  {'role': 'system', 'content': systemInstruction.trim()},
                  {'role': 'user', 'content': content},
                ],
              }),
            )
            .timeout(const Duration(seconds: 45));
      }
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('请求 AI 服务超时，请稍后重试。');
    } on http.ClientException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _mapHttpError(
        res.statusCode,
        res.body,
        providerLabel: config.meta.label,
      );
    }

    final text =
        (config.meta.protocol == AiProtocol.gemini
                ? _extractGeminiText(res.body)
                : _extractOpenAiFullText(res.body))
            .trim();
    if (text.isEmpty) {
      throw const AiException('AI 未返回有效内容，请稍后重试。');
    }
    try {
      return AiFoodDraft.fromModelText(text, meal: meal);
    } catch (_) {
      throw const AiException('未能解析 AI 返回的餐食草稿，请换更清晰的描述重试。');
    }
  }

  Future<AiBodyReport> analyze({
    required BodyData data,
    required int rangeDays,
    required bool english,
    FoodData? foodData,
    String? apiKeyOverride,
    AiConfig? configOverride,
    DateTime? now,
  }) async {
    if (data.allRecords.isEmpty) {
      throw const AiException('至少需要一条体重记录才能进行 AI 分析。');
    }
    final config = configOverride ?? await loadConfig();
    final key =
        (apiKeyOverride ?? await loadApiKey(provider: config.provider))
            ?.trim() ??
        '';
    if (key.isEmpty) {
      throw const AiException('请先配置 AI 模型与 API Key。');
    }
    final baseUrl = normalizeAiBaseUrl(
      config.baseUrl,
      provider: config.provider,
    );
    final model = normalizeAiModel(config.model);
    final payload = buildBodyAnalysisPrompt(
      data: data,
      rangeDays: rangeDays,
      english: english,
      foodData: foodData,
      profileNote: config.profileNote,
      now: now,
    );
    if (payload.dayCount == 0) {
      throw const AiException('当前时间区间内没有记录，请切换更长时间范围。');
    }

    final uri = Uri.parse('$baseUrl/v1beta/models/$model:generateContent');
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': payload.systemInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': payload.userPrompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.4,
        'responseMimeType': 'application/json',
      },
    });

    late final http.Response res;
    try {
      res = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': key,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 45));
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('请求 AI 服务超时，请稍后重试。');
    } on http.ClientException {
      throw const AiException('连接 AI 服务失败，请检查网络或配置自定义接口地址。');
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _mapHttpError(
        res.statusCode,
        res.body,
        providerLabel: config.meta.label,
      );
    }

    final text = _extractGeminiText(res.body).trim();
    if (text.isEmpty) {
      throw const AiException('AI 未返回有效内容，请稍后重试。');
    }

    final report = AiBodyReport.fromModelText(
      text,
      rangeDays: rangeDays,
      model: model,
      now: now ?? DateTime.now(),
    );
    await configStore.saveLastReport(report);
    return report;
  }

  String _extractGeminiText(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return '';
      final candidates = decoded['candidates'];
      if (candidates is! List || candidates.isEmpty) return '';
      final first = candidates.first;
      if (first is! Map<String, dynamic>) return '';
      final content = first['content'];
      if (content is! Map<String, dynamic>) return '';
      final parts = content['parts'];
      if (parts is! List) return '';
      final buffer = StringBuffer();
      for (final part in parts) {
        if (part is! Map<String, dynamic>) continue;
        if (part['thought'] == true) continue;
        final text = part['text'];
        if (text is String && text.isNotEmpty) {
          buffer.write(text);
        }
      }
      return buffer.toString();
    } catch (_) {
      return '';
    }
  }

  String _extractOpenAiDeltaText(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return '';
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return '';
      final first = choices.first;
      if (first is! Map<String, dynamic>) return '';
      final delta = first['delta'];
      if (delta is Map<String, dynamic>) {
        final content = delta['content'];
        if (content is String && content.isNotEmpty) {
          return content;
        }
      }
      final message = first['message'];
      if (message is Map<String, dynamic>) {
        final content = message['content'];
        if (content is String && content.isNotEmpty) {
          return content;
        }
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  String _extractOpenAiFullText(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return '';
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return '';
      final first = choices.first;
      if (first is! Map<String, dynamic>) return '';
      final message = first['message'];
      if (message is Map<String, dynamic>) {
        final content = message['content'];
        if (content is String) return content.trim();
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  AiException _mapHttpError(
    int statusCode,
    String body, {
    String providerLabel = 'AI',
  }) {
    String? apiMessage;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic>) {
          final msg = err['message'];
          if (msg is String && msg.trim().isNotEmpty) {
            apiMessage = msg.trim();
          }
        } else if (err is String && err.trim().isNotEmpty) {
          apiMessage = err.trim();
        } else {
          final msg = decoded['message'];
          if (msg is String && msg.trim().isNotEmpty) {
            apiMessage = msg.trim();
          }
        }
      }
    } catch (_) {}

    String withDetail(String base) {
      if (apiMessage == null || apiMessage.length > 160) return base;
      return '$base（$apiMessage）';
    }

    if (statusCode == 400 || statusCode == 401 || statusCode == 403) {
      return AiException(withDetail('API Key 无效或无权限，请检查后重试。'));
    }
    if (statusCode == 404) {
      return AiException(withDetail('所选模型不可用，请检查模型名称是否正确。'));
    }
    if (statusCode == 429) {
      return AiException(withDetail('请求过于频繁或 API 额度不足，请稍后重试。'));
    }
    if (statusCode >= 500) {
      return const AiException('AI 服务暂时繁忙，请稍后重试。');
    }
    if (apiMessage != null && apiMessage.length <= 120) {
      return AiException('请求失败（HTTP $statusCode）：$apiMessage');
    }
    return AiException('请求失败（HTTP $statusCode），请稍后重试。');
  }
}
