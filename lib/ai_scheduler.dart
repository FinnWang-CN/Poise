import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'ai_actions.dart';

enum AiScheduleOutcome {
  added,
  openedSystemUi,
  exportedIcs,
  permissionDenied,
  noCalendarAccount,
  unsupportedPlatform,
  failed,
}

class AiScheduleExecutionResult {
  final AiScheduleOutcome outcome;
  final int succeededCount;
  final String? icsContent;
  final String? detail;

  const AiScheduleExecutionResult({
    required this.outcome,
    this.succeededCount = 0,
    this.icsContent,
    this.detail,
  });

  bool get isSuccess =>
      outcome == AiScheduleOutcome.added ||
      outcome == AiScheduleOutcome.openedSystemUi ||
      outcome == AiScheduleOutcome.exportedIcs;
}

abstract class AiScheduler {
  Future<AiScheduleExecutionResult> addCalendarEvents(
    List<AiScheduleAction> events, {
    DateTime? now,
  });

  Future<AiScheduleExecutionResult> openCalendarEvent(
    AiScheduleAction event, {
    DateTime? now,
  });

  Future<AiScheduleExecutionResult> setAlarm(AiScheduleAction alarm);

  Future<AiScheduleExecutionResult> saveChartImage(
    Uint8List pngBytes,
    String fileName,
  );

  Future<AiScheduleExecutionResult> shareChartImage(
    Uint8List pngBytes,
    String fileName, {
    String? title,
    String? text,
  });

  Future<AiScheduleExecutionResult> shareChartImages(
    List<({Uint8List bytes, String fileName})> images, {
    String? title,
    String? text,
  });

  Future<AiScheduleExecutionResult> shareTextFile(
    String content,
    String fileName, {
    String mimeType = 'text/csv',
    String? title,
  });
}

class PlatformAiScheduler implements AiScheduler {
  static const MethodChannel _channel = MethodChannel(
    'com.qingheng.bodylog/scheduler',
  );

  const PlatformAiScheduler();

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<AiScheduleExecutionResult> addCalendarEvents(
    List<AiScheduleAction> events, {
    DateTime? now,
  }) async {
    final calendarEvents = events.where((e) => e.isCalendarEvent).toList();
    if (calendarEvents.isEmpty) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: '没有可添加的日程。',
      );
    }

    if (!_isMobile) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.exportedIcs,
        succeededCount: calendarEvents.length,
        icsContent: buildIcsCalendar(calendarEvents, now: now),
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'addCalendarEvents',
        {
          'events': [
            for (final ev in calendarEvents)
              ev.toCalendarChannelMap(now: now),
          ],
        },
      );
      final status = raw?['status']?.toString() ?? '';
      final addedCount = (raw?['addedCount'] as num?)?.toInt() ?? 0;
      switch (status) {
        case 'added':
          return AiScheduleExecutionResult(
            outcome: AiScheduleOutcome.added,
            succeededCount: addedCount > 0 ? addedCount : calendarEvents.length,
          );
        case 'opened_ui':
          return const AiScheduleExecutionResult(
            outcome: AiScheduleOutcome.openedSystemUi,
            succeededCount: 1,
          );
        case 'permission_denied':
          return const AiScheduleExecutionResult(
            outcome: AiScheduleOutcome.permissionDenied,
          );
        case 'no_calendar':
          return const AiScheduleExecutionResult(
            outcome: AiScheduleOutcome.noCalendarAccount,
          );
        default:
          return AiScheduleExecutionResult(
            outcome: AiScheduleOutcome.failed,
            detail: raw?['error']?.toString(),
          );
      }
    } on MissingPluginException {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.exportedIcs,
        succeededCount: calendarEvents.length,
        icsContent: buildIcsCalendar(calendarEvents, now: now),
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> openCalendarEvent(
    AiScheduleAction event, {
    DateTime? now,
  }) async {
    if (!event.isCalendarEvent) {
      return const AiScheduleExecutionResult(outcome: AiScheduleOutcome.failed);
    }

    if (!_isMobile) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.exportedIcs,
        succeededCount: 1,
        icsContent: buildIcsCalendar([event], now: now),
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'openCalendarInsert',
        event.toCalendarChannelMap(now: now),
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'opened_ui') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.openedSystemUi,
          succeededCount: 1,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.exportedIcs,
        succeededCount: 1,
        icsContent: buildIcsCalendar([event], now: now),
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> setAlarm(AiScheduleAction alarm) async {
    if (!alarm.isAlarm) {
      return const AiScheduleExecutionResult(outcome: AiScheduleOutcome.failed);
    }

    if (!_isAndroid) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'setAlarm',
        alarm.toAlarmChannelMap(skipUi: true),
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'set') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.added,
          succeededCount: 1,
        );
      }
      if (status == 'opened_ui') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.openedSystemUi,
          succeededCount: 1,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> saveChartImage(
    Uint8List pngBytes,
    String fileName,
  ) async {
    if (pngBytes.isEmpty) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: 'Empty image bytes',
      );
    }
    if (!_isMobile) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'saveImageToGallery',
        {'bytes': pngBytes, 'fileName': fileName},
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'saved') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.added,
          succeededCount: 1,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> shareChartImage(
    Uint8List pngBytes,
    String fileName, {
    String? title,
    String? text,
  }) async {
    if (pngBytes.isEmpty) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: 'Empty image bytes',
      );
    }
    if (!_isMobile) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'shareImage',
        {
          'bytes': pngBytes,
          'fileName': fileName,
          if (title != null && title.isNotEmpty) 'title': title,
          if (text != null && text.isNotEmpty) 'text': text,
        },
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'shared') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.openedSystemUi,
          succeededCount: 1,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> shareChartImages(
    List<({Uint8List bytes, String fileName})> images, {
    String? title,
    String? text,
  }) async {
    final valid =
        images.where((e) => e.bytes.isNotEmpty).toList(growable: false);
    if (valid.isEmpty) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: 'Empty image list',
      );
    }
    if (valid.length == 1) {
      return shareChartImage(
        valid.first.bytes,
        valid.first.fileName,
        title: title,
        text: text,
      );
    }
    if (!_isMobile) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'shareImages',
        {
          'images': [
            for (final item in valid)
              {'bytes': item.bytes, 'fileName': item.fileName},
          ],
          if (title != null && title.isNotEmpty) 'title': title,
          if (text != null && text.isNotEmpty) 'text': text,
        },
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'shared') {
        return AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.openedSystemUi,
          succeededCount: valid.length,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }

  @override
  Future<AiScheduleExecutionResult> shareTextFile(
    String content,
    String fileName, {
    String mimeType = 'text/csv',
    String? title,
  }) async {
    if (content.isEmpty) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: 'Empty file content',
      );
    }
    if (!_isMobile) {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'shareTextFile',
        {
          'content': content,
          'fileName': fileName,
          'mimeType': mimeType,
          if (title != null && title.isNotEmpty) 'title': title,
        },
      );
      final status = raw?['status']?.toString() ?? '';
      if (status == 'shared') {
        return const AiScheduleExecutionResult(
          outcome: AiScheduleOutcome.openedSystemUi,
          succeededCount: 1,
        );
      }
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return const AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.unsupportedPlatform,
      );
    } on PlatformException catch (e) {
      return AiScheduleExecutionResult(
        outcome: AiScheduleOutcome.failed,
        detail: e.message,
      );
    }
  }
}
