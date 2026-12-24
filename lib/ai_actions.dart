import 'dart:convert';
import 'dart:math' as math;
import 'ai_chart.dart';
import 'nutrition_core.dart';

class AiFoodLogBatch {
  final String id;
  final String? date; // YYYY-MM-DD (optional)
  final MealType meal;
  final List<FoodEntry> items;
  final String notes;

  const AiFoodLogBatch({
    required this.id,
    this.date,
    required this.meal,
    required this.items,
    this.notes = '',
  });

  DateTime resolveDate({DateTime? now}) {
    final base = now ?? DateTime.now();
    final parsed = _parseDateOnly(date);
    if (parsed != null) return parsed;
    return DateTime(base.year, base.month, base.day);
  }
}

enum AiScheduleActionType { calendarEvent, alarm }

class AiScheduleAction {
  final String id;
  final AiScheduleActionType type;
  final String title;
  final String note;
  final String? date; // YYYY-MM-DD (optional)
  final int hour;
  final int minute;
  final int durationMinutes;
  final int reminderMinutes;
  final List<int> repeatDays; // ISO weekday 1 (Mon) .. 7 (Sun)
  final int? repeatWeeks;

  const AiScheduleAction({
    required this.id,
    required this.type,
    required this.title,
    this.note = '',
    this.date,
    required this.hour,
    required this.minute,
    this.durationMinutes = 45,
    this.reminderMinutes = 15,
    this.repeatDays = const [],
    this.repeatWeeks,
  });

  bool get isCalendarEvent => type == AiScheduleActionType.calendarEvent;
  bool get isAlarm => type == AiScheduleActionType.alarm;

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  DateTime resolveStartDateTime({DateTime? now}) {
    final base = now ?? DateTime.now();
    final parsedDate = _parseDateOnly(date);
    if (parsedDate != null) {
      return DateTime(
        parsedDate.year,
        parsedDate.month,
        parsedDate.day,
        hour,
        minute,
      );
    }

    if (repeatDays.isNotEmpty) {
      final allowed = repeatDays.toSet();
      for (var offset = 0; offset <= 7; offset++) {
        final candidateDay = DateTime(base.year, base.month, base.day + offset);
        if (!allowed.contains(candidateDay.weekday)) continue;
        final candidate = DateTime(
          candidateDay.year,
          candidateDay.month,
          candidateDay.day,
          hour,
          minute,
        );
        if (offset > 0 || !candidate.isBefore(base)) {
          return candidate;
        }
      }
    }

    final todayCandidate = DateTime(
      base.year,
      base.month,
      base.day,
      hour,
      minute,
    );
    if (todayCandidate.isBefore(base)) {
      return DateTime(base.year, base.month, base.day + 1, hour, minute);
    }
    return todayCandidate;
  }

  DateTime resolveEndDateTime({DateTime? now}) =>
      resolveStartDateTime(now: now).add(Duration(minutes: durationMinutes));

  String endTimeLabel({DateTime? now}) {
    final end = resolveEndDateTime(now: now);
    return '${end.hour.toString().padLeft(2, '0')}:${end.minute.toString().padLeft(2, '0')}';
  }

  String? buildRRule() {
    if (repeatDays.isEmpty) return null;
    const codes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final byDay = [for (final d in repeatDays) codes[d - 1]];
    final buffer = StringBuffer();
    if (repeatDays.length == 7) {
      buffer.write('FREQ=DAILY');
    } else {
      buffer.write('FREQ=WEEKLY;BYDAY=${byDay.join(',')}');
    }
    if (repeatWeeks != null && repeatWeeks! > 0) {
      final count = repeatDays.length * repeatWeeks!;
      buffer.write(';COUNT=$count');
    }
    return buffer.toString();
  }

  String repeatSummary({required bool english}) {
    if (repeatDays.isEmpty) {
      return english ? 'One-time' : '仅一次';
    }
    if (repeatDays.length == 7) {
      return english ? 'Every day' : '每天';
    }
    if (_listEquals(repeatDays, const [1, 2, 3, 4, 5])) {
      return english ? 'Weekdays' : '工作日';
    }
    if (_listEquals(repeatDays, const [6, 7])) {
      return english ? 'Weekends' : '周末';
    }
    if (english) {
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return 'Every ${repeatDays.map((d) => names[d - 1]).join(', ')}';
    }
    const names = ['一', '二', '三', '四', '五', '六', '日'];
    return '每周${repeatDays.map((d) => names[d - 1]).join('、')}';
  }

