// its mAI life: points, levels, discipline and achievements.
// SPDX-License-Identifier: GPL-3.0-only
//
// Everything here is derived from the habit and task history, so editing a
// past day simply changes the result. Only redeemed rewards are stored.
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

/// A finished task, from the to-do list or a synced task list.
class DoneTask {
  const DoneTask({
    required this.doneAt,
    this.urgent = false,
    this.onTime = false,
  });

  final DateTime doneAt;

  /// High priority, or overdue / due within a day when it was finished.
  final bool urgent;

  /// Finished on or before its due date.
  final bool onTime;
}

class MotivationRules {
  const MotivationRules._();

  static const habitDay = 10;
  static const perfectDay = 25;
  static const task = 5;
  static const urgentTask = 10;
  static const onTimeTask = 5;
  static const disciplineWindow = 30;

  /// Points to reach [level] (level 0 starts at 0): 100, 300, 600, 1000…
  static int pointsFor(int level) => 50 * level * (level + 1);

  static int levelFor(int points) {
    var level = 0;
    while (pointsFor(level + 1) <= points) {
      level++;
    }
    return level;
  }
}

enum AchievementMetric {
  bestStreak,
  habitDays,
  perfectDays,
  tasks,
  urgentTasks,
  discipline,
  activeHabits,
  level,
}

class Achievement {
  const Achievement(this.metric, this.tiers);

  final AchievementMetric metric;

  /// Bronze, silver and gold thresholds.
  final List<int> tiers;

  static const all = [
    Achievement(AchievementMetric.bestStreak, [7, 30, 100]),
    Achievement(AchievementMetric.habitDays, [50, 500, 2000]),
    Achievement(AchievementMetric.perfectDays, [3, 30, 100]),
    Achievement(AchievementMetric.tasks, [10, 100, 500]),
    Achievement(AchievementMetric.urgentTasks, [5, 25, 100]),
    Achievement(AchievementMetric.discipline, [60, 80, 95]),
    Achievement(AchievementMetric.activeHabits, [3, 5, 8]),
    Achievement(AchievementMetric.level, [5, 10, 25]),
  ];

  /// 0 = locked, 1 bronze, 2 silver, 3 gold.
  int tierFor(int value) => tiers.where((t) => value >= t).length;

  /// The next threshold, or null when gold is reached.
  int? nextFor(int value) {
    for (final t in tiers) {
      if (value < t) return t;
    }
    return null;
  }
}

/// Journey chapters unlock at these levels.
const journeyLevels = [0, 1, 2, 3, 5, 7, 10, 13, 16, 20];

class MotivationSummary {
  const MotivationSummary({
    required this.earned,
    required this.spent,
    required this.habitDays,
    required this.partialDays,
    required this.perfectDays,
    required this.tasks,
    required this.urgentTasks,
    required this.discipline,
    required this.bestStreak,
    required this.activeHabits,
    required this.restDays,
    required this.todayPoints,
  });

  final int earned;
  final int spent;
  final int habitDays;
  final int partialDays;
  final int perfectDays;
  final int tasks;
  final int urgentTasks;

  /// 0–100 over the last [MotivationRules.disciplineWindow] days; partial
  /// days count half. Null when nothing was scheduled.
  final int? discipline;
  final int bestStreak;
  final int activeHabits;

  /// Earned rest days (second chances) left over all habits.
  final int restDays;
  final int todayPoints;

  int get balance => earned - spent;
  int get level => MotivationRules.levelFor(earned);
  int get levelStart => MotivationRules.pointsFor(level);
  int get levelEnd => MotivationRules.pointsFor(level + 1);
  double get levelProgress =>
      ((earned - levelStart) / (levelEnd - levelStart)).clamp(0, 1).toDouble();

  int valueOf(AchievementMetric metric) => switch (metric) {
    AchievementMetric.bestStreak => bestStreak,
    AchievementMetric.habitDays => habitDays,
    AchievementMetric.perfectDays => perfectDays,
    AchievementMetric.tasks => tasks,
    AchievementMetric.urgentTasks => urgentTasks,
    AchievementMetric.discipline => discipline ?? 0,
    AchievementMetric.activeHabits => activeHabits,
    AchievementMetric.level => level,
  };

