// its mAI life: the day planner. It lays a day out from getting up to going
// to bed: calendar events are fixed and come first, then the working hours,
// a morning routine and winding down; the workout goes where it fits best
// (after work, else in the morning), and the open tasks fill the gaps, due
// and important ones first. Calendar and tasks are only read, never moved.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';

enum PlanKind {
  wake,
  routine,
  travel,
  event,
  commute,
  work,
  workout,
  shower,
  task,
  windDown,
  bed,
  stop,
  first,
  evening,
}

/// One block of the day, in minutes of the day.
class PlanItem {
  const PlanItem({
    required this.kind,
    required this.start,
    required this.minutes,
    required this.title,
    this.priority = 0,
    this.done = false,
    this.id,
  });

  final PlanKind kind;
  final int start;
  final int minutes;
  final String title;

  /// 0 none, 1 low, 2 medium, 3 high.
  final int priority;
  final bool done;
  final String? id;

  int get end => start + minutes;
}

/// A task to fit in: how long it takes and how much it matters.
class PlanTask {
  const PlanTask({
    required this.id,
    required this.title,
    this.minutes = 30,
    this.priority = 0,
    this.due,
    this.at,
  });

  final String id;
  final String title;
  final int minutes;

  /// 0 none, 1 low, 2 medium, 3 high.
  final int priority;

  /// The day it is due; null when it has none.
  final DateTime? due;

  /// A time of day it is set for, if any: it is planned there.
  final int? at;
}

class DayPlan {
  const DayPlan({
    required this.items,
    this.allDay = const [],
    this.unplanned = const [],
    this.freeMinutes = 0,
    this.gaps = const [],
  });

  final List<PlanItem> items;

  /// All-day events, shown above the timeline.
  final List<String> allDay;

  /// Tasks that did not fit; the most important first.
  final List<PlanTask> unplanned;

  /// Minutes still free after all is planned.
  final int freeMinutes;

  /// The free stretches left, as start and end minutes.
  final List<(int, int)> gaps;
}