  String scheduleSummary({required bool english, DateTime? now}) {
    final repeat = repeatSummary(english: english);
    if (isAlarm) {
      return '$timeLabel · $repeat';
    }
    final start = resolveStartDateTime(now: now);
    final end = endTimeLabel(now: now);
    final datePart =
        english
            ? '${_enMonth(start.month)} ${start.day}'
            : '${start.month}月${start.day}日';
    final parts = <String>[
      if (repeatDays.isEmpty || date != null) '$datePart $timeLabel–$end'
      else '$timeLabel–$end',
      if (repeatDays.isNotEmpty) repeat,
      if (reminderMinutes > 0)
        english ? '${reminderMinutes}m alert' : '提前 $reminderMinutes 分钟提醒',
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toCalendarChannelMap({DateTime? now}) {
    final start = resolveStartDateTime(now: now);
    final end = start.add(Duration(minutes: durationMinutes));
    final rrule = buildRRule();
    return {
      'id': id,
      'title': title,
      'description': note,
      'startMillis': start.millisecondsSinceEpoch,
      'endMillis': end.millisecondsSinceEpoch,
      'durationMinutes': durationMinutes,
      'reminderMinutes': reminderMinutes,
      if (rrule != null) 'rrule': rrule,
    };
  }

  Map<String, dynamic> toAlarmChannelMap({bool skipUi = true}) => {
    'id': id,
    'hour': hour,
    'minute': minute,
    'message': title,
    'days': repeatDays,
    'skipUi': skipUi,
  };
}

class ParsedAiMessage {
  final String visibleText;
  final List<AiScheduleAction> actions;
  final List<AiChartSpec> charts;
  final List<AiFoodLogBatch> foodLogs;
  final bool hasPendingActionsBlock;
  final bool hasPendingChartsBlock;
  final bool hasPendingFoodBlock;

  const ParsedAiMessage({
    required this.visibleText,
    required this.actions,
    this.charts = const [],
    this.foodLogs = const [],
    this.hasPendingActionsBlock = false,
    this.hasPendingChartsBlock = false,
    this.hasPendingFoodBlock = false,
  });
}

final _closedActionFencePattern = RegExp(
  r'```\s*poise-actions\b[^\n]*\r?\n([\s\S]*?)```',
  caseSensitive: false,
);

final _closedChartFencePattern = RegExp(
  r'```\s*poise-charts\b[^\n]*\r?\n([\s\S]*?)```',
  caseSensitive: false,
);

final _closedFoodFencePattern = RegExp(
  r'```\s*poise-foods?\b[^\n]*\r?\n([\s\S]*?)```',
  caseSensitive: false,
);

final _openPoiseFencePattern = RegExp(
  r'```\s*poise(?:-(actions?|charts?|foods?))?\b[\s\S]*$',
  caseSensitive: false,
);

ParsedAiMessage parseAiMessageContent(String raw, {bool isStreaming = false}) {
  if (raw.isEmpty) {
    return const ParsedAiMessage(visibleText: '', actions: []);
  }

  final actions = <AiScheduleAction>[];
  final charts = <AiChartSpec>[];
  final foodLogs = <AiFoodLogBatch>[];

  var visible = raw.replaceAllMapped(_closedActionFencePattern, (match) {
    final body = match.group(1)?.trim() ?? '';
    actions.addAll(_parseActionsJson(body, startIndex: actions.length));
    return '';
  });

  visible = visible.replaceAllMapped(_closedChartFencePattern, (match) {
    final body = match.group(1)?.trim() ?? '';
    charts.addAll(parseChartsJson(body, startIndex: charts.length));
    return '';
  });

  visible = visible.replaceAllMapped(_closedFoodFencePattern, (match) {
    final body = match.group(1)?.trim() ?? '';
    final parsed = _parseFoodLogJson(body, index: foodLogs.length);
    if (parsed != null) foodLogs.add(parsed);
    return '';
  });

  var hasPendingActions = false;
  var hasPendingCharts = false;
  var hasPendingFood = false;

  // Handle unclosed poise fences (either still streaming or truncated output).
  while (true) {
    final openMatch = _openPoiseFencePattern.firstMatch(visible);
    if (openMatch == null) break;
    final tagKind = (openMatch.group(1) ?? '').toLowerCase();
    final isChartTag = tagKind.startsWith('chart');
    final isFoodTag = tagKind.startsWith('food');
    if (isStreaming) {
      if (isChartTag) {
        hasPendingCharts = true;
      } else if (isFoodTag) {
        hasPendingFood = true;
      } else {
        hasPendingActions = true;
      }
      visible = visible.substring(0, openMatch.start);
      break;
    }
    final tail = visible.substring(openMatch.start);
    final newlineIdx = tail.indexOf('\n');
    if (newlineIdx == -1) break;
    final maybeJson = tail.substring(newlineIdx + 1).trim();
    if (isChartTag) {
      charts.addAll(parseChartsJson(maybeJson, startIndex: charts.length));
    } else if (isFoodTag) {
      final parsed = _parseFoodLogJson(maybeJson, index: foodLogs.length);
      if (parsed != null) foodLogs.add(parsed);
    } else {
      actions.addAll(_parseActionsJson(maybeJson, startIndex: actions.length));
    }
    visible = visible.substring(0, openMatch.start);
  }

  if (isStreaming && !hasPendingActions && !hasPendingCharts && !hasPendingFood) {
    // Hide partial opening fence like "```p" / "```poise-" at the very end while streaming.
    final partialFence = RegExp(
      r'```\s*p(?:o(?:i(?:s(?:e(?:-(?:a(?:c(?:t(?:i(?:o(?:n(?:s)?)?)?)?)?)?|c(?:h(?:a(?:r(?:t(?:s)?)?)?)?)?|f(?:o(?:o(?:d(?:s)?)?)?)?))?)?)?)?)?$',
      caseSensitive: false,
    ).firstMatch(visible);
    if (partialFence != null) {
      final matched = partialFence.group(0)?.toLowerCase() ?? '';
      if (matched.contains('-c')) {
        hasPendingCharts = true;
      } else if (matched.contains('-f')) {
        hasPendingFood = true;
      } else {
        hasPendingActions = true;
      }
      visible = visible.substring(0, partialFence.start);
    }
  }

  return ParsedAiMessage(
    visibleText: visible.trim(),
    actions: actions.length > 12 ? actions.sublist(0, 12) : actions,
    charts: charts.length > 3 ? charts.sublist(0, 3) : charts,
    foodLogs: foodLogs.length > 3 ? foodLogs.sublist(0, 3) : foodLogs,
    hasPendingActionsBlock: hasPendingActions,
    hasPendingChartsBlock: hasPendingCharts,
    hasPendingFoodBlock: hasPendingFood,
  );
}

MealType _parseMealType(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  return switch (v) {
    'breakfast' || '早餐' => MealType.breakfast,
    'lunch' || '午餐' => MealType.lunch,
    'dinner' || '晚餐' => MealType.dinner,
    'snack' || '加餐' || 'snacks' => MealType.snack,
    _ => MealType.snack,
  };
}

AiFoodLogBatch? _parseFoodLogJson(String raw, {required int index}) {
  if (raw.isEmpty) return null;
  dynamic decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    final objStart = raw.indexOf('{');
    final objEnd = raw.lastIndexOf('}');
    if (objStart != -1 && objEnd > objStart) {
      try {
        decoded = jsonDecode(raw.substring(objStart, objEnd + 1));
      } catch (_) {}
    }
  }
  if (decoded is! Map) return null;
  final map = Map<String, dynamic>.from(decoded);
  final meal = _parseMealType(map['meal']?.toString());
  final rawDate = map['date']?.toString().trim();
  final date =
      rawDate != null && _parseDateOnly(rawDate) != null ? rawDate : null;
  try {
    final draft = AiFoodDraft.fromModelText(jsonEncode(map), meal: meal);
    if (draft.items.isEmpty) return null;
    final idRaw = map['id']?.toString().trim();
    return AiFoodLogBatch(
      id: (idRaw != null && idRaw.isNotEmpty) ? idRaw : 'food-$index',
      date: date,
      meal: meal,
      items: draft.items,
      notes: draft.notes,
    );
  } catch (_) {
    return null;
  }
}

List<AiScheduleAction> _parseActionsJson(String raw, {int startIndex = 0}) {
  if (raw.isEmpty) return const [];
  dynamic decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    final objStart = raw.indexOf('{');
    final objEnd = raw.lastIndexOf('}');
    final arrStart = raw.indexOf('[');
    final arrEnd = raw.lastIndexOf(']');
    if (objStart != -1 && objEnd > objStart) {
      try {
        decoded = jsonDecode(raw.substring(objStart, objEnd + 1));
      } catch (_) {}
    }
    if (decoded == null && arrStart != -1 && arrEnd > arrStart) {
      try {
        decoded = jsonDecode(raw.substring(arrStart, arrEnd + 1));
      } catch (_) {}
    }
  }

