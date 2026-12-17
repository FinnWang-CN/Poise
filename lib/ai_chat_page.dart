import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ai_config_sheet.dart';
import 'ai_service.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';

class AiChatPage extends StatefulWidget {
  final BodyData data;
  final int initialRange;
  final GeminiBodyService? service;
  final VoidCallback? onConfigUpdated;

  const AiChatPage({
    super.key,
    required this.data,
    this.initialRange = 30,
    this.service,
    this.onConfigUpdated,
  });

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  static const _starterPrompts = [
    '全面分析我近期的身体趋势',
    '最近体重波动或平台期可能是什么原因？',
    '结合我的目标体重，给一份实用的饮食建议',
    '帮我安排下周的运动与作息计划',
  ];

  late final GeminiBodyService _service = widget.service ?? GeminiBodyService();
  late final bool _ownsService = widget.service == null;
  late int _range =
      const [7, 30, 90, 365].contains(widget.initialRange)
          ? widget.initialRange
          : 30;

  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  bool _loading = true;
  bool _streaming = false;
  AiConfig _config = const AiConfig();
  String? _apiKey;
  List<AiChatMessage> _messages = [];
  StreamSubscription<String>? _streamSub;
  String? _pendingUserRetry;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    var config = const AiConfig();
    String? key;
    var history = <AiChatMessage>[];
    try {
      config = await _service.loadConfig();
    } catch (_) {}
    try {
      key = await _service.loadApiKey(provider: config.provider);
    } catch (_) {}
    try {
      history = await _service.loadChatHistory();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = config;
      _apiKey = key;
      _messages = history;
      _loading = false;
    });
    _scrollToBottom(jump: true);
  }

  int _daysInWindow(int days) {
    final anchor = dayOf(DateTime.now());
    final start = DateTime(anchor.year, anchor.month, anchor.day - (days - 1));
    return widget.data.daily(start, anchor).length;
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (jump) {
        _scrollController.jumpTo(max);
      } else {
        _scrollController.animateTo(
          max,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(context, text))));
  }

  Future<void> _openConfig({String? sendAfterSave}) async {
    final res = await showAiConfigSheet(context, service: _service);
    if (res == null || !mounted) return;
    String? activeKey;
    try {
      activeKey = await _service.loadApiKey(provider: res.config.provider);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = res.config;
      _apiKey = activeKey;
    });
    widget.onConfigUpdated?.call();
    if (sendAfterSave != null &&
        activeKey != null &&
        activeKey.trim().isNotEmpty) {
      await _sendText(sendAfterSave);
    }
  }

  Future<void> _pickRange() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (c) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(c, '选择分析数据范围'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppleSegments<int>(
                    value: _range,
                    items: {
                      for (final r in const [7, 30, 90, 365])
                        r: r == 365 ? '近一年' : '近 $r 天',
                    },
                    onChanged: (r) => Navigator.pop(c, r),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr(c, '切换范围后，下一条提问会自动附带对应时间段的身体数据摘要。'),
                    style: TextStyle(
                      fontSize: 12,
                      color: paletteOf(c).secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
    if (picked != null && mounted) {
      setState(() => _range = picked);
    }
  }

  Future<void> _clearConversation() async {
    if (_streaming) {
      await _stopStreaming();
    }
    if (!mounted) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder:
              (c) => AlertDialog(
                title: Text(tr(c, '开始新对话？')),
                content: Text(tr(c, '将清空当前聊天记录，你的体重和身体数据不会受影响。')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(tr(c, '取消')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(tr(c, '清空')),
                  ),
                ],
              ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    await _service.clearChatHistory();
    if (!mounted) return;
    setState(() {
      _messages = [];
      _pendingUserRetry = null;
    });
  }

  Future<void> _stopStreaming() async {
    await _streamSub?.cancel();
    _streamSub = null;
    if (!mounted) return;
    setState(() {
      _streaming = false;
      if (_messages.isNotEmpty &&
          _messages.last.role == 'model' &&
          _messages.last.text.trim().isEmpty) {
        _messages = _messages.sublist(0, _messages.length - 1);
      }
    });
    await _service.saveChatHistory(_messages);
  }

  Future<void> _sendText([String? overrideText]) async {
    if (_streaming) return;
    final raw = (overrideText ?? _inputController.text).trim();
    if (raw.isEmpty) return;

    final hasKey = _apiKey != null && _apiKey!.trim().isNotEmpty;
    if (!hasKey) {
      await _openConfig(sendAfterSave: raw);
      return;
    }

    if (overrideText == null) {
      _inputController.clear();
    }

    final now = DateTime.now();
    final historyBefore = List<AiChatMessage>.from(_messages);
    final userMsg = AiChatMessage(
      id: 'u-${now.microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}',
      role: 'user',
      text: raw,
      createdAt: now,
      rangeDays: _range,
      model: _config.model,
      providerName: _config.meta.label,
    );
    final assistantId =
        'a-${now.microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    final assistantPlaceholder = AiChatMessage(
      id: assistantId,
      role: 'model',
      text: '',
      createdAt: now,
      rangeDays: _range,
      model: _config.model,
      providerName: _config.meta.label,
    );

    setState(() {
      _pendingUserRetry = null;
      _streaming = true;
      _messages = [..._messages, userMsg, assistantPlaceholder];
    });
    _scrollToBottom();

    final buffer = StringBuffer();
    final stream = _service.sendChatMessageStream(
      data: widget.data,
      rangeDays: _range,
      english: isEnglish(context),
      history: historyBefore,
      userMessage: raw,
      apiKeyOverride: _apiKey,
      configOverride: _config,
    );

    _streamSub = stream.listen(
      (chunk) {
        if (!mounted) return;
        buffer.write(chunk);
        setState(() {
          final updated = List<AiChatMessage>.from(_messages);
          final idx = updated.indexWhere((m) => m.id == assistantId);
          if (idx != -1) {
            updated[idx] = updated[idx].copyWith(text: buffer.toString());
            _messages = updated;
          }
        });
        _scrollToBottom();
      },
      onError: (Object error) async {
        _streamSub = null;
        if (!mounted) return;
        final msg =
            error is AiException ? error.message : '请求失败，请稍后重试。';
        setState(() {
          _streaming = false;
          _pendingUserRetry = raw;
          final updated = List<AiChatMessage>.from(_messages);
          final idx = updated.indexWhere((m) => m.id == assistantId);
          if (idx != -1) {
            final partial = buffer.toString().trim();
            updated[idx] = updated[idx].copyWith(
              text:
                  partial.isNotEmpty
                      ? '$partial\n\n(${tr(context, msg)})'
                      : tr(context, msg),
              isError: partial.isEmpty,
            );
            _messages = updated;
          }
        });
        await _service.saveChatHistory(_messages);
      },
      onDone: () async {
        _streamSub = null;
        if (!mounted) return;
        setState(() => _streaming = false);
        await _service.saveChatHistory(_messages);
      },
      cancelOnError: true,
    );
  }

  Future<void> _regenerateLast() async {
    if (_streaming || _messages.isEmpty) return;
    var userIdx = -1;
    for (var i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].role == 'user') {
        userIdx = i;
        break;
      }
    }
    if (userIdx == -1) return;
    final promptText = _messages[userIdx].text;
    setState(() {
      _messages = _messages.sublist(0, userIdx);
    });
    await _sendText(promptText);
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final hasKey = _apiKey != null && _apiKey!.trim().isNotEmpty;
    final windowDays = _daysInWindow(_range);
    final rangeLabel = _range == 365 ? '近一年' : '近 $_range 天';

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(tr(context, 'AI 身体助手')),
        ),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              key: const ValueKey('ai-chat-clear'),
              tooltip: tr(context, '新对话'),
              onPressed: _loading ? null : _clearConversation,
              icon: const Icon(CupertinoIcons.trash, size: 19),
            ),
          IconButton(
            key: const ValueKey('ai-config-open'),
            tooltip: tr(context, 'AI 模型与 API Key'),
            onPressed: _loading ? null : () => _openConfig(),
            icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 20),
          ),
        ],
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      border: Border(
                        bottom: BorderSide(color: p.line, width: .6),
                      ),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.sparkles,
                              size: 14,
                              color: p.accentColor,
                            ),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                hasKey
                                    ? '${tr(context, _config.meta.label)} · ${_config.model}'
                                    : tr(context, '未配置 API Key'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: p.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _pickRange,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: p.segment,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    '${tr(context, rangeLabel)} · ${tr(context, '$windowDays 天记录')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.secondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 11,
                                  color: p.secondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child:
                        _messages.isEmpty
                            ? _emptyView(p, hasKey, windowDays)
                            : ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                16,
                              ),
                              itemCount: _messages.length,
                              itemBuilder: (context, index) {
                                final msg = _messages[index];
                                final isLast = index == _messages.length - 1;
                                return _messageBubble(
                                  p,
                                  msg,
                                  isLast: isLast,
                                );
                              },
                            ),
                  ),
                  _composer(p, hasKey),
                ],
              ),
    );
  }

  Widget _emptyView(AppPalette p, bool hasKey, int windowDays) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
    children: [
      if (!hasKey)
        Card(
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: p.line, width: .6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    settingIcon(CupertinoIcons.lock, p.accentColor),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr(context, '配置 AI 模型与 API Key'),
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
                    '支持 Gemini、GPT、DeepSeek、通义千问及自定义接口。Key 仅加密保存在当前设备，不进入 JSON 备份。',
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
                    key: const ValueKey('ai-configure-btn'),
                    onPressed: () => _openConfig(),
                    icon: const Icon(CupertinoIcons.sparkles, size: 17),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        tr(context, '配置 AI 模型与 API Key'),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, '想了解哪方面的身体变化？'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              widget.data.allRecords.isEmpty
                  ? tr(context, '还没有体重记录，也可以先和 AI 聊聊减脂或健康习惯。')
                  : tr(
                    context,
                    '已准备好近 $_range 天共 $windowDays 天记录，点击下方问题或直接提问：',
                  ),
              style: TextStyle(fontSize: 13, color: p.secondary),
            ),
          ],
        ),
      ),
      for (var i = 0; i < _starterPrompts.length; i++)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.line, width: .6),
          ),
          child: InkWell(
            key: ValueKey('ai-starter-$i'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _sendText(tr(context, _starterPrompts[i])),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.chat_bubble_text,
                    size: 17,
                    color: p.accentColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr(context, _starterPrompts[i]),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Icon(
                    CupertinoIcons.arrow_up_right,
                    size: 14,
                    color: p.secondary,
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _messageBubble(
    AppPalette p,
    AiChatMessage msg, {
    required bool isLast,
  }) {
    final isUser = msg.role == 'user';
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.accentColor,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            msg.text,
            style: TextStyle(fontSize: 14, height: 1.45, color: p.onAccent),
          ),
        ),
      );
    }

    final waitingFirstToken = isLast && _streaming && msg.text.trim().isEmpty;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14, right: 20),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color:
                msg.isError
                    ? Theme.of(context).colorScheme.error.withValues(alpha: .4)
                    : p.line,
            width: .7,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (waitingFirstToken)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.accentColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    tr(context, '正在思考…'),
                    style: TextStyle(fontSize: 13, color: p.secondary),
                  ),
                ],
              )
            else
              _SimpleMarkdownText(
                text: msg.text,
                color:
                    msg.isError ? Theme.of(context).colorScheme.error : p.text,
              ),
            if (!waitingFirstToken && !(isLast && _streaming)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () async {
                      try {
                        await Clipboard.setData(ClipboardData(text: msg.text));
                        _showMessage('已复制回复');
                      } catch (_) {
                        _showMessage('复制失败，请稍后重试');
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.copy, size: 13, color: p.secondary),
                          const SizedBox(width: 4),
                          Text(
                            tr(context, '复制'),
                            style: TextStyle(fontSize: 11, color: p.secondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isLast && (_pendingUserRetry != null || !msg.isError))
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _regenerateLast,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.refresh,
                              size: 13,
                              color: p.secondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              tr(context, '重新生成'),
                              style: TextStyle(
                                fontSize: 11,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer(AppPalette p, bool hasKey) => Container(
    decoration: BoxDecoration(
      color: p.surface,
      border: Border(top: BorderSide(color: p.line, width: .6)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ai-chat-input'),
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendText(),
                    decoration: InputDecoration(
                      hintText: tr(
                        context,
                        hasKey
                            ? '问问体重趋势、饮食或运动建议…'
                            : '点击右侧发送或先配置 API Key…',
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: p.accentColor, width: 1),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _streaming
                    ? IconButton.filled(
                      key: const ValueKey('ai-chat-stop'),
                      tooltip: tr(context, '停止生成'),
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _stopStreaming,
                      icon: const Icon(CupertinoIcons.stop_fill, size: 17),
                    )
                    : IconButton.filled(
                      key: const ValueKey('ai-chat-send'),
                      tooltip: tr(context, '发送'),
                      style: IconButton.styleFrom(
                        backgroundColor: p.accentColor,
                        foregroundColor: p.onAccent,
                      ),
                      onPressed: () => _sendText(),
                      icon: const Icon(CupertinoIcons.arrow_up, size: 18),
                    ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(context, 'AI 回答仅供个人健康记录参考，不作医疗诊断依据。'),
              style: TextStyle(fontSize: 10, color: p.secondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}

class _SimpleMarkdownText extends StatelessWidget {
  final String text;
  final Color color;

  const _SimpleMarkdownText({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final baseStyle = TextStyle(fontSize: 14, height: 1.5, color: color);
    final widgets = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      if (line.trim().isEmpty) {
        if (widgets.isNotEmpty) {
          widgets.add(const SizedBox(height: 6));
        }
        continue;
      }

      final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(line.trim());
      if (headingMatch != null) {
        final content = headingMatch.group(2)!;
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 6, bottom: 2),
            child: Text.rich(
              _inlineSpan(
                content,
                baseStyle.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        );
        continue;
      }

      final bulletMatch = RegExp(
        r'^\s*(?:[-*•]|(\d+[.)]))\s+(.+)$',
      ).firstMatch(line);
      if (bulletMatch != null) {
        final marker = bulletMatch.group(1) ?? '•';
        final content = bulletMatch.group(2)!;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$marker ', style: baseStyle.copyWith(fontWeight: FontWeight.w600)),
                Expanded(child: Text.rich(_inlineSpan(content, baseStyle))),
              ],
            ),
          ),
        );
        continue;
      }

      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text.rich(_inlineSpan(line, baseStyle)),
        ),
      );
    }

    if (widgets.isEmpty) {
      return Text(text, style: baseStyle);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  TextSpan _inlineSpan(String line, TextStyle base) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*');
    var start = 0;
    for (final match in pattern.allMatches(line)) {
      if (match.start > start) {
        spans.add(TextSpan(text: line.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
      start = match.end;
    }
    if (start < line.length) {
      spans.add(TextSpan(text: line.substring(start)));
    }
    return TextSpan(style: base, children: spans);
  }
}
