import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ai_service.dart';
import 'design.dart';
import 'form_sheet.dart';
import 'language.dart';
import 'model.dart';

class AiAnalysisPage extends StatefulWidget {
  final BodyData data;
  final int initialRange;
  final GeminiBodyService? service;
  const AiAnalysisPage({
    super.key,
    required this.data,
    this.initialRange = 30,
    this.service,
  });

  @override
  State<AiAnalysisPage> createState() => _AiAnalysisPageState();
}

class _AiAnalysisPageState extends State<AiAnalysisPage> {
  late final GeminiBodyService _service = widget.service ?? GeminiBodyService();
  late final bool _ownsService = widget.service == null;
  late int _range =
      const [7, 30, 90, 365].contains(widget.initialRange)
          ? widget.initialRange
          : 30;

  bool _loading = true;
  bool _analyzing = false;
  String? _apiKey;
  AiConfig _config = const AiConfig();
  AiBodyReport? _report;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    String? key;
    AiConfig config = const AiConfig();
    AiBodyReport? report;
    String? loadErr;
    try {
      key = await _service.loadApiKey();
    } catch (e) {
      loadErr = e is AiException ? e.message : '设备安全存储不可用，请检查系统后重试。';
    }
    try {
      config = await _service.loadConfig();
      report = await _service.loadLastReport();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _apiKey = key;
      _config = config;
      _report = report;
      _errorText = loadErr;
      _loading = false;
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(context, text))));
  }

  int _daysInWindow(int days) {
    final anchor = dayOf(DateTime.now());
    final start = DateTime(anchor.year, anchor.month, anchor.day - (days - 1));
    return widget.data.daily(start, anchor).length;
  }

  Future<void> _analyze() async {
    if (_analyzing) return;
    setState(() {
      _analyzing = true;
      _errorText = null;
    });
    try {
      final report = await _service.analyze(
        data: widget.data,
        rangeDays: _range,
        english: isEnglish(context),
        apiKeyOverride: _apiKey,
        configOverride: _config,
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _analyzing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e is AiException ? e.message : '请求失败，请稍后重试。';
        _analyzing = false;
      });
    }
  }

  Future<void> _openConfigSheet() async {
    final keyController = TextEditingController(text: _apiKey ?? '');
    final baseUrlController = TextEditingController(text: _config.baseUrl);
    final customModelController = TextEditingController(
      text: presetGeminiModels.contains(_config.model) ? '' : _config.model,
    );
    final profileController = TextEditingController(text: _config.profileNote);

    var selectedPreset =
        presetGeminiModels.contains(_config.model) ? _config.model : 'custom';
    var obscureKey = true;
    var testing = false;
    String? sheetError;
    String? testResult;
    var testSuccess = false;

    final saved = await showModalBottomSheet<({String? key, AiConfig config})>(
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
            builder: (c, refresh) {
              String resolvedModel() =>
                  selectedPreset == 'custom'
                      ? customModelController.text
                      : selectedPreset;

              return FormSheet(
                title: Text(tr(c, 'Gemini API 设置')),
                actions: [
                  TextButton(
                    key: const ValueKey('ai-test-button'),
                    onPressed:
                        testing
                            ? null
                            : () async {
                              final rawKey = keyController.text.trim();
                              if (rawKey.isEmpty) {
                                refresh(() {
                                  sheetError = '请先配置 Gemini API Key。';
                                  testResult = null;
                                });
                                return;
                              }
                              refresh(() {
                                testing = true;
                                sheetError = null;
                                testResult = null;
                              });
                              try {
                                final normalizedUrl = normalizeGeminiBaseUrl(
                                  baseUrlController.text,
                                );
                                final normalizedModel = normalizeGeminiModel(
                                  resolvedModel(),
                                );
                                final name = await _service.testConnection(
                                  apiKey: rawKey,
                                  config: _config.copyWith(
                                    baseUrl: normalizedUrl,
                                    model: normalizedModel,
                                  ),
                                );
                                if (!c.mounted) return;
                                refresh(() {
                                  testing = false;
                                  testSuccess = true;
                                  testResult = '连接成功：$name';
                                });
                              } catch (e) {
                                if (!c.mounted) return;
                                refresh(() {
                                  testing = false;
                                  testSuccess = false;
                                  testResult =
                                      e is AiException
                                          ? e.message
                                          : '连接 Gemini 失败，请检查网络或配置自定义接口地址。';
                                });
                              }
                            },
                    child: Text(tr(c, testing ? '测试中…' : '测试连接')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(tr(c, '取消')),
                  ),
                  TextButton(
                    key: const ValueKey('ai-config-save'),
                    style: TextButton.styleFrom(
                      textStyle: const TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () {
                      try {
                        final normalizedUrl = normalizeGeminiBaseUrl(
                          baseUrlController.text,
                        );
                        final normalizedModel = normalizeGeminiModel(
                          resolvedModel(),
                        );
                        final note = profileController.text.trim();
                        final key = keyController.text.trim();
                        Navigator.pop(c, (
                          key: key.isEmpty ? null : key,
                          config: AiConfig(
                            model: normalizedModel,
                            baseUrl: normalizedUrl,
                            profileNote:
                                note.length > 300
                                    ? note.substring(0, 300)
                                    : note,
                          ),
                        ));
                      } catch (e) {
                        refresh(() {
                          sheetError =
                              e is AiException ? e.message : '请检查模型与接口地址格式。';
                        });
                      }
                    },
                    child: Text(tr(c, '保存')),
                  ),
                ],
                child: SizedBox(
                  width: double.infinity,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(c, 'Gemini API Key'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (keyController.text.trim().isNotEmpty)
                              TextButton(
                                onPressed:
                                    () => refresh(() {
                                      keyController.clear();
                                      testResult = null;
                                    }),
                                child: Text(
                                  tr(c, '清除 Key'),
                                  style: TextStyle(
                                    color: Theme.of(c).colorScheme.error,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('ai-key-input'),
                          controller: keyController,
                          obscureText: obscureKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => refresh(() {}),
                          decoration: InputDecoration(
                            hintText: 'AQ... / AIza...',
                            suffixIcon: IconButton(
                              tooltip: tr(c, obscureKey ? '显示 Key' : '隐藏 Key'),
                              onPressed:
                                  () => refresh(() => obscureKey = !obscureKey),
                              icon: Icon(
                                obscureKey
                                    ? CupertinoIcons.eye
                                    : CupertinoIcons.eye_slash,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(c, '仅加密保存在本机，不进入 JSON 备份。可在 Google AI Studio 免费或按量获取。'),
                          style: TextStyle(
                            fontSize: 12,
                            color: paletteOf(c).secondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr(c, '模型'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final model in presetGeminiModels)
                              ChoiceChip(
                                label: Text(model),
                                selected: selectedPreset == model,
                                onSelected:
                                    (_) => refresh(() {
                                      selectedPreset = model;
                                      sheetError = null;
                                    }),
                              ),
                            ChoiceChip(
                              label: Text(tr(c, '自定义')),
                              selected: selectedPreset == 'custom',
                              onSelected:
                                  (_) => refresh(() {
                                    selectedPreset = 'custom';
                                    sheetError = null;
                                  }),
                            ),
                          ],
                        ),
                        if (selectedPreset == 'custom') ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: customModelController,
                            autocorrect: false,
                            decoration: InputDecoration(
                              hintText: tr(c, '输入模型名称，例如 gemini-4-hydrogen'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          tr(c, '接口地址（选填）'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: baseUrlController,
                          autocorrect: false,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            hintText: defaultGeminiBaseUrl,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr(c, '个人补充说明（选填）'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: profileController,
                          maxLength: 300,
                          maxLines: 2,
                          decoration: InputDecoration(
                            hintText: tr(c, '例如：28 岁男性、每周跑步 3 次、希望稳步减脂'),
                          ),
                        ),
                        if (sheetError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            tr(c, sheetError!),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(c).colorScheme.error,
                            ),
                          ),
                        ],
                        if (testResult != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            tr(c, testResult!),
                            style: TextStyle(
                              fontSize: 12,
                              color:
                                  testSuccess
                                      ? paletteOf(c).accentColor
                                      : Theme.of(c).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
    );

    Future.delayed(const Duration(seconds: 1), () {
      keyController.dispose();
      baseUrlController.dispose();
      customModelController.dispose();
      profileController.dispose();
    });

    if (saved == null || !mounted) return;
    try {
      if (saved.key == null) {
        await _service.clearApiKey();
      } else {
        await _service.saveApiKey(saved.key!);
      }
      await _service.saveConfig(saved.config);
      if (!mounted) return;
      setState(() {
        _apiKey = saved.key;
        _config = saved.config;
        _errorText = null;
      });
      _showMessage(saved.key == null ? '已清除 Gemini API Key' : 'AI 设置已保存');
    } catch (e) {
      _showMessage(e is AiException ? e.message : '保存 AI 设置失败，请重试。');
    }
  }

  Widget _panel(Widget child, {double padding = 16}) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: paletteOf(context).line, width: .6),
    ),
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );

  Widget _bulletSection(String title, IconData icon, Color color, List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              settingIcon(icon, color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr(context, title),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    items[i],
                    style: const TextStyle(fontSize: 14, height: 1.5),
                  ),
                ),
              ],
            ),
            if (i < items.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final hasKey = _apiKey != null && _apiKey!.trim().isNotEmpty;
    final hasAnyRecords = widget.data.allRecords.isNotEmpty;
    final windowDays = _daysInWindow(_range);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'AI 身体分析')),
        actions: [
          IconButton(
            key: const ValueKey('ai-config-open'),
            tooltip: tr(context, 'Gemini API 设置'),
            onPressed: _loading ? null : _openConfigSheet,
            icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 20),
          ),
        ],
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  sectionHeading(
                    'AI 身体分析',
                    '结合趋势与身体指标，生成客观解读与建议。',
                    compact: true,
                  ),
                  _panel(
                    hasKey
                        ? Row(
                          children: [
                            settingIcon(CupertinoIcons.sparkles, p.accentColor),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr(context, '已连接 Gemini API'),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_config.model} · ${maskApiKey(_apiKey!)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: _openConfigSheet,
                              child: Text(tr(context, '设置')),
                            ),
                          ],
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                settingIcon(CupertinoIcons.lock, p.accentColor),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    tr(context, '配置你的 Gemini API Key'),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr(
                                context,
                                'Key 仅加密保存在当前设备，不进入 JSON 备份。点击分析时才会向 Gemini 发送所选区间的身体数据汇总。',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: p.secondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _openConfigSheet,
                                icon: const Icon(CupertinoIcons.sparkles, size: 18),
                                label: Text(tr(context, '配置 Gemini API Key')),
                              ),
                            ),
                          ],
                        ),
                  ),
                  _panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, '分析范围'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        AppleSegments<int>(
                          value: _range,
                          items: {
                            for (final r in const [7, 30, 90, 365])
                              r: r == 365 ? '近一年' : '近 $r 天',
                          },
                          onChanged: (r) => setState(() => _range = r),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          !hasAnyRecords
                              ? tr(context, '还没有体重记录，请先记一笔或导入数据。')
                              : windowDays == 0
                              ? tr(context, '当前时间区间内没有记录，请切换更长时间范围。')
                              : tr(
                                context,
                                '将基于近 $_range 天共 $windowDays 天记录、身高与目标体重生成建议。',
                              ),
                          style: TextStyle(fontSize: 12, color: p.secondary),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.error.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              tr(context, _errorText!),
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('ai-analyze-button'),
                            onPressed:
                                _analyzing || !hasAnyRecords || windowDays == 0
                                    ? null
                                    : hasKey
                                    ? _analyze
                                    : _openConfigSheet,
                            icon:
                                _analyzing
                                    ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: p.onAccent,
                                      ),
                                    )
                                    : const Icon(CupertinoIcons.sparkles, size: 18),
                            label: Text(
                              tr(
                                context,
                                _analyzing
                                    ? '正在请 Gemini 分析…'
                                    : _report == null
                                    ? '开始 AI 分析'
                                    : '重新分析',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_report != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${dateLabel(_report!.generatedAt)} · ${_report!.model} · ${tr(context, _report!.rangeDays == 365 ? '近一年' : '近 ${_report!.rangeDays} 天')}',
                            style: TextStyle(fontSize: 12, color: p.secondary),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              try {
                                await Clipboard.setData(
                                  ClipboardData(
                                    text: _report!.toPlainText(
                                      english: isEnglish(context),
                                    ),
                                  ),
                                );
                                _showMessage('已复制分析报告');
                              } catch (_) {
                                _showMessage('复制失败，请稍后重试');
                              }
                            },
                            icon: const Icon(Icons.copy, size: 15),
                            label: Text(tr(context, '复制报告')),
                          ),
                        ],
                      ),
                    ),
                    if (_report!.summary.trim().isNotEmpty)
                      _panel(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                settingIcon(
                                  CupertinoIcons.doc_text,
                                  p.accentColor,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    tr(context, '综合评估'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _report!.summary.trim(),
                              style: const TextStyle(fontSize: 14, height: 1.55),
                            ),
                          ],
                        ),
                      ),
                    _bulletSection(
                      '趋势洞察',
                      CupertinoIcons.chart_bar,
                      const Color(0xFF4D7DD9),
                      _report!.trendInsights,
                    ),
                    _bulletSection(
                      '饮食建议',
                      CupertinoIcons.leaf_arrow_circlepath,
                      const Color(0xFF3E9C6F),
                      _report!.dietSuggestions,
                    ),
                    _bulletSection(
                      '运动与作息建议',
                      CupertinoIcons.flame,
                      const Color(0xFFD68A38),
                      _report!.exerciseSuggestions,
                    ),
                    _bulletSection(
                      '近期关注点',
                      CupertinoIcons.eye,
                      const Color(0xFF8B78BA),
                      _report!.focusWatchouts,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        _report!.disclaimer.trim().isNotEmpty
                            ? _report!.disclaimer.trim()
                            : tr(
                              context,
                              '以上分析由 Gemini AI 生成，仅供个人记录参考，不作为医疗诊断依据。',
                            ),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: p.secondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
    );
  }
}
