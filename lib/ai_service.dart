import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'model.dart';

const defaultGeminiModel = 'gemini-4-hydrogen';
const defaultGeminiBaseUrl = 'https://generativelanguage.googleapis.com';
const presetGeminiModels = [
  'gemini-4-hydrogen',
  'gemini-4-carbon',
  'gemini-4-neon',
];
const _deprecatedPresetModels = {
  'gemini-2.5-flash',
  'gemini-2.5-pro',
  'gemini-2.5-flash-lite',
};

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

String normalizeGeminiBaseUrl(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return defaultGeminiBaseUrl;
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

String normalizeGeminiModel(String raw) {
  var text = raw.trim();
  if (text.startsWith('models/')) {
    text = text.substring('models/'.length);
  }
  if (!RegExp(r'^[a-zA-Z0-9._-]{1,100}$').hasMatch(text)) {
    throw const AiException('模型名称格式无效。');
  }
  return text;
}

String maskApiKey(String key) {
  final trimmed = key.trim();
  if (trimmed.length < 8) return '••••';
  return '${trimmed.substring(0, 4)}••••${trimmed.substring(trimmed.length - 4)}';
}

class AiConfig {
  final String model;
  final String baseUrl;
  final String profileNote;

  const AiConfig({
    this.model = defaultGeminiModel,
    this.baseUrl = defaultGeminiBaseUrl,
    this.profileNote = '',
  });

  AiConfig copyWith({String? model, String? baseUrl, String? profileNote}) =>
      AiConfig(
        model: model ?? this.model,
        baseUrl: baseUrl ?? this.baseUrl,
        profileNote: profileNote ?? this.profileNote,
      );

  Map<String, dynamic> toJson() => {
    'model': model,
    'baseUrl': baseUrl,
    'profileNote': profileNote,
  };

  factory AiConfig.fromJson(Map<String, dynamic> j) {
    var model = defaultGeminiModel;
    final rawModel = j['model'];
    if (rawModel is String) {
      try {
        final normalized = normalizeGeminiModel(rawModel);
        model =
            _deprecatedPresetModels.contains(normalized)
                ? defaultGeminiModel
                : normalized;
      } catch (_) {}
    }
    var baseUrl = defaultGeminiBaseUrl;
    final rawBaseUrl = j['baseUrl'];
    if (rawBaseUrl is String) {
      try {
        baseUrl = normalizeGeminiBaseUrl(rawBaseUrl);
      } catch (_) {}
    }
    final rawNote = j['profileNote'];
    final note = rawNote is String ? rawNote.trim() : '';
    return AiConfig(
      model: model,
      baseUrl: baseUrl,
      profileNote: note.length > 300 ? note.substring(0, 300) : note,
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
    } catch (_) {
      // Fall back to plain text summary below.
    }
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
          : '轻衡 AI 身体分析（$model · 近 $rangeDays 天）',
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

AiPromptPayload buildBodyAnalysisPrompt({
  required BodyData data,
  required int rangeDays,
  required bool english,
  String profileNote = '',
  DateTime? now,
}) {
  final anchor = dayOf(now ?? DateTime.now());
  final start = DateTime(
    anchor.year,
    anchor.month,
    anchor.day - (rangeDays - 1),
  );
  final weightTrend = data.trend(0, start, anchor);
  final fatTrend = data.trend(1, start, anchor);
  final bmiTrend = data.trend(2, start, anchor);
  final dailyRecords = data.daily(start, anchor);
  final unitLabel = data.jin ? 'jin (0.5 kg)' : 'kg';

  final extraLines = <String>[];
  for (final key in data.extraMetricKeys) {
    if (extraLines.length >= 12) break;
    final series = data.extraTrend(key, start, anchor);
    if (series.isEmpty) continue;
    final unit = data.extraUnit(key);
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
    final w = data.displayWeight(r.kg).toStringAsFixed(2);
    final bmi = r.bmi(data.height).toStringAsFixed(1);
    final parts = <String>[
      '${dateLabel(r.time)}: weight $w ${data.jin ? 'jin' : 'kg'} (${r.kg.toStringAsFixed(2)} kg)',
      if (r.fat != null) 'body_fat ${r.fat!.toStringAsFixed(1)}%',
      'BMI $bmi',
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
  stats.writeln('Analysis window: ${dateLabel(start)} to ${dateLabel(anchor)} ($rangeDays days)');
  stats.writeln('Display unit: $unitLabel');
  stats.writeln('Height: ${data.height.toStringAsFixed(0)} cm');
  stats.writeln(
    'Goal weight: ${data.displayWeight(data.goal).toStringAsFixed(1)} ${data.jin ? 'jin' : 'kg'} (${data.goal.toStringAsFixed(1)} kg)',
  );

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
    final goalDisplay = data.displayWeight(data.goal);
    final gapToGoal = latest - goalDisplay;
    final unit = data.jin ? 'jin' : 'kg';
    final spanDays = math.max(
      1,
      dayOf(weightTrend.last.time).difference(dayOf(weightTrend.first.time)).inDays,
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

  if (recordLines.isNotEmpty) {
    stats.writeln();
    stats.writeln(
      'Daily measurements (${recordLines.length} of ${dailyRecords.length} days shown, chronological):',
    );
    for (final line in recordLines) {
      stats.writeln(line);
    }
  }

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
Use the user's display unit (${data.jin ? '斤' : 'kg'}) when referencing weights.''';

  return AiPromptPayload(
    systemInstruction: systemInstruction.trim(),
    userPrompt: stats.toString().trim(),
    dayCount: dailyRecords.length,
    extraMetricCount: extraLines.length,
    hasBodyFat: fatTrend.isNotEmpty,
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

  Future<String?> loadApiKey() async {
    final key = await vault.read();
    final trimmed = key?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  Future<void> saveApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await vault.delete();
      return;
    }
    await vault.write(trimmed);
  }

  Future<void> clearApiKey() => vault.delete();

  Future<AiConfig> loadConfig() => configStore.loadConfig();

  Future<void> saveConfig(AiConfig config) => configStore.saveConfig(config);

  Future<AiBodyReport?> loadLastReport() => configStore.loadLastReport();

  Future<void> clearLastReport() => configStore.clearLastReport();

  Future<String> testConnection({
    required String apiKey,
    required AiConfig config,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const AiException('请先配置 Gemini API Key。');
    }
    final baseUrl = normalizeGeminiBaseUrl(config.baseUrl);
    final model = normalizeGeminiModel(config.model);
    final uri = Uri.parse('$baseUrl/v1beta/models/$model');
    late final http.Response res;
    try {
      res = await _client
          .get(uri, headers: {'x-goog-api-key': key})
          .timeout(const Duration(seconds: 15));
    } on AiException {
      rethrow;
    } on SocketException {
      throw const AiException('连接 Gemini 失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('连接 Gemini 超时，请检查网络后重试。');
    } on http.ClientException {
      throw const AiException('连接 Gemini 失败，请检查网络或配置自定义接口地址。');
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _mapHttpError(res.statusCode, res.body);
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

  Future<AiBodyReport> analyze({
    required BodyData data,
    required int rangeDays,
    required bool english,
    String? apiKeyOverride,
    AiConfig? configOverride,
    DateTime? now,
  }) async {
    if (data.allRecords.isEmpty) {
      throw const AiException('至少需要一条体重记录才能进行 AI 分析。');
    }
    final key = (apiKeyOverride ?? await loadApiKey())?.trim() ?? '';
    if (key.isEmpty) {
      throw const AiException('请先配置 Gemini API Key。');
    }
    final config = configOverride ?? await loadConfig();
    final baseUrl = normalizeGeminiBaseUrl(config.baseUrl);
    final model = normalizeGeminiModel(config.model);
    final payload = buildBodyAnalysisPrompt(
      data: data,
      rangeDays: rangeDays,
      english: english,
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
      throw const AiException('连接 Gemini 失败，请检查网络或配置自定义接口地址。');
    } on TimeoutException {
      throw const AiException('请求 Gemini 超时，请稍后重试。');
    } on http.ClientException {
      throw const AiException('连接 Gemini 失败，请检查网络或配置自定义接口地址。');
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _mapHttpError(res.statusCode, res.body);
    }

    final text = _extractGeminiText(res.body);
    if (text.isEmpty) {
      throw const AiException('Gemini 未返回有效分析内容，请稍后重试。');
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
      return buffer.toString().trim();
    } catch (_) {
      return '';
    }
  }

  AiException _mapHttpError(int statusCode, String body) {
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
        }
      }
    } catch (_) {}

    String withDetail(String base) {
      if (apiMessage == null || apiMessage.length > 160) return base;
      return '$base（$apiMessage）';
    }

    if (statusCode == 400 || statusCode == 401 || statusCode == 403) {
      return AiException(withDetail('Gemini API Key 无效或无权限，请检查后重试。'));
    }
    if (statusCode == 404) {
      return AiException(withDetail('所选模型不可用，请检查模型名称是否正确。'));
    }
    if (statusCode == 429) {
      return AiException(withDetail('请求过于频繁或 API 额度不足，请稍后重试。'));
    }
    if (statusCode >= 500) {
      return const AiException('Gemini 服务暂时繁忙，请稍后重试。');
    }
    if (apiMessage != null && apiMessage.length <= 120) {
      return AiException('请求失败（HTTP $statusCode）：$apiMessage');
    }
    return AiException('请求失败（HTTP $statusCode），请稍后重试。');
  }
}