/// Planned blocks: getting up, working, the workout and the open tasks.
DayPlan planDay({
  required DateTime day,
  required int wake,
  required int bed,
  List<({int start, int end, String title, int lead})> events = const [],
  List<String> allDay = const [],
  ({int start, int minutes, int commute})? work,
  ({String title, int minutes, int shower})? workout,
  List<PlanTask> tasks = const [],
  int maxTasks = 1 << 20,
  int? now,
  int routine = 30,
  int windDown = 30,
  int gap = 10,
}) {
  // Bed after midnight counts on, as minutes past 24:00.
  final end = bed <= wake ? bed + 1440 : bed;
  final items = <PlanItem>[
    PlanItem(kind: PlanKind.wake, start: wake, minutes: 0, title: ''),
    PlanItem(kind: PlanKind.routine, start: wake, minutes: routine, title: ''),
    for (final e in events)
      if (e.end > wake && e.start < end) ...[
        // The reminder before it is the time to get there.
        if (e.lead > 0) PlanItem(kind: PlanKind.travel, start: e.start - e.lead, minutes: e.lead, title: e.title),
        PlanItem(kind: PlanKind.event, start: e.start, minutes: math.max(5, e.end - e.start), title: e.title),
      ],
    if (work != null && work.minutes > 0) ...[
      if (work.commute > 0)
        PlanItem(kind: PlanKind.commute, start: work.start - work.commute, minutes: work.commute, title: ''),
      PlanItem(kind: PlanKind.work, start: work.start, minutes: work.minutes, title: ''),
      if (work.commute > 0)
        PlanItem(kind: PlanKind.commute, start: work.start + work.minutes, minutes: work.commute, title: ''),
    ],
    PlanItem(kind: PlanKind.windDown, start: end - windDown, minutes: windDown, title: ''),
    PlanItem(kind: PlanKind.bed, start: end, minutes: 0, title: ''),
  ];

  // What is taken: the fixed blocks, with a gap around events.
  final busy = <(int, int)>[
    (wake, wake + routine),
    for (final e in events) (e.start - e.lead - gap, e.end + gap),
    if (work != null && work.minutes > 0) (work.start - work.commute, work.start + work.minutes + work.commute),
    (end - windDown, end),
  ];
  final from = math.max(wake + routine, now == null ? 0 : ((now + 4) ~/ 5) * 5);

  /// Free stretches between [from] and the start of winding down.
  List<(int, int)> free() {
    final sorted = [...busy]..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <(int, int)>[];
    var at = from;
    for (final (s, e) in sorted) {
      if (s > at) out.add((at, math.min(s, end - windDown)));
      at = math.max(at, e);
    }
    if (at < end - windDown) out.add((at, end - windDown));
    return [
      for (final f in out)
        if (f.$2 - f.$1 >= 10) f,
    ];
  }

  /// The first free start of [minutes] within [lo]–[hi], or null.
  int? place(int minutes, {int lo = 0, int hi = 1 << 20}) {
    for (final (s, e) in free()) {
      final a = math.max(s, lo);
      final b = math.min(e, hi);
      if (b - a >= minutes) return a;
    }
    return null;
  }

  void take(int start, int minutes) => busy.add((start, start + minutes + gap));

  // The workout, with cooling down and a shower after it: after work and
  // the way home, else before work, else anywhere.
  if (workout != null && workout.minutes > 0) {
    final whole = workout.minutes + workout.shower;
    final int? afterWork = work == null ? null : work.start + work.minutes + (work.commute > 15 ? work.commute : 15);
    final at =
        (afterWork == null ? null : place(whole, lo: afterWork, hi: end - windDown - 30)) ??
        (work == null ? null : place(whole, hi: work.start - work.commute)) ??
        place(whole, lo: 16 * 60) ??
        place(whole);
    if (at != null) {
      items.add(PlanItem(kind: PlanKind.workout, start: at, minutes: workout.minutes, title: workout.title));
      if (workout.shower > 0) {
        items.add(PlanItem(kind: PlanKind.shower, start: at + workout.minutes, minutes: workout.shower, title: ''));
      }
      take(at, whole);
    }
  }

  // Tasks: overdue and due first, then the important, then the short.
  final today = day.atMidnight;
  int urgency(PlanTask t) => t.due == null
      ? 2
      : t.due!.isBefore(today)
      ? 0
      : t.due!.atMidnight == today
      ? 1
      : 3;
  final order = [...tasks]
    ..sort((a, b) {
      final u = urgency(a).compareTo(urgency(b));
      if (u != 0) return u;
      final p = b.priority.compareTo(a.priority);
      if (p != 0) return p;
      return a.minutes.compareTo(b.minutes);
    });
  final unplanned = <PlanTask>[];
  var planned = 0;
  for (final t in order) {
    // Not every free minute is for tasks: past the day's most, they wait.
    if (planned >= maxTasks) {
      unplanned.add(t);
      continue;
    }
    final minutes = t.minutes.clamp(5, 480);
    final at =
        (t.at != null && t.at! >= from ? place(minutes, lo: t.at!, hi: t.at! + minutes) : null) ?? place(minutes);
    if (at == null) {
      unplanned.add(t);
      continue;
    }
    items.add(
      PlanItem(kind: PlanKind.task, start: at, minutes: minutes, title: t.title, priority: t.priority, id: t.id),
    );
    take(at, minutes);
    planned++;
  }

  items.sort((a, b) {
    final s = a.start.compareTo(b.start);
    return s != 0 ? s : a.kind.index.compareTo(b.kind.index);
  });
  final gaps = free();
  final freeLeft = gaps.fold(0, (a, f) => a + f.$2 - f.$1);
  return DayPlan(items: items, allDay: allDay, unplanned: unplanned, freeMinutes: freeLeft, gaps: gaps);
}

/// Settings of the planner: when work starts, and a wake time set for a day.
class PlannerPrefs {
  const PlannerPrefs._();

  static const key = 'lifePlanner';

  static Map<String, dynamic> get _map => LocalStore.settingMap(key);

  /// Bumped on every change, so the plan works the day out again.
  static final revision = ValueNotifier(0);

  /// Most tasks fitted into a work day, and into a free day (weekend, day off).
  static int get maxTasksWork => (_map['maxTasksWork'] as num?)?.toInt() ?? 5;
  static int get maxTasksFree => (_map['maxTasksFree'] as num?)?.toInt() ?? 2;
  static Future<void> setMaxTasksWork(int n) => _set('maxTasksWork', n);
  static Future<void> setMaxTasksFree(int n) => _set('maxTasksFree', n);