  List<dynamic>? rawList;
  if (decoded is List) {
    rawList = decoded;
  } else if (decoded is Map<String, dynamic>) {
    if (decoded['actions'] is List) {
      rawList = decoded['actions'] as List;
    } else if (decoded['items'] is List) {
      rawList = decoded['items'] as List;
    } else if (decoded['type'] != null) {
      rawList = [decoded];
    }
  }
  if (rawList == null) return const [];

  final results = <AiScheduleAction>[];
  for (final item in rawList) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final parsed = _parseSingleAction(map, startIndex + results.length);
    if (parsed != null) {
      results.add(parsed);
      if (results.length >= 12) break;
    }
  }
  return results;
}

AiScheduleAction? _parseSingleAction(Map<String, dynamic> map, int index) {
  final rawType = (map['type']?.toString() ?? '').trim().toLowerCase();
  final AiScheduleActionType type;
  if (rawType == 'alarm' ||
      rawType == 'clock' ||
      rawType == 'set_alarm' ||
      rawType == 'reminder_alarm') {
    type = AiScheduleActionType.alarm;
  } else if (rawType == 'calendar_event' ||
      rawType == 'calendar' ||
      rawType == 'event' ||
      rawType == 'schedule') {
    type = AiScheduleActionType.calendarEvent;
  } else {
    return null;
  }

  final rawTitle =
      (map['title'] ?? map['label'] ?? map['message'] ?? '').toString().trim();
  if (rawTitle.isEmpty) return null;
  final title = rawTitle.length > 80 ? rawTitle.substring(0, 80) : rawTitle;

  final timePair = _parseHourMinute(map);
  if (timePair == null) return null;

  final rawDate = (map['date'] ?? map['startDate'])?.toString().trim();
  final validDate =
      rawDate != null && _parseDateOnly(rawDate) != null ? rawDate : null;

  final rawDuration =
      (map['durationMinutes'] ?? map['duration'] as dynamic);
  final durationMinutes =
      rawDuration is num
          ? rawDuration.round().clamp(5, 720)
          : (int.tryParse(rawDuration?.toString() ?? '')?.clamp(5, 720) ?? 45);

  final rawReminder =
      (map['reminderMinutes'] ?? map['reminder'] as dynamic);
  final reminderMinutes =
      rawReminder is num
          ? rawReminder.round().clamp(0, 1440)
          : (int.tryParse(rawReminder?.toString() ?? '')?.clamp(0, 1440) ?? 15);

  final repeatDays = _parseRepeatDays(
    map['repeatDays'] ?? map['days'] ?? map['weekdays'],
  );

  final rawWeeks = map['repeatWeeks'] ?? map['weeks'];
  int? repeatWeeks;
  if (rawWeeks is num && rawWeeks > 0) {
    repeatWeeks = math.min(52, rawWeeks.round());
  } else if (rawWeeks is String) {
    final parsed = int.tryParse(rawWeeks.trim());
    if (parsed != null && parsed > 0) {
      repeatWeeks = math.min(52, parsed);
    }
  }

  final rawNote =
      (map['note'] ?? map['description'] ?? '').toString().trim();
  final note = rawNote.length > 300 ? rawNote.substring(0, 300) : rawNote;

  return AiScheduleAction(
    id: 'act-$index',
    type: type,
    title: title,
    note: note,
    date: validDate,
    hour: timePair.$1,
    minute: timePair.$2,
    durationMinutes: durationMinutes,
    reminderMinutes: reminderMinutes,
    repeatDays: repeatDays,
    repeatWeeks: repeatWeeks,
  );
}