  int get unlockedJourney => journeyLevels.where((l) => level >= l).length;

  static MotivationSummary compute({
    required List<Habit> habits,
    required List<DoneTask> tasks,
    required DateTime today,
    int spent = 0,
  }) {
    final counted = [
      for (final h in habits)
        if (!h.tracking && h.kind != HabitKind.negative) h,
    ];
    final active = [
      for (final h in counted)
        if (!h.isArchived) h,
    ];
    var earned = 0;
    var full = 0;
    var partial = 0;
    var perfect = 0;
    var todayPoints = 0;
    var scheduled = 0;
    var credit = 0.0;
    final windowStart = today.addDays(-MotivationRules.disciplineWindow + 1);

    DateTime? first;
    for (final h in counted) {
      final created = h.createdAt.atMidnight;
      if (first == null || created.isBefore(first)) first = created;
    }
    if (first != null) {
      for (var day = first; !day.isAfter(today); day = day.addDays(1)) {
        var due = 0;
        var done = 0;
        var points = 0;
        for (final h in counted) {
          if (day.isBefore(h.createdAt.atMidnight)) continue;
          if (h.isArchived && !day.isBefore(h.archivedAt!.atMidnight)) {
            continue;
          }
          final scheduledToday = h.isScheduledOn(day);
          final completed = h.isCompletedOn(day);
          final half = completed && h.isPartialOn(day);
          if (scheduledToday) due++;
          if (completed) {
            if (scheduledToday) done++;
            final weight = MotivationRules.habitDay * h.difficultyWeight ~/ 2;
            points += half ? weight ~/ 2 : weight;
            if (half) {
              partial++;
            } else {
              full++;
            }
          }
          if (scheduledToday && !day.isBefore(windowStart)) {
            final unfinishedToday = day == today && !completed;
            if (!unfinishedToday) {
              scheduled++;
              if (completed) credit += half ? 0.5 : 1;
            }
          }
        }
        if (due > 0 && done == due) {
          perfect++;
          points += MotivationRules.perfectDay;
        }
        earned += points;
        if (day == today) todayPoints += points;
      }
    }

    var urgent = 0;
    for (final t in tasks) {
      var points = MotivationRules.task;
      if (t.urgent) {
        urgent++;
        points += MotivationRules.urgentTask;
      }
      if (t.onTime) points += MotivationRules.onTimeTask;
      earned += points;
      if (t.doneAt.atMidnight == today) todayPoints += points;
    }

    var best = 0;
    var rest = 0;
    for (final h in active) {
      if (h.longestStreak > best) best = h.longestStreak;
      rest += h.chancesLeft;
    }

    return MotivationSummary(
      earned: earned,
      spent: spent,
      habitDays: full + partial,
      partialDays: partial,
      perfectDays: perfect,
      tasks: tasks.length,
      urgentTasks: urgent,
      discipline: scheduled == 0 ? null : (credit / scheduled * 100).round(),
      bestStreak: best,
      activeHabits: active.length,
      restDays: rest,
      todayPoints: todayPoints,
    );
  }
}

/// Something the user treats themselves to with their points.
class Reward {
  const Reward({
    required this.id,
    required this.name,
    required this.cost,
    this.redeemed = 0,
  });

  final String id;
  final String name;
  final int cost;
  final int redeemed;

  Reward copyWith({String? name, int? cost, int? redeemed}) => Reward(
    id: id,
    name: name ?? this.name,
    cost: cost ?? this.cost,
    redeemed: redeemed ?? this.redeemed,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'cost': cost,
    'redeemed': redeemed,
  };

  factory Reward.fromMap(Map<dynamic, dynamic> map) => Reward(
    id: '${map['id'] ?? ''}',
    name: '${map['name'] ?? ''}',
    cost: (map['cost'] as num?)?.toInt() ?? 0,
    redeemed: (map['redeemed'] as num?)?.toInt() ?? 0,
  );
}