  /// Days marked as not a work day (a holiday, a day off).
  static bool isOffDay(DateTime day) => ((_map['off'] as List?) ?? const []).contains(day.dayKey);

  static Future<void> setOffDay(DateTime day, bool off) async {
    final from = AppClock.today().addDays(-60).epochDay;
    final list = [
      for (final k in ((_map['off'] as List?) ?? const []))
        if (dayKeyEpoch('$k') >= from && k != day.dayKey) '$k',
      if (off) day.dayKey,
    ];
    await LocalStore.writeSetting(key, {..._map, 'off': list});
    revision.value++;
  }

  /// When work starts, minutes of the day; 9:00 unless set.
  static int get workStart => (_map['workStart'] as num?)?.toInt() ?? 9 * 60;

  /// When work usually ends; null to take the work tracker's daily goal.
  static int? get workEnd => (_map['workEnd'] as num?)?.toInt();

  /// The way to work, one way, in minutes.
  static int get commute => (_map['commute'] as num?)?.toInt() ?? 0;

  /// Cooling down and a shower after a workout, in minutes.
  static int get shower => (_map['shower'] as num?)?.toInt() ?? 20;

  static Future<void> setWorkStart(int minute) => _set('workStart', minute);
  static Future<void> setWorkEnd(int? minute) => _set('workEnd', minute);
  static Future<void> setCommute(int minutes) => _set('commute', minutes);
  static Future<void> setShower(int minutes) => _set('shower', minutes);

  static Future<void> _set(String k, Object? v) async {
    await LocalStore.writeSetting(key, {..._map, k: ?v}..removeWhere((key, value) => key == k && v == null));
    revision.value++;
  }

  /// Working hours on a work day: the usual end, else start plus [goal].
  static ({int start, int minutes}) workHours(int goal) {
    final start = workStart;
    final end = workEnd;
    return (start: start, minutes: end != null && end > start ? end - start : goal);
  }

  /// The wake time set for [day], if one was.
  static int? wakeOn(DateTime day) => switch ((_map['wake'] as Map?)?[day.dayKey]) {
    final num m => m.toInt(),
    final Map m => (m['m'] as num?)?.toInt(),
    _ => null,
  };

  /// When the wake time of [day] was set; null for one set before this was kept.
  static DateTime? wakeSetAt(DateTime day) => switch ((_map['wake'] as Map?)?[day.dayKey]) {
    final Map m when m['at'] is num => DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
    _ => null,
  };

  /// Sets the wake time of [day]; keeps the last two weeks.
  static Future<void> setWake(DateTime day, int minute) async {
    final from = AppClock.today().addDays(-14).epochDay;
    final wake = {
      for (final e in ((_map['wake'] as Map?) ?? const {}).entries)
        if (dayKeyEpoch('${e.key}') >= from) '${e.key}': e.value,
      day.dayKey: {'m': minute, 'at': DateTime.now().millisecondsSinceEpoch},
    };
    await LocalStore.writeSetting(key, {..._map, 'wake': wake});
    revision.value++;
  }

  /// The wake time of [day] as the plan takes it: on the day itself the end
  /// of last night once it is in (when you really got up), else a time set
  /// for the day, else the sleep goal's ([goal]).
  /// A time set after getting up (a correction) wins over the night's end.
  static ({int minute, WakeSource source}) wakeFor(DateTime day, int goal, {DateTime? sleepEnd}) {
    final set = wakeOn(day);
    final setAt = wakeSetAt(day);
    final slept = sleepEnd != null && sleepEnd.atMidnight == day.atMidnight;
    if (set != null && (!slept || (setAt != null && setAt.isAfter(sleepEnd)))) {
      return (minute: set, source: WakeSource.set);
    }
    if (slept) return (minute: sleepEnd.hour * 60 + sleepEnd.minute, source: WakeSource.slept);
    return (minute: goal, source: WakeSource.goal);
  }
}

/// Where a day's wake time comes from.
enum WakeSource { goal, set, slept }