(int, int)? _parseHourMinute(Map<String, dynamic> map) {
  final rawHour = map['hour'];
  final rawMin = map['minute'];
  if (rawHour is num) {
    final h = rawHour.toInt();
    final m = rawMin is num ? rawMin.toInt() : 0;
    if (h >= 0 && h <= 23 && m >= 0 && m <= 59) return (h, m);
  }
  final rawTime =
      (map['time'] ?? map['startTime'] ?? map['at'] ?? '').toString().trim();
  final match = RegExp(r'^(\d{1,2})\s*[:：]\s*(\d{1,2})').firstMatch(rawTime);
  if (match != null) {
    final h = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    if (h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
      return (h, m);
    }
  }
  return null;
}

DateTime? _parseDateOnly(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(raw.trim());
  if (match == null) return null;
  final y = int.tryParse(match.group(1)!);
  final m = int.tryParse(match.group(2)!);
  final d = int.tryParse(match.group(3)!);
  if (y == null || m == null || d == null) return null;
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

List<int> _parseRepeatDays(dynamic raw) {
  if (raw == null) return const [];
  final set = <int>{};

  void addToken(dynamic token) {
    if (token is num) {
      final v = token.toInt();
      if (v >= 1 && v <= 7) set.add(v);
      return;
    }
    final text = token.toString().trim().toLowerCase();
    if (text.isEmpty) return;
    if (text == 'daily' || text == 'everyday' || text == 'every day' || text == '每天') {
      set.addAll(const [1, 2, 3, 4, 5, 6, 7]);
      return;
    }
    if (text == 'weekdays' || text == '工作日') {
      set.addAll(const [1, 2, 3, 4, 5]);
      return;
    }
    if (text == 'weekends' || text == '周末') {
      set.addAll(const [6, 7]);
      return;
    }
    final asInt = int.tryParse(text);
    if (asInt != null && asInt >= 1 && asInt <= 7) {
      set.add(asInt);
      return;
    }
    const map = {
      'mo': 1,
      'mon': 1,
      'monday': 1,
      '周一': 1,
      '星期一': 1,
      'tu': 2,
      'tue': 2,
      'tuesday': 2,
      '周二': 2,
      '星期二': 2,
      'we': 3,
      'wed': 3,
      'wednesday': 3,
      '周三': 3,
      '星期三': 3,
      'th': 4,
      'thu': 4,
      'thursday': 4,
      '周四': 4,
      '星期四': 4,
      'fr': 5,
      'fri': 5,
      'friday': 5,
      '周五': 5,
      '星期五': 5,
      'sa': 6,
      'sat': 6,
      'saturday': 6,
      '周六': 6,
      '星期六': 6,
      'su': 7,
      'sun': 7,
      'sunday': 7,
      '周日': 7,
      '周天': 7,
      '星期日': 7,
      '星期天': 7,
    };
    final mapped = map[text];
    if (mapped != null) set.add(mapped);
  }

  if (raw is List) {
    for (final item in raw) {
      addToken(item);
    }
  } else if (raw is String) {
    for (final part in raw.split(RegExp(r'[,，、\s]+'))) {
      addToken(part);
    }
  }

  final sorted = set.toList()..sort();
  return sorted;
}

String buildIcsCalendar(List<AiScheduleAction> actions, {DateTime? now}) {
  final events = actions.where((a) => a.isCalendarEvent).toList();
  final stamp = _formatIcsUtc(now ?? DateTime.now());
  final buf = StringBuffer()
    ..write('BEGIN:VCALENDAR\r\n')
    ..write('VERSION:2.0\r\n')
    ..write('PRODID:-//Poise//Poise AI Scheduler//EN\r\n')
    ..write('CALSCALE:GREGORIAN\r\n');

  for (var i = 0; i < events.length; i++) {
    final ev = events[i];
    final start = ev.resolveStartDateTime(now: now);
    final end = start.add(Duration(minutes: ev.durationMinutes));
    final rrule = ev.buildRRule();
    buf
      ..write('BEGIN:VEVENT\r\n')
      ..write('UID:poise-${start.millisecondsSinceEpoch}-$i@qingheng.app\r\n')
      ..write('DTSTAMP:$stamp\r\n')
      ..write('DTSTART:${_formatIcsLocal(start)}\r\n')
      ..write('DTEND:${_formatIcsLocal(end)}\r\n')
      ..write('SUMMARY:${_escapeIcsText(ev.title)}\r\n');
    if (ev.note.isNotEmpty) {
      buf.write('DESCRIPTION:${_escapeIcsText(ev.note)}\r\n');
    }
    if (rrule != null) {
      buf.write('RRULE:$rrule\r\n');
    }
    if (ev.reminderMinutes > 0) {
      buf
        ..write('BEGIN:VALARM\r\n')
        ..write('TRIGGER:-PT${ev.reminderMinutes}M\r\n')
        ..write('ACTION:DISPLAY\r\n')
        ..write('DESCRIPTION:${_escapeIcsText(ev.title)}\r\n')
        ..write('END:VALARM\r\n');
    }
    buf.write('END:VEVENT\r\n');
  }

  buf.write('END:VCALENDAR\r\n');
  return buf.toString();
}

String _formatIcsLocal(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}'
    '${dt.month.toString().padLeft(2, '0')}'
    '${dt.day.toString().padLeft(2, '0')}T'
    '${dt.hour.toString().padLeft(2, '0')}'
    '${dt.minute.toString().padLeft(2, '0')}00';

String _formatIcsUtc(DateTime dt) {
  final u = dt.toUtc();
  return '${_formatIcsLocal(u)}Z';
}

String _escapeIcsText(String text) => text
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll('\r\n', '\\n')
    .replaceAll('\n', '\\n');

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _enMonth(int m) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return months[(m - 1).clamp(0, 11)];
}
