import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ai_actions.dart';
import 'ai_chart.dart';
import 'ai_config_sheet.dart';
import 'ai_scheduler.dart';
import 'ai_service.dart';
import 'design.dart';
import 'language.dart';
import 'meal_photo_store.dart';
import 'model.dart';
import 'nutrition_core.dart';
import 'photo_compress.dart';

class AiChatPage extends StatefulWidget {
  final BodyData data;
  final FoodData? foodData;
  final int initialRange;
  final GeminiBodyService? service;
  final AiScheduler? scheduler;
  final VoidCallback? onConfigUpdated;
  final Future<bool> Function(DateTime day, List<FoodEntry> entries)?
  onSaveFoodEntries;
  final Future<({Uint8List bytes, String name, String? extension})?> Function()?
  pickPhotoOverride;
  final bool embedded;
  final int configVersion;

  const AiChatPage({
    super.key,
    required this.data,
    this.foodData,
    this.initialRange = 30,
    this.service,
    this.scheduler,
    this.onConfigUpdated,
    this.onSaveFoodEntries,
    this.pickPhotoOverride,
    this.embedded = false,
    this.configVersion = 0,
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
  late final AiScheduler _scheduler =
      widget.scheduler ?? const PlatformAiScheduler();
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
  final Map<String, Set<String>> _deselectedActions = {};
  final Set<String> _busyActionKeys = {};
  final Set<String> _calendarFallbackMessages = {};
  final Map<String, List<Uint8List>> _sentImageThumbs = {};
  final Map<String, MealType> _foodMealOverrides = {};
  final Map<String, Set<int>> _deselectedFoodIndices = {};
  List<({Uint8List bytes, String mimeType, String name, bool compressed})>
  _attachedPhotos = [];
  bool _pickingPhoto = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AiChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRange != oldWidget.initialRange &&
        const [7, 30, 90, 365].contains(widget.initialRange)) {
      _range = widget.initialRange;
    }
    if (widget.configVersion != oldWidget.configVersion) {
      unawaited(_reloadConfigOnly());
    }
  }

  Future<void> _reloadConfigOnly() async {
    var config = const AiConfig();
    String? key;
    try {
      config = await _service.loadConfig();
    } catch (_) {}
    try {
      key = await _service.loadApiKey(provider: config.provider);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = config;
      _apiKey = key;
    });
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

