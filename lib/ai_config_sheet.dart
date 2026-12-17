import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'ai_service.dart';
import 'design.dart';
import 'form_sheet.dart';
import 'language.dart';

class AiConfigResult {
  final AiConfig config;
  final bool hasKey;
  final String? maskedKey;

  const AiConfigResult({
    required this.config,
    required this.hasKey,
    this.maskedKey,
  });
}

Future<AiConfigResult?> showAiConfigSheet(
  BuildContext context, {
  required GeminiBodyService service,
}) async {
  AiConfig currentConfig = const AiConfig();
  Map<AiProvider, String> savedKeys = {};
  try {
    currentConfig = await service.loadConfig();
  } catch (_) {}
  try {
    savedKeys = await service.loadAllApiKeys();
  } catch (e) {
    if (context.mounted) {
      final msg = e is AiException ? e.message : '设备安全存储不可用，请检查系统后重试。';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr(context, msg))));
    }
    return null;
  }
  if (!context.mounted) return null;

  var activeProvider = currentConfig.provider;
  final keyDrafts = <AiProvider, String>{...savedKeys};
  final urlDrafts = <AiProvider, String>{
    for (final m in aiProviders) m.provider: m.defaultBaseUrl,
    currentConfig.provider: currentConfig.baseUrl,
  };
  final modelDrafts = <AiProvider, String>{
    for (final m in aiProviders) m.provider: m.defaultModel,
    currentConfig.provider: currentConfig.model,
  };

  final keyController = TextEditingController(
    text: keyDrafts[activeProvider] ?? '',
  );
  final baseUrlController = TextEditingController(
    text: urlDrafts[activeProvider] ?? '',
  );
  final initialMeta = aiProviderMeta(activeProvider);
  final initialModel = modelDrafts[activeProvider] ?? initialMeta.defaultModel;
  var selectedPreset =
      initialMeta.presetModels.contains(initialModel)
          ? initialModel
          : 'custom';
  final customModelController = TextEditingController(
    text: selectedPreset == 'custom' ? initialModel : '',
  );
  final profileController = TextEditingController(
    text: currentConfig.profileNote,
  );

  var obscureKey = true;
  var testing = false;
  var saving = false;
  String? sheetError;
  String? testResult;
  var testSuccess = false;

  final result = await showModalBottomSheet<AiConfigResult>(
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
            final meta = aiProviderMeta(activeProvider);

            String resolvedModel() =>
                selectedPreset == 'custom' || meta.presetModels.isEmpty
                    ? customModelController.text
                    : selectedPreset;

            void switchProvider(AiProvider next) {
              if (next == activeProvider) return;
              keyDrafts[activeProvider] = keyController.text.trim();
              urlDrafts[activeProvider] = baseUrlController.text.trim();
              modelDrafts[activeProvider] = resolvedModel().trim();

              activeProvider = next;
              final nextMeta = aiProviderMeta(next);
              keyController.text = keyDrafts[next] ?? '';
              baseUrlController.text =
                  urlDrafts[next] ?? nextMeta.defaultBaseUrl;
              final nextModel = modelDrafts[next] ?? nextMeta.defaultModel;
              if (nextMeta.presetModels.contains(nextModel)) {
                selectedPreset = nextModel;
                customModelController.text = '';
              } else {
                selectedPreset = 'custom';
                customModelController.text = nextModel;
              }
              sheetError = null;
              testResult = null;
              refresh(() {});
            }

            return FormSheet(
              title: Text(tr(c, 'AI 模型与 API Key')),
              actions: [
                TextButton(
                  key: const ValueKey('ai-test-button'),
                  onPressed:
                      testing || saving
                          ? null
                          : () async {
                            final rawKey = keyController.text.trim();
                            if (rawKey.isEmpty) {
                              refresh(() {
                                sheetError = '请先配置 AI 模型与 API Key。';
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
                              final normalizedUrl = normalizeAiBaseUrl(
                                baseUrlController.text,
                                provider: activeProvider,
                              );
                              final normalizedModel = normalizeAiModel(
                                resolvedModel(),
                              );
                              final name = await service.testConnection(
                                apiKey: rawKey,
                                config: AiConfig(
                                  provider: activeProvider,
                                  model: normalizedModel,
                                  baseUrl: normalizedUrl,
                                  profileNote: profileController.text.trim(),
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
                                        : '连接 AI 服务失败，请检查网络或配置自定义接口地址。';
                              });
                            }
                          },
                  child: Text(tr(c, testing ? '测试中…' : '测试连接')),
                ),
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(c),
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
                  onPressed:
                      saving
                          ? null
                          : () async {
                            try {
                              final normalizedUrl = normalizeAiBaseUrl(
                                baseUrlController.text,
                                provider: activeProvider,
                              );
                              final normalizedModel = normalizeAiModel(
                                resolvedModel(),
                              );
                              final note = profileController.text.trim();
                              keyDrafts[activeProvider] =
                                  keyController.text.trim();

                              refresh(() {
                                saving = true;
                                sheetError = null;
                              });

                              for (final p in AiProvider.values) {
                                final draftKey = (keyDrafts[p] ?? '').trim();
                                final oldKey = (savedKeys[p] ?? '').trim();
                                if (draftKey != oldKey) {
                                  if (draftKey.isEmpty) {
                                    await service.clearApiKey(provider: p);
                                  } else {
                                    await service.saveApiKey(
                                      draftKey,
                                      provider: p,
                                    );
                                  }
                                }
                              }

                              final nextConfig = AiConfig(
                                provider: activeProvider,
                                model: normalizedModel,
                                baseUrl: normalizedUrl,
                                profileNote:
                                    note.length > 300
                                        ? note.substring(0, 300)
                                        : note,
                              );
                              await service.saveConfig(nextConfig);
                              if (!c.mounted) return;
                              final activeKey =
                                  (keyDrafts[activeProvider] ?? '').trim();
                              Navigator.pop(
                                c,
                                AiConfigResult(
                                  config: nextConfig,
                                  hasKey: activeKey.isNotEmpty,
                                  maskedKey:
                                      activeKey.isEmpty
                                          ? null
                                          : maskApiKey(activeKey),
                                ),
                              );
                            } catch (e) {
                              if (!c.mounted) return;
                              refresh(() {
                                saving = false;
                                sheetError =
                                    e is AiException
                                        ? e.message
                                        : '请检查模型与接口地址格式。';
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
                      Text(
                        tr(c, '服务商'),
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
                          for (final p in aiProviders)
                            ChoiceChip(
                              key: ValueKey('ai-provider-${p.provider.name}'),
                              label: Text(
                                tr(c, p.label),
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: activeProvider == p.provider,
                              onSelected: (_) => switchProvider(p.provider),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(c, 'API Key'),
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
                                    keyDrafts[activeProvider] = '';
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
                        onChanged:
                            (val) => refresh(() {
                              keyDrafts[activeProvider] = val.trim();
                            }),
                        decoration: InputDecoration(
                          hintText: meta.keyHint,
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
                        tr(c, '按服务商分别加密保存在本机，不进入 JSON 备份。'),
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
                      if (meta.presetModels.isNotEmpty) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final model in meta.presetModels)
                              ChoiceChip(
                                label: Text(
                                  model,
                                  overflow: TextOverflow.ellipsis,
                                ),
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
                        if (selectedPreset == 'custom')
                          const SizedBox(height: 8),
                      ],
                      if (selectedPreset == 'custom' ||
                          meta.presetModels.isEmpty)
                        TextField(
                          key: const ValueKey('ai-custom-model-input'),
                          controller: customModelController,
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: tr(c, '输入模型名称，例如 gpt-5.4 / deepseek-flash'),
                          ),
                        ),
                      const SizedBox(height: 14),
                      Text(
                        tr(
                          c,
                          meta.defaultBaseUrl.isEmpty
                              ? '接口地址'
                              : '接口地址（选填）',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('ai-base-url-input'),
                        controller: baseUrlController,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          hintText:
                              meta.defaultBaseUrl.isNotEmpty
                                  ? meta.defaultBaseUrl
                                  : 'https://api.example.com/v1',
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

  if (result != null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr(context, result.hasKey ? 'AI 设置已保存' : '已保存模型设置（未填写 Key）'),
          ),
        ),
      );
  }
  return result;
}
