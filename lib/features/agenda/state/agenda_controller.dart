// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/motivation/data/motivation.dart';
import 'package:its_mai_life/features/todos/data/todo.dart';

/// A picked calendar or task list. Matched by title first, so a list keeps
/// working after DAVx5 is set up again and ids change.
class PickedCollection {
  const PickedCollection(this.id, this.title);

  final int id;
  final String title;

  Map<String, dynamic> toMap() => {'id': id, 'title': title};

  factory PickedCollection.fromMap(Map<dynamic, dynamic> m) =>
      PickedCollection((m['id'] as num?)?.toInt() ?? 0, '${m['title'] ?? ''}');
}

/// When each finished to-do of the To-Do tab was ticked off.
List<DateTime> todoDoneTimes(List<Todo> todos) => [
  for (final t in todos)
    if (t.done && t.doneAt != null) t.doneAt!,
];

class AgendaController extends ChangeNotifier {
  AgendaController() {
    reload();
  }

  static const storeKey = 'lifeAgenda';
  static const _doneWindow = 60;

  TaskProvider? _provider;
  List<PickedCollection> _lists = const [];
  List<PickedCollection> _calendars = const [];
  int _urgentHours = 24;

  List<CalendarEvent> _events = const [];
  List<DavTask> _tasks = const [];
  Map<int, String> _listTitles = const {};
  DateTime? _refreshedAt;

  TaskProvider? get provider => _provider;
  List<PickedCollection> get lists => _lists;
  List<PickedCollection> get calendars => _calendars;
  int get urgentHours => _urgentHours;
  DateTime? get refreshedAt => _refreshedAt;
  bool get hasTasks => _provider != null && _lists.isNotEmpty;
  bool get hasCalendars => _calendars.isNotEmpty;
  bool get isSetUp => hasTasks || hasCalendars;

  /// The name of a task list ("Personal", "Shopping"), as DAVx5 has it.
  String listTitle(int id) => _listTitles[id] ?? '';

  List<DavTask> get openTasks => [
    for (final t in _tasks)
      if (!t.done) t,
  ];
  List<DavTask> get doneTasks => [
    for (final t in _tasks)
      if (t.done) t,
  ];

  void reload() {
    final map = LocalStore.settingMap(storeKey);
    _provider = TaskProvider.values.asNameMap()[map['provider']];
    List<PickedCollection> picks(Object? v) => [
      for (final m in (v as List? ?? const []))
        if (m is Map) PickedCollection.fromMap(m),
    ];
    _lists = picks(map['lists']);
    _calendars = picks(map['calendars']);
    _urgentHours = (map['urgentHours'] as num?)?.toInt() ?? 24;
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    await LocalStore.writeSetting(storeKey, {
      if (_provider != null) 'provider': _provider!.name,
      'lists': [for (final l in _lists) l.toMap()],
      'calendars': [for (final c in _calendars) c.toMap()],
      'urgentHours': _urgentHours,
    });
  }

  Future<void> setProvider(TaskProvider? p) async {
    if (_provider != p) _lists = const [];
    _provider = p;
    await _save();
  }

  Future<void> setLists(List<PickedCollection> lists) async {
    _lists = lists;
    await _save();
  }

  Future<void> setCalendars(List<PickedCollection> calendars) async {
    _calendars = calendars;
    await _save();
  }

  Future<void> setUrgentHours(int hours) async {
    _urgentHours = hours;
    await _save();
  }

  static List<int> resolve(
    List<PickedCollection> picked,
    List<DavCollection> available,
  ) {
    final ids = <int>{};
    for (final p in picked) {
      final byTitle = available.where((a) => a.title == p.title).toList();
      if (byTitle.isNotEmpty) {
        ids.addAll(byTitle.map((a) => a.id));
      } else if (available.any((a) => a.id == p.id)) {
        ids.add(p.id);
      }
    }
    return ids.toList();
  }

  Future<void>? _refreshing;

  /// When the app's own to-dos were finished, so task habits count them
  /// next to the DAVx5 tasks.
  List<DateTime> Function()? localDone;

  /// Told about finished tasks so they earn motivation points.
  void Function(List<DoneTask> tasks)? onCredits;

  Future<void> refresh({HabitsController? habits}) =>
      _refreshing ??= _refresh(habits).whenComplete(() => _refreshing = null);