  Future<void> _pickChatPhoto() async {
    if (_pickingPhoto || _streaming) return;
    setState(() => _pickingPhoto = true);
    final remaining = kMaxMealPhotos - _attachedPhotos.length;
    if (remaining <= 0) {
      _showMessage('单次最多添加 $kMaxMealPhotos 张照片。');
      return;
    }
    final fallbackName = tr(context, '已选择照片');
    try {
      final added =
          <({Uint8List bytes, String mimeType, String name, bool compressed})>[];
      var skipped = 0;
      if (widget.pickPhotoOverride != null) {
        final picked = await widget.pickPhotoOverride!();
        if (picked == null) return;
        if (picked.bytes.isEmpty) {
          _showMessage('未能读取所选图片，请换一张重试。');
          return;
        }
        final prepared = await preparePhotoForAi(
          bytes: picked.bytes,
          extension: picked.extension,
        );
        added.add((
          bytes: prepared.bytes,
          mimeType: prepared.mimeType,
          name: picked.name.isEmpty ? fallbackName : picked.name,
          compressed: prepared.compressed,
        ));
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.image,
          allowMultiple: true,
          withData: true,
        );
        if (result == null || result.files.isEmpty) return;
        for (final file in result.files) {
          if (added.length >= remaining) {
            skipped++;
            continue;
          }
          final bytes = file.bytes;
          if (bytes == null || bytes.isEmpty) continue;
          final prepared = await preparePhotoForAi(
            bytes: bytes,
            extension: file.extension,
          );
          added.add((
            bytes: prepared.bytes,
            mimeType: prepared.mimeType,
            name: file.name.isEmpty ? fallbackName : file.name,
            compressed: prepared.compressed,
          ));
        }
      }
      if (added.isEmpty) {
        _showMessage('未能读取所选图片，请换一张重试。');
        return;
      }
      if (!mounted) return;
      setState(() {
        _attachedPhotos = [..._attachedPhotos, ...added];
      });
      if (skipped > 0) {
        _showMessage('单次最多支持 $kMaxMealPhotos 张照片，已保留前 $kMaxMealPhotos 张。');
      }
    } on FormatException catch (e) {
      _showMessage(e.message);
    } catch (_) {
      _showMessage('选择图片失败，请稍后重试。');
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  void _removeAttachedPhotoAt(int index) {
    if (index < 0 || index >= _attachedPhotos.length) return;
    setState(() {
      final next = List.of(_attachedPhotos)..removeAt(index);
      _attachedPhotos = next;
    });
  }

  void _clearAttachedPhoto() {
    setState(() {
      _attachedPhotos = [];
    });
  }

  Future<void> _sendText([String? overrideText]) async {
    if (_streaming) return;
    final raw = (overrideText ?? _inputController.text).trim();
    final photos =
        overrideText == null
            ? List.of(_attachedPhotos)
            : const <
              ({Uint8List bytes, String mimeType, String name, bool compressed})
            >[];
    final hasImage = photos.isNotEmpty;
    if (raw.isEmpty && !hasImage) return;

    final hasKey = _apiKey != null && _apiKey!.trim().isNotEmpty;
    if (!hasKey) {
      await _openConfig(sendAfterSave: raw.isEmpty ? null : raw);
      return;
    }

    if (overrideText == null) {
      _inputController.clear();
      if (hasImage) {
        _attachedPhotos = [];
      }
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
      hasImage: hasImage,
      imageCount: photos.length,
    );
    if (hasImage) {
      _sentImageThumbs[userMsg.id] = photos.map((p) => p.bytes).toList();
    }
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
      foodData: widget.foodData,
      rangeDays: _range,
      english: isEnglish(context),
      history: historyBefore,
      userMessage: raw,
      images: [
        for (final ph in photos)
          (base64: base64Encode(ph.bytes), mimeType: ph.mimeType),
      ],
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

  Future<void> _recordActionStatuses(
    String messageId,
    Map<String, String> additions,
  ) async {
    if (!mounted || additions.isEmpty) return;
    setState(() {
      final updated = List<AiChatMessage>.from(_messages);
      final idx = updated.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        final merged = Map<String, String>.from(updated[idx].actionStatuses)
          ..addAll(additions);
        updated[idx] = updated[idx].copyWith(actionStatuses: merged);
        _messages = updated;
      }
    });
    await _service.saveChatHistory(_messages);
  }

  void _toggleActionSelected(String messageId, String actionId) {
    setState(() {
      final set = _deselectedActions.putIfAbsent(messageId, () => <String>{});
      if (!set.add(actionId)) {
        set.remove(actionId);
      }
    });
  }

  Future<void> _showIcsExportDialog(String icsContent) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(tr(c, '导出日程 (.ics)')),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      c,
                      '当前环境不支持直接写入系统日历，可复制以下标准 .ics 内容保存为 .ics 文件后导入日历。',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: paletteOf(c).secondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        icsContent,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(c, '关闭')),
              ),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: icsContent));
                    if (c.mounted) Navigator.pop(c);
                    _showMessage('已复制 .ics 日历内容');
                  } catch (_) {
                    _showMessage('复制失败，请稍后重试');
                  }
                },
                icon: const Icon(Icons.copy, size: 15),
                label: Text(tr(c, '复制 .ics')),
              ),
            ],
          ),
    );
  }

  Future<void> _confirmCalendarEvents(
    AiChatMessage msg,
    List<AiScheduleAction> events,
  ) async {
    if (events.isEmpty) return;
    final busyKey = 'cal:${msg.id}';
    if (_busyActionKeys.contains(busyKey)) return;
    setState(() => _busyActionKeys.add(busyKey));
    try {
      final result = await _scheduler.addCalendarEvents(events);
      if (!mounted) return;
      switch (result.outcome) {
        case AiScheduleOutcome.added:
          await _recordActionStatuses(msg.id, {
            for (final ev in events) ev.id: 'added',
          });
          _showMessage('已添加 ${result.succeededCount} 条日程到系统日历');
          break;
        case AiScheduleOutcome.openedSystemUi:
          await _recordActionStatuses(msg.id, {
            for (final ev in events) ev.id: 'opened',
          });
          _showMessage('已打开系统日历，请确认保存');
          break;
        case AiScheduleOutcome.exportedIcs:
          await _recordActionStatuses(msg.id, {
            for (final ev in events) ev.id: 'exported',
          });
          if (result.icsContent != null && result.icsContent!.isNotEmpty) {
            await _showIcsExportDialog(result.icsContent!);
          }
          break;
        case AiScheduleOutcome.permissionDenied:
          setState(() => _calendarFallbackMessages.add(msg.id));
          _showMessage('未授予日历权限，可点击单条「打开日历」免权限添加');
          break;
        case AiScheduleOutcome.noCalendarAccount:
          setState(() => _calendarFallbackMessages.add(msg.id));
          _showMessage('未找到可写入的本地日历账号，可点击「打开日历」手动保存');
          break;
        case AiScheduleOutcome.unsupportedPlatform:
        case AiScheduleOutcome.failed:
          setState(() => _calendarFallbackMessages.add(msg.id));
          _showMessage('添加日程失败，请重试');
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _busyActionKeys.remove(busyKey));
      }
    }
  }

  Future<void> _openSingleCalendarEvent(
    AiChatMessage msg,
    AiScheduleAction event,
  ) async {
    final busyKey = 'open:${msg.id}:${event.id}';
    if (_busyActionKeys.contains(busyKey)) return;
    setState(() => _busyActionKeys.add(busyKey));
    try {
      final result = await _scheduler.openCalendarEvent(event);
      if (!mounted) return;
      switch (result.outcome) {
        case AiScheduleOutcome.openedSystemUi:
          await _recordActionStatuses(msg.id, {event.id: 'opened'});
          _showMessage('已打开系统日历，请确认保存');
          break;
        case AiScheduleOutcome.added:
          await _recordActionStatuses(msg.id, {event.id: 'added'});
          _showMessage('已添加 1 条日程到系统日历');
          break;
        case AiScheduleOutcome.exportedIcs:
          await _recordActionStatuses(msg.id, {event.id: 'exported'});
          if (result.icsContent != null && result.icsContent!.isNotEmpty) {
            await _showIcsExportDialog(result.icsContent!);
          }
          break;
        default:
          _showMessage('添加日程失败，请重试');
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _busyActionKeys.remove(busyKey));
      }
    }
  }

  Future<void> _confirmAlarm(
    AiChatMessage msg,
    AiScheduleAction alarm,
  ) async {
    final busyKey = 'alarm:${msg.id}:${alarm.id}';
    if (_busyActionKeys.contains(busyKey)) return;
    setState(() => _busyActionKeys.add(busyKey));
    try {
      final result = await _scheduler.setAlarm(alarm);
      if (!mounted) return;
      switch (result.outcome) {
        case AiScheduleOutcome.added:
          await _recordActionStatuses(msg.id, {alarm.id: 'added'});
          _showMessage('已设置系统闹钟（${alarm.timeLabel}）');
          break;
        case AiScheduleOutcome.openedSystemUi:
          await _recordActionStatuses(msg.id, {alarm.id: 'opened'});
          _showMessage('已打开系统时钟，请确认保存闹钟');
          break;
        case AiScheduleOutcome.unsupportedPlatform:
          _showMessage('当前平台不支持直接设置系统闹钟，请在 Android 手机端使用');
          break;
        default:
          _showMessage('无法打开系统时钟，请检查设备闹钟应用');
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _busyActionKeys.remove(busyKey));
      }
    }
  }

  Future<void> _handleSaveChartPng(Uint8List pngBytes, String fileName) async {
    final result = await _scheduler.saveChartImage(pngBytes, fileName);
    if (!mounted) return;
    await presentChartSaveResult(
      context: context,
      savedToGallery: result.outcome == AiScheduleOutcome.added,
      unsupportedPlatform:
          result.outcome == AiScheduleOutcome.unsupportedPlatform,
      pngBytes: pngBytes,
    );
  }

  Future<void> _handleShareChartPng(Uint8List pngBytes, String fileName) async {
    final result = await _scheduler.shareChartImage(
      pngBytes,
      fileName,
      title: tr(context, '分享海报'),
    );
    if (!mounted) return;
    await presentChartShareResult(
      context: context,
      openedShareSheet: result.outcome == AiScheduleOutcome.openedSystemUi,
      unsupportedPlatform:
          result.outcome == AiScheduleOutcome.unsupportedPlatform,
      pngBytes: pngBytes,
    );
  }

  Future<void> _handleSaveChartPngBatch(
    List<({Uint8List bytes, String fileName})> images,
  ) async {
    var savedCount = 0;
    var unsupported = false;
    for (final item in images) {
      final result = await _scheduler.saveChartImage(item.bytes, item.fileName);
      if (result.outcome == AiScheduleOutcome.added) {
        savedCount++;
      } else if (result.outcome == AiScheduleOutcome.unsupportedPlatform) {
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
  }

  Future<void> _handleShareChartPngBatch(
    List<({Uint8List bytes, String fileName})> images,
  ) async {
    final result = await _scheduler.shareChartImages(
      images,
      title: tr(context, '分享整套'),
    );
    if (!mounted) return;
    await presentChartBatchShareResult(
      context: context,
      openedShareSheet: result.outcome == AiScheduleOutcome.openedSystemUi,
      unsupportedPlatform:
          result.outcome == AiScheduleOutcome.unsupportedPlatform,
      images: images,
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

    final body =
        _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
              children: [
                if (widget.embedded)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: p.line.withValues(alpha: .6),
                          width: .6,
                        ),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _loading ? null : () => _openConfig(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tr(context, 'Poise AI'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                    color: p.text,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color:
                                            hasKey
                                                ? p.accentColor
                                                : p.secondary.withValues(
                                                  alpha: .5,
                                                ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        hasKey
                                            ? '${tr(context, _config.meta.label)} · ${_config.model}'
                                            : tr(context, '未配置 API Key'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.secondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message:
                              '${tr(context, rangeLabel)} · ${tr(context, '$windowDays 天记录')}',
                          child: Material(
                            color: p.surface,
                            shape: const StadiumBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _pickRange,
                              child: SizedBox(
                                height: 34,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        tr(context, rangeLabel),
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: p.text,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(
                                        CupertinoIcons.chevron_down,
                                        size: 11,
                                        color: p.secondary,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_messages.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          PoiseRoundHeaderIcon(
                            key: const ValueKey('ai-chat-clear'),
                            icon: CupertinoIcons.trash,
                            tooltip: tr(context, '新对话'),
                            onPressed: _loading ? null : _clearConversation,
                          ),
                        ],
                        const SizedBox(width: 8),
                        PoiseRoundHeaderIcon(
                          key: const ValueKey('ai-config-open'),
                          icon: CupertinoIcons.slider_horizontal_3,
                          tooltip: tr(context, 'AI 模型与 API Key'),
                          color: hasKey ? null : p.accentColor,
                          onPressed: _loading ? null : () => _openConfig(),
                        ),
                      ],
                    ),
                  )
                else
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
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.sparkles,
                          size: 14,
                          color: p.accentColor,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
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
                        const SizedBox(width: 8),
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
                                Text(
                                  tr(context, rangeLabel),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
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
            );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(tr(context, 'Poise AI')),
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
      body: body,
    );
  }

  Widget _emptyView(AppPalette p, bool hasKey, int windowDays) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
    children: [
      if (!hasKey)
        Card(
          margin: const EdgeInsets.only(bottom: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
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
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 5),
            Text(
              widget.data.allRecords.isEmpty
                  ? tr(context, '还没有体重记录，也可以先和 AI 聊聊减脂或健康习惯。')
                  : tr(
                    context,
                    '已准备好近 $_range 天共 $windowDays 天记录，点击下方问题或直接提问：',
                  ),
              style: TextStyle(fontSize: 12, height: 1.4, color: p.secondary),
            ),
          ],
        ),
      ),
      for (var i = 0; i < _starterPrompts.length; i++)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: p.line, width: .6),
          ),
          child: InkWell(
            key: ValueKey('ai-starter-$i'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _sendText(tr(context, _starterPrompts[i])),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.chat_bubble_text,
                    size: 16,
                    color: p.accentColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr(context, _starterPrompts[i]),
                      style: const TextStyle(fontSize: 13.5),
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
      final thumbs = _sentImageThumbs[msg.id];
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.accentColor,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (thumbs != null && thumbs.isNotEmpty) ...[
                if (thumbs.length == 1)
                  GestureDetector(
                    onTap: () => showMemoryPhotoViewer(context, images: thumbs),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 180,
                          maxHeight: 160,
                        ),
                        child: Image.memory(thumbs.first, fit: BoxFit.cover),
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      for (var i = 0; i < thumbs.length; i++)
                        GestureDetector(
                          onTap:
                              () => showMemoryPhotoViewer(
                                context,
                                images: thumbs,
                                initialIndex: i,
                              ),
                          child: SizedBox(
                            width: 72,
                            height: 72,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.memory(
                                      thumbs[i],
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4.5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: .65),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${i + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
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
                if (msg.text.isNotEmpty) const SizedBox(height: 8),
              ] else if (msg.hasImage) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.onAccent.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.photo, size: 12, color: p.onAccent),
                      const SizedBox(width: 4),
                      Text(
                        msg.imageCount > 1
                            ? tr(context, '已附 ${msg.imageCount} 张照片')
                            : tr(context, '已附照片'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: p.onAccent,
                        ),
                      ),
                    ],
                  ),
                ),
                if (msg.text.isNotEmpty) const SizedBox(height: 6),
              ],
              if (msg.text.isNotEmpty)
                SelectableText(
                  msg.text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: p.onAccent,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final isStreamingThis = isLast && _streaming;
    final parsed = parseAiMessageContent(msg.text, isStreaming: isStreamingThis);
    final waitingFirstToken =
        isStreamingThis &&
        parsed.visibleText.isEmpty &&
        !parsed.hasPendingActionsBlock &&
        !parsed.hasPendingChartsBlock &&
        !parsed.hasPendingFoodBlock;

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
            else ...[
              if (parsed.visibleText.isNotEmpty)
                SelectionArea(
                  child: _SimpleMarkdownText(
                    text: parsed.visibleText,
                    color:
                        msg.isError
                            ? Theme.of(context).colorScheme.error
                            : p.text,
                  ),
                ),
              if (isStreamingThis && parsed.hasPendingChartsBlock) ...[
                if (parsed.visibleText.isNotEmpty) const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.accentColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr(context, '正在生成数据图表…'),
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ),
                  ],
                ),
              ],
              if (!isStreamingThis && parsed.charts.isNotEmpty) ...[
                for (var i = 0; i < parsed.charts.length; i++) ...[
                  if (parsed.visibleText.isNotEmpty || i > 0)
                    const SizedBox(height: 10),
                  AiChartCard(
                    spec: parsed.charts[i],
                    data: widget.data,
                    fallbackRangeDays: msg.rangeDays,
                    aiService: _service,
                    onSavePng: _handleSaveChartPng,
                    onSharePng: _handleShareChartPng,
                    onSavePngBatch: _handleSaveChartPngBatch,
                    onSharePngBatch: _handleShareChartPngBatch,
                  ),
                ],
              ],
              if (isStreamingThis && parsed.hasPendingActionsBlock) ...[
                if (parsed.visibleText.isNotEmpty) const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.accentColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr(context, '正在整理可添加的日程与闹钟…'),
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ),
                  ],
                ),
              ],
              if (!isStreamingThis && parsed.actions.isNotEmpty) ...[
                if (parsed.visibleText.isNotEmpty) const SizedBox(height: 10),
                _actionsConfirmationCard(p, msg, parsed.actions),
              ],
              if (isStreamingThis && parsed.hasPendingFoodBlock) ...[
                if (parsed.visibleText.isNotEmpty) const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.accentColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr(context, '正在整理餐食记录…'),
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ),
                  ],
                ),
              ],
              if (!isStreamingThis && parsed.foodLogs.isNotEmpty) ...[
                for (var i = 0; i < parsed.foodLogs.length; i++) ...[
                  if (parsed.visibleText.isNotEmpty ||
                      parsed.actions.isNotEmpty ||
                      i > 0)
                    const SizedBox(height: 10),
                  _foodLogConfirmationCard(p, msg, parsed.foodLogs[i]),
                ],
              ],
            ],
            if (!waitingFirstToken && !isStreamingThis) ...[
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
                        final copyText =
                            parsed.visibleText.isNotEmpty
                                ? parsed.visibleText
                                : msg.text;
                        await Clipboard.setData(ClipboardData(text: copyText));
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

  Widget _actionsConfirmationCard(
    AppPalette p,
    AiChatMessage msg,
    List<AiScheduleAction> actions,
  ) {
    final english = isEnglish(context);
    final calendarEvents = actions.where((a) => a.isCalendarEvent).toList();
    final alarms = actions.where((a) => a.isAlarm).toList();
    final deselected = _deselectedActions[msg.id] ?? const <String>{};
    final pendingCalendar =
        calendarEvents
            .where((ev) => !msg.actionStatuses.containsKey(ev.id))
            .toList();
    final selectedPendingCalendar =
        pendingCalendar.where((ev) => !deselected.contains(ev.id)).toList();
    final allDone = actions.every((a) => msg.actionStatuses.containsKey(a.id));
    final showCalendarFallback = _calendarFallbackMessages.contains(msg.id);
    final calendarBusy = _busyActionKeys.contains('cal:${msg.id}');

    final headerTitle =
        calendarEvents.isNotEmpty && alarms.isNotEmpty
            ? '日程与闹钟建议'
            : calendarEvents.isNotEmpty
            ? '系统日历建议'
            : '系统闹钟建议';

    String statusLabel(AiScheduleAction action, String status) {
      if (action.isAlarm) {
        return status == 'opened' ? '已打开时钟' : '已设闹钟';
      }
      if (status == 'opened') return '已打开日历';
      if (status == 'exported') return '已导出 .ics';
      return '已加入日历';
    }

    return Container(
      key: ValueKey('ai-actions-card-${msg.id}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: p.background.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line, width: .7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                calendarEvents.isNotEmpty
                    ? CupertinoIcons.calendar_badge_plus
                    : CupertinoIcons.alarm,
                size: 15,
                color: p.accentColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(context, headerTitle),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color:
                      allDone
                          ? p.accentColor.withValues(alpha: .16)
                          : p.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color:
                        allDone
                            ? p.accentColor.withValues(alpha: .4)
                            : p.line,
                    width: .6,
                  ),
                ),
                child: Text(
                  tr(context, allDone ? '已处理' : '需确认'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: allDone ? p.accentColor : p.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < calendarEvents.length; i++) ...[
            if (i > 0) Divider(height: 12, thickness: .5, color: p.line),
            Builder(
              builder: (_) {
                final ev = calendarEvents[i];
                final status = msg.actionStatuses[ev.id];
                final done = status != null;
                final selected = !done && !deselected.contains(ev.id);
                final openBusy = _busyActionKeys.contains(
                  'open:${msg.id}:${ev.id}',
                );
                return InkWell(
                  key: ValueKey('ai-action-row-${msg.id}-${ev.id}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap:
                      done
                          ? null
                          : () => _toggleActionSelected(msg.id, ev.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            done
                                ? CupertinoIcons.check_mark_circled_solid
                                : selected
                                ? CupertinoIcons.checkmark_square_fill
                                : CupertinoIcons.square,
                            size: 18,
                            color:
                                done || selected ? p.accentColor : p.secondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text.rich(
                                TextSpan(
                                  children: [
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 6,
                                        ),
                                        child: _actionTypeBadge(
                                          p,
                                          tr(context, '日程'),
                                        ),
                                      ),
                                    ),
                                    TextSpan(
                                      text: ev.title,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.text,
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                ev.scheduleSummary(english: english),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.secondary,
                                ),
                              ),
                              if (ev.note.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  ev.note,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.secondary.withValues(alpha: .85),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (done) ...[
                          const SizedBox(width: 6),
                          Text(
                            tr(context, statusLabel(ev, status)),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.accentColor,
                            ),
                          ),
                        ] else if (showCalendarFallback) ...[
                          const SizedBox(width: 6),
                          TextButton(
                            key: ValueKey('ai-open-calendar-${msg.id}-${ev.id}'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed:
                                openBusy
                                    ? null
                                    : () => _openSingleCalendarEvent(msg, ev),
                            child: Text(
                              tr(context, '打开日历'),
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          if (pendingCalendar.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: ValueKey('ai-confirm-calendar-${msg.id}'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                ),
                onPressed:
                    selectedPendingCalendar.isEmpty || calendarBusy
                        ? null
                        : () => _confirmCalendarEvents(
                          msg,
                          selectedPendingCalendar,
                        ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (calendarBusy)
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.onAccent,
                          ),
                        )
                      else
                        const Icon(
                          CupertinoIcons.calendar_badge_plus,
                          size: 16,
                        ),
                      const SizedBox(width: 6),
                      Text(
                        calendarBusy
                            ? tr(context, '添加中…')
                            : selectedPendingCalendar.length <= 1
                            ? tr(context, '确认添加到系统日历')
                            : tr(
                              context,
                              '确认添加到系统日历 (${selectedPendingCalendar.length})',
                            ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (calendarEvents.isNotEmpty && alarms.isNotEmpty)
            Divider(height: 18, thickness: .6, color: p.line),
          for (var i = 0; i < alarms.length; i++) ...[
            if (i > 0) Divider(height: 12, thickness: .5, color: p.line),
            Builder(
              builder: (_) {
                final alarm = alarms[i];
                final status = msg.actionStatuses[alarm.id];
                final done = status != null;
                final alarmBusy = _busyActionKeys.contains(
                  'alarm:${msg.id}:${alarm.id}',
                );
                return Padding(
                  key: ValueKey('ai-action-row-${msg.id}-${alarm.id}'),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(
                              done
                                  ? CupertinoIcons.check_mark_circled_solid
                                  : CupertinoIcons.alarm,
                              size: 18,
                              color: p.accentColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: _actionTypeBadge(
                                            p,
                                            tr(context, '闹钟'),
                                          ),
                                        ),
                                      ),
                                      TextSpan(
                                        text: alarm.title,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: p.text,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  alarm.scheduleSummary(english: english),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (done) ...[
                            const SizedBox(width: 6),
                            Text(
                              tr(context, statusLabel(alarm, status)),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: p.accentColor,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!done) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            key: ValueKey(
                              'ai-confirm-alarm-${msg.id}-${alarm.id}',
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              side: BorderSide(
                                color: p.accentColor.withValues(alpha: .55),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed:
                                alarmBusy
                                    ? null
                                    : () => _confirmAlarm(msg, alarm),
                            icon: Icon(
                              CupertinoIcons.alarm,
                              size: 13,
                              color: p.accentColor,
                            ),
                            label: Text(
                              tr(context, '设闹钟'),
                              style: TextStyle(
                                fontSize: 12,
                                color: p.accentColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionTypeBadge(AppPalette p, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: p.accentColor.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: p.accentColor,
      ),
    ),
  );

  Widget _foodLogConfirmationCard(
    AppPalette p,
    AiChatMessage msg,
    AiFoodLogBatch batch,
  ) {
    final batchKey = '${msg.id}:${batch.id}';
    final statusKey = 'food:${batch.id}';
    final isSaved = msg.actionStatuses[statusKey] == 'saved';
    final isBusy = _busyActionKeys.contains(batchKey);
    final selectedMeal = _foodMealOverrides[batchKey] ?? batch.meal;
    final deselected = _deselectedFoodIndices[batchKey] ?? const <int>{};
    final targetDate = batch.resolveDate(now: msg.createdAt);
    final canSave = widget.onSaveFoodEntries != null;

    String fmtAmount(FoodEntry e) {
      final a =
          e.amount == e.amount.roundToDouble()
              ? e.amount.round().toString()
              : e.amount.toStringAsFixed(1);
      return '$a ${e.unit}';
    }

    Future<void> handleSave() async {
      if (!canSave || isBusy || isSaved) return;
      final selectedItems = <FoodEntry>[
        for (var i = 0; i < batch.items.length; i++)
          if (!deselected.contains(i))
            batch.items[i].copyWith(
              meal: selectedMeal,
              id:
                  'ai-chat-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}-$i',
            ),
      ];
      if (selectedItems.isEmpty) {
        _showMessage('请至少勾选一项食物。');
        return;
      }
      setState(() => _busyActionKeys.add(batchKey));
      var ok = false;
      try {
        var savedPhotoIds = const <String>[];
        final msgIdx = _messages.indexWhere((m) => m.id == msg.id);
        if (msgIdx > 0) {
          for (var k = msgIdx - 1; k >= 0; k--) {
            final prev = _messages[k];
            if (prev.role == 'user') {
              final photoList = _sentImageThumbs[prev.id];
              if (photoList != null && photoList.isNotEmpty) {
                savedPhotoIds = await MealPhotoStore.instance.savePhotos(
                  photoList,
                );
              }
              break;
            }
          }
        }
        final entriesToSave =
            savedPhotoIds.isEmpty
                ? selectedItems
                : selectedItems
                    .map((e) => e.copyWith(photoIds: savedPhotoIds))
                    .toList();
        ok = await widget.onSaveFoodEntries!(targetDate, entriesToSave);
      } catch (_) {
        ok = false;
      } finally {
        if (mounted) {
          setState(() => _busyActionKeys.remove(batchKey));
        }
      }
      if (!mounted) return;
      if (ok) {
        await _recordActionStatuses(msg.id, {statusKey: 'saved'});
        _showMessage('已写入饮食记录');
      } else {
        _showMessage('保存失败，请重试');
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line, width: .7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.restaurant_rounded, size: 15, color: p.accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(context, 'AI 餐食记录'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: p.accentColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  dateLabel(targetDate),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: p.accentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final m in MealType.values)
                ChoiceChip(
                  label: Text(tr(context, m.label)),
                  selected: selectedMeal == m,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  labelStyle: const TextStyle(fontSize: 11),
                  onSelected:
                      isSaved || isBusy
                          ? null
                          : (_) => setState(
                            () => _foodMealOverrides[batchKey] = m,
                          ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < batch.items.length; i++) ...[
            Builder(
              builder: (_) {
                final item = batch.items[i];
                final checked = !deselected.contains(i);
                final macroParts = <String>[
                  if (item.protein != null)
                    tr(context, '蛋白 ${item.protein!.round()} g'),
                  if (item.carbs != null)
                    tr(context, '碳水 ${item.carbs!.round()} g'),
                  if (item.fat != null)
                    tr(context, '脂肪 ${item.fat!.round()} g'),
                ];
                final confColor = switch (item.confidence) {
                  'high' => p.greenAccent,
                  'low' => p.warmAccent,
                  _ => p.accentColor,
                };
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: checked,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged:
                              isSaved || isBusy
                                  ? null
                                  : (_) => setState(() {
                                    final s = _deselectedFoodIndices
                                        .putIfAbsent(batchKey, () => <int>{});
                                    if (!s.add(i)) s.remove(i);
                                  }),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  item.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: p.text,
                                  ),
                                ),
                                Text(
                                  fmtAmount(item),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.secondary,
                                  ),
                                ),
                                if (item.kcal != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.accentColor.withValues(
                                        alpha: .14,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${item.kcal!.round()} kcal',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.accentColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (macroParts.isNotEmpty ||
                                item.confidence.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 2,
                                  children: [
                                    if (macroParts.isNotEmpty)
                                      Text(
                                        macroParts.join(' · '),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.secondary,
                                        ),
                                      ),
                                    Text(
                                      tr(
                                        context,
                                        item.confidence == 'high'
                                            ? '置信度高'
                                            : item.confidence == 'low'
                                            ? '请核对份量'
                                            : '置信度中',
                                      ),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: confColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (item.note.isNotEmpty)
                              Text(
                                item.note,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.secondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (batch.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text(
                batch.notes,
                style: TextStyle(fontSize: 11, color: p.secondary),
              ),
            ),
          const SizedBox(height: 6),
          if (isSaved)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  CupertinoIcons.checkmark_circle_fill,
                  size: 16,
                  color: p.greenAccent,
                ),
                const SizedBox(width: 6),
                Text(
                  tr(context, '已写入饮食记录'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.greenAccent,
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: ValueKey('ai-chat-food-save-${batch.id}'),
                onPressed: (!canSave || isBusy) ? null : handleSave,
                icon:
                    isBusy
                        ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.onAccent,
                          ),
                        )
                        : const Icon(CupertinoIcons.checkmark_alt, size: 16),
                label: Text(tr(context, '确认写入饮食记录')),
              ),
            ),
        ],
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
      bottom: !widget.embedded,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_attachedPhotos.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.raised,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_attachedPhotos.length == 1)
                      Row(
                        children: [
                          GestureDetector(
                            onTap:
                                () => showMemoryPhotoViewer(
                                  context,
                                  images:
                                      _attachedPhotos
                                          .map((e) => e.bytes)
                                          .toList(),
                                ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                _attachedPhotos.first.bytes,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _attachedPhotos.first.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: p.text),
                                ),
                                if (_attachedPhotos.first.compressed) ...[
                                  const SizedBox(height: 3),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.greenAccent.withValues(
                                        alpha: .14,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      tr(context, '已自动压缩'),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: p.greenAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: tr(context, '移除照片'),
                            onPressed: _streaming ? null : _clearAttachedPhoto,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              CupertinoIcons.xmark_circle,
                              size: 18,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      SizedBox(
                        height: 58,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _attachedPhotos.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final ph = _attachedPhotos[i];
                            return SizedBox(
                              width: 56,
                              height: 58,
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: 0,
                                    bottom: 0,
                                    child: GestureDetector(
                                      onTap:
                                          () => showMemoryPhotoViewer(
                                            context,
                                            images:
                                                _attachedPhotos
                                                    .map((e) => e.bytes)
                                                    .toList(),
                                            initialIndex: i,
                                          ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.memory(
                                          ph.bytes,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 3,
                                    bottom: 3,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: .65,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        '${i + 1}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!_streaming)
                                    Positioned(
                                      right: 2,
                                      top: 0,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        onTap: () => _removeAttachedPhotoAt(i),
                                        child: Container(
                                          width: 18,
                                          height: 18,
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: .68,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            CupertinoIcons.xmark,
                                            size: 10,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(
                                context,
                                '已选 ${_attachedPhotos.length}/$kMaxMealPhotos 张 · 按顺序识别（吃前吃后对比请说明）',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.secondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _streaming ? null : _clearAttachedPhoto,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              tr(context, '清空照片'),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  key: const ValueKey('ai-chat-pick-photo'),
                  tooltip: tr(context, '添加食物照片'),
                  onPressed:
                      (_streaming ||
                              _pickingPhoto ||
                              _attachedPhotos.length >= kMaxMealPhotos)
                          ? null
                          : _pickChatPhoto,
                  style: IconButton.styleFrom(
                    fixedSize: const Size(34, 34),
                    minimumSize: const Size(34, 34),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    CupertinoIcons.photo,
                    size: 19,
                    color: p.secondary,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    key: const ValueKey('ai-chat-input'),
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 4,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      color: p.text,
                    ),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendText(),
                    decoration: InputDecoration(
                      hintText: tr(
                        context,
                        hasKey
                            ? '问趋势、发照片记餐，或设提醒…'
                            : '先配置 API Key 后开始对话…',
                      ),
                      hintMaxLines: 1,
                      hintStyle: TextStyle(
                        fontSize: 13.5,
                        overflow: TextOverflow.ellipsis,
                        color: p.secondary.withValues(
                          alpha:
                              Theme.of(context).brightness == Brightness.dark
                                  ? .55
                                  : .65,
                        ),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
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
                        fixedSize: const Size(34, 34),
                        minimumSize: const Size(34, 34),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _stopStreaming,
                      icon: const Icon(CupertinoIcons.stop_fill, size: 15),
                    )
                    : IconButton.filled(
                      key: const ValueKey('ai-chat-send'),
                      tooltip: tr(context, '发送'),
                      style: IconButton.styleFrom(
                        fixedSize: const Size(34, 34),
                        minimumSize: const Size(34, 34),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: p.accentColor,
                        foregroundColor: p.onAccent,
                      ),
                      onPressed: () => _sendText(),
                      icon: const Icon(CupertinoIcons.arrow_up, size: 16),
                    ),
              ],
            ),
            const SizedBox(height: 4),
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
