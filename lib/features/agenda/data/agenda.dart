// its mAI life: calendar events and tasks from DAVx5.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';

/// Task apps DAVx5 can sync into (both speak the OpenTasks contract).
enum TaskProvider {
  opentasks('OpenTasks'),
  tasksorg('Tasks.org');

  const TaskProvider(this.label);
  final String label;
}

enum ProviderState { missing, denied, granted }

class DavStatus {
  const DavStatus({
    this.calendar = false,
    this.providers = const {},
    this.supported = false,
  });

  final bool calendar;
  final Map<TaskProvider, ProviderState> providers;
  final bool supported;

  factory DavStatus.fromMap(Map<dynamic, dynamic> map) => DavStatus(
    supported: true,
    calendar: map['calendar'] == true,
    providers: {
      for (final p in TaskProvider.values)
        p:
            ProviderState.values.asNameMap()[(map['providers']
                as Map?)?[p.name]] ??
            ProviderState.missing,
    },
  );
}

class DavCollection {
  const DavCollection({
    required this.id,
    required this.title,
    this.account = '',
    this.color,
  });

  final int id;
  final String title;
  final String account;
  final int? color;

  factory DavCollection.fromMap(Map<dynamic, dynamic> map) => DavCollection(
    id: (map['id'] as num?)?.toInt() ?? 0,
    title: '${map['title'] ?? ''}',
    account: '${map['account'] ?? ''}',
    color: (map['color'] as num?)?.toInt(),
  );
}

class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.location = '',
    this.color,
    this.reminder,
  });

  final int id;
  final String title;
  final DateTime start;
  final DateTime end;

  /// Minutes before the start of its reminder (5 min to 3 h), taken as the
  /// time to get there.
  final int? reminder;
  final bool allDay;
  final String location;
  final int? color;

  bool isOn(DateTime day) {
    final dayStart = day.atMidnight;
    final dayEnd = dayStart.addDays(1);
    return start.isBefore(dayEnd) && end.isAfter(dayStart) ||
        (start == end && start.isSameDay(day));
  }

  factory CalendarEvent.fromMap(Map<dynamic, dynamic> map) {
    final allDay = map['allDay'] == true;
    DateTime time(Object? v) {
      final t = DateTime.fromMillisecondsSinceEpoch(
        (v as num?)?.toInt() ?? 0,
        isUtc: allDay,
      );
      // All-day events are stored at UTC midnight.
      return allDay ? DateTime(t.year, t.month, t.day) : t;
    }

    return CalendarEvent(
      id: (map['id'] as num?)?.toInt() ?? 0,
      title: '${map['title'] ?? ''}',
      start: time(map['start']),
      end: time(map['end']),
      allDay: allDay,
      location: '${map['location'] ?? ''}',
      color: (map['color'] as num?)?.toInt(),
      reminder: (map['reminder'] as num?)?.toInt(),
    );
  }
}

class DavTask {
  const DavTask({
    required this.id,
    required this.list,
    required this.title,
    this.due,
    this.priority = 0,
    this.completed,
    this.allDay = false,
    this.description = '',
    this.parent,
  });

  final int id;
  final int list;

  /// The task this one is a subtask of.
  final int? parent;
  final String title;
  final DateTime? due;

  /// iCalendar priority: 0 none, 1 highest … 9 lowest.
  final int priority;
  final DateTime? completed;
  final bool allDay;
  final String description;

  bool get done => completed != null;
  bool get highPriority => priority >= 1 && priority <= 4;

  bool isOverdue(DateTime now) {
    final d = due;
    if (d == null || done) return false;
    return allDay ? d.atMidnight.isBefore(now.atMidnight) : d.isBefore(now);
  }

  bool isDueOn(DateTime day) => due != null && due!.isSameDay(day);

  /// Urgent: overdue, due within [soon], or high priority with a due date
  /// in the next days.
  bool isUrgent(DateTime now, {Duration soon = const Duration(hours: 24)}) {
    final d = due;
    if (done) return false;
    if (d == null) return highPriority;
    if (isOverdue(now)) return true;
    if (d.difference(now) <= soon) return true;
    return highPriority && d.difference(now) <= const Duration(days: 3);
  }

  factory DavTask.fromMap(Map<dynamic, dynamic> map) {
    final allDay = map['allDay'] == true;
    DateTime? time(Object? v, {bool day = false}) {
      if (v is! num || v == 0) return null;
      final t = DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: day);
      return day ? DateTime(t.year, t.month, t.day) : t;
    }

    final status = (map['status'] as num?)?.toInt() ?? 0;
    // Only the due date is a floating day; completion is a real moment.
    final completed = time(map['completed']);
    return DavTask(
      id: (map['id'] as num?)?.toInt() ?? 0,
      list: (map['list'] as num?)?.toInt() ?? 0,
      title: '${map['title'] ?? ''}',
      due: time(map['due'], day: allDay),
      priority: (map['priority'] as num?)?.toInt() ?? 0,
      completed: status == 2 ? (completed ?? DateTime.now()) : null,
      allDay: allDay,
      description: '${map['description'] ?? ''}',
      parent: (map['parent'] as num?)?.toInt(),
    );
  }
}

/// Talks to DavBridge on Android. Everywhere else it reports "unsupported".
class DavSource {
  const DavSource._();

  static const _channel = MethodChannel('itsmai/dav');

  /// Lets tests answer the channel off Android.
  @visibleForTesting
  static bool useChannelInTests = false;

  static Future<T?> _call<T>(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    if (!Platform.isAndroid && !useChannelInTests) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<DavStatus> status() async {
    final map = await _call<Map<dynamic, dynamic>>('status');
    return map == null ? const DavStatus() : DavStatus.fromMap(map);
  }

  static Future<bool> request(List<String> what) async =>
      await _call<bool>('request', {'what': what}) ?? false;

  static Future<List<DavCollection>> calendars() async => [
    for (final m in await _call<List<dynamic>>('calendars') ?? const [])
      if (m is Map) DavCollection.fromMap(m),
  ];

  static Future<List<CalendarEvent>> events(
    DateTime start,
    DateTime end,
    List<int> calendars,
  ) async => [
    for (final m
        in await _call<List<dynamic>>('events', {
              'start': start.millisecondsSinceEpoch,
              'end': end.millisecondsSinceEpoch,
              'calendars': calendars,
            }) ??
            const [])
      if (m is Map) CalendarEvent.fromMap(m),
  ];

  static Future<List<DavCollection>> taskLists(TaskProvider p) async => [
    for (final m
        in await _call<List<dynamic>>('taskLists', {'provider': p.name}) ??
            const [])
      if (m is Map) DavCollection.fromMap(m),
  ];

  static Future<List<DavTask>?> tasks(
    TaskProvider p,
    List<int> lists,
    DateTime doneSince,
  ) async {
    final list = await _call<List<dynamic>>('tasks', {
      'provider': p.name,
      'lists': lists,
      'doneSince': doneSince.millisecondsSinceEpoch,
    });
    if (list == null) return null;
    return [
      for (final m in list)
        if (m is Map) DavTask.fromMap(m),
    ];
  }

  static Future<bool> setDone(TaskProvider p, int id, bool done) async =>
      await _call<bool>('setDone', {
        'provider': p.name,
        'id': id,
        'done': done,
      }) ??
      false;
}