  Future<void> _refresh(HabitsController? habits) async {
    if (!isSetUp) {
      if (habits != null) await creditHabits(habits);
      return;
    }
    final today = AppClock.today();
    if (hasCalendars) {
      final ids = resolve(_calendars, await DavSource.calendars());
      // Yesterday to a week ahead: the day planner shows the week.
      _events = await DavSource.events(today.addDays(-1), today.addDays(8), ids);
    }
    if (hasTasks) {
      final p = _provider!;
      final available = await DavSource.taskLists(p);
      _listTitles = {for (final c in available) c.id: c.title};
      final ids = resolve(_lists, available);
      final tasks = await DavSource.tasks(
        p,
        ids,
        today.addDays(-_doneWindow),
      );
      if (tasks != null) _tasks = tasks;
    }
    _refreshedAt = DateTime.now();
    notifyListeners();
    onCredits?.call(credits);
    if (habits != null) await creditHabits(habits);
  }

  /// Ticks a task off (or back on). The change is written to the task app,
  /// and DAVx5 syncs it to the server.
  Future<bool> setDone(
    DavTask task,
    bool done, {
    HabitsController? habits,
  }) async {
    final p = _provider;
    if (p == null) return false;
    final before = _tasks;
    _tasks = [
      for (final t in _tasks)
        if (t.id == task.id)
          DavTask(
            id: t.id,
            list: t.list,
            title: t.title,
            due: t.due,
            priority: t.priority,
            completed: done ? DateTime.now() : null,
            allDay: t.allDay,
            description: t.description,
            parent: t.parent,
          )
        else
          t,
    ];
    notifyListeners();
    final ok = await DavSource.setDone(p, task.id, done);
    if (!ok) {
      _tasks = before;
      notifyListeners();
    } else {
      onCredits?.call(credits);
      if (habits != null) await creditHabits(habits);
    }
    return ok;
  }

  List<CalendarEvent> eventsOn(DateTime day) => [
    for (final e in _events)
      if (e.isOn(day)) e,
  ];

  /// Due today, overdue, or urgent.
  List<DavTask> dueToday(DateTime now) {
    final list = [
      for (final t in openTasks)
        if (t.isOverdue(now) || t.isDueOn(now) || isUrgent(t, now)) t,
    ];
    list.sort(_byUrgency(now));
    return list;
  }

  List<DavTask> dueOn(DateTime day) => [
    for (final t in openTasks)
      if (t.isDueOn(day)) t,
  ];

  bool isUrgent(DavTask t, DateTime now) =>
      t.isUrgent(now, soon: Duration(hours: _urgentHours));

  int Function(DavTask, DavTask) _byUrgency(DateTime now) => (a, b) {
    final ua = isUrgent(a, now) ? 0 : 1;
    final ub = isUrgent(b, now) ? 0 : 1;
    if (ua != ub) return ua - ub;
    final da = a.due ?? DateTime(9999);
    final db = b.due ?? DateTime(9999);
    return da.compareTo(db);
  };

  /// Finished tasks for the motivation points.
  List<DoneTask> get credits => [
    for (final t in doneTasks)
      DoneTask(
        doneAt: t.completed!,
        urgent:
            t.highPriority ||
            (t.due != null &&
                !t.due!.isAfter(t.completed!.add(const Duration(days: 1)))),
        onTime:
            t.due != null &&
            !t.completed!.atMidnight.isAfter(t.due!.atMidnight),
      ),
  ];

  /// Task habits (special 'tasks') count the tasks finished each day, from
  /// DAVx5 and from the To-Do tab.
  Future<void> creditHabits(HabitsController habits) async {
    final counting = [
      for (final h in habits.habits)
        if (h.special == 'tasks' && h.kind == HabitKind.quantitative) h,
    ];
    if (counting.isEmpty) return;
    final today = AppClock.today();
    final perDay = <DateTime, int>{};
    for (final at in [
      for (final t in doneTasks) t.completed!,
      ...?localDone?.call(),
    ]) {
      final day = at.subtract(Duration(hours: AppClock.cutoffHour)).atMidnight;
      perDay[day] = (perDay[day] ?? 0) + 1;
    }
    for (final h in counting) {
      for (var i = 0; i < 7; i++) {
        final day = today.addDays(-i);
        if (day.isBefore(h.createdAt.atMidnight)) continue;
        final count = (perDay[day] ?? 0).toDouble();
        final logged = h.completions[day.dayKey]?.count ?? 0;
        if (count != logged) await habits.setProgress(h.id, day, count);
      }
    }
  }
}
