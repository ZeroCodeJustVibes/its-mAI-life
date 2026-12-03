// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/motivation/data/motivation.dart';
import 'package:its_mai_life/features/todos/data/todo.dart';

/// Holds the user's rewards and the points spent on them. The rest of the
/// motivation numbers are computed from the history in [summary].
class MotivationController extends ChangeNotifier {
  MotivationController() {
    reload();
  }

  static const storeKey = 'lifeMotivation';

  List<Reward> _rewards = const [];
  int _spent = 0;
  bool _enabled = true;

  List<Reward> get rewards => _rewards;
  int get spent => _spent;

  /// Points, levels and achievements can be switched off entirely.
  bool get enabled => _enabled;

  /// Extra finished tasks from synced task lists (filled by the tasks
  /// integration).
  List<DoneTask> _externalTasks = const [];

  Object? _key;
  MotivationSummary? _summary;

  void reload() {
    final map = LocalStore.settingMap(storeKey);
    _rewards = [
      for (final r in (map['rewards'] as List? ?? const []))
        if (r is Map) Reward.fromMap(r),
    ];
    _spent = (map['spent'] as num?)?.toInt() ?? 0;
    _enabled = map['enabled'] as bool? ?? true;
    _summary = null;
    notifyListeners();
  }

  void setExternalTasks(List<DoneTask> tasks) {
    _externalTasks = tasks;
    _summary = null;
    notifyListeners();
  }

  /// The summary for these habits and to-dos, cached until they change.
  MotivationSummary summary(List<Habit> habits, List<Todo> todos) {
    final today = AppClock.today();
    final key = (
      identityHashCode(habits),
      identityHashCode(todos),
      today,
      _spent,
    );
    if (_summary != null && key == _key) return _summary!;
    _key = key;
    return _summary = MotivationSummary.compute(
      habits: habits,
      tasks: [...doneTasks(todos), ..._externalTasks],
      today: today,
      spent: _spent,
    );
  }

  static List<DoneTask> doneTasks(List<Todo> todos) => [
    for (final t in todos)
      if (t.done) taskOf(t),
  ];

  static DoneTask taskOf(Todo t) {
    final doneAt = t.doneAt ?? t.createdAt;
    final doneDay = doneAt.atMidnight;
    final due = t.due;
    final soon = due != null && !due.isAfter(doneDay.addDays(1));
    return DoneTask(
      doneAt: doneAt,
      urgent: t.priority == TodoPriority.high || soon,
      onTime: due != null && !doneDay.isAfter(due),
    );
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    await _save();
  }

  Future<void> addReward(String name, int cost) async {
    _rewards = [
      ..._rewards,
      Reward(
        id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        name: name,
        cost: cost,
      ),
    ];
    await _save();
  }

  Future<void> updateReward(Reward reward) async {
    _rewards = [for (final r in _rewards) r.id == reward.id ? reward : r];
    await _save();
  }

  Future<void> removeReward(String id) async {
    _rewards = [
      for (final r in _rewards)
        if (r.id != id) r,
    ];
    await _save();
  }

  /// Spends points on [reward]. False when the balance is too low.
  Future<bool> redeem(Reward reward, int balance) async {
    if (balance < reward.cost) return false;
    _spent += reward.cost;
    await updateReward(reward.copyWith(redeemed: reward.redeemed + 1));
    return true;
  }

  Future<void> _save() async {
    _summary = null;
    notifyListeners();
    await LocalStore.writeSetting(storeKey, {
      'rewards': [for (final r in _rewards) r.toMap()],
      'spent': _spent,
      'enabled': _enabled,
    });
  }
}
