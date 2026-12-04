// its mAI life: a month in review, told as story cards: the month in
// numbers, then the habits that were kept up most often.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

/// One habit's month.
class RecapHabit {
  const RecapHabit({
    required this.habit,
    required this.days,
    required this.scheduled,
    required this.bestRun,
    required this.previousDays,
    required this.amount,
  });

  final Habit habit;

  /// Days it was done.
  final int days;

  /// Days it was due (days it existed and was scheduled, not paused).
  final int scheduled;

  /// Longest run of done days inside the month.
  final int bestRun;

  /// Days done the month before, for the change.
  final int previousDays;

  /// For amount habits: the month's total. 0 otherwise.
  final double amount;

  int get ratePct =>
      scheduled == 0 ? 0 : (days * 100 / scheduled).round().clamp(0, 100);

  int get change => days - previousDays;
}

class MonthlyRecap {
  const MonthlyRecap({
    required this.month,
    required this.habits,
    required this.totalDone,
    required this.perfectDays,
    required this.activeDays,
    required this.bestWeekday,
  });

  /// First day of the month.
  final DateTime month;

  /// Frequent habits, most often done first.
  final List<RecapHabit> habits;

  /// Check-ins over all habits.
  final int totalDone;

  /// Days every due habit was done.
  final int perfectDays;

  /// Days with at least one check-in.
  final int activeDays;

  /// 1 (Monday) to 7, the weekday with most check-ins; 0 without any.
  final int bestWeekday;

  RecapHabit? get top => habits.isEmpty ? null : habits.first;

  /// A habit counts as frequent with this many done days in the month.
  static const minDays = 4;

  /// At most this many habits get a card of their own.
  static const maxHabits = 5;

  static bool _counted(Habit h) =>
      !h.isArchived && h.kind != HabitKind.negative && !h.tracking;

  /// The recap of [month]'s month, or null when nothing was done.
  /// The running month counts up to [today].
  static MonthlyRecap? of(
    List<Habit> all,
    DateTime month, {
    DateTime? today,
  }) {
    final now = (today ?? AppClock.today()).atMidnight;
    final first = DateTime(month.year, month.month);
    final next = DateTime(month.year, month.month + 1);
    final last = next.subtract(const Duration(days: 1));
    final end = last.isAfter(now) ? now : last;
    if (end.isBefore(first)) return null;
    final prevFirst = DateTime(month.year, month.month - 1);

    final habits = all.where(_counted).toList();
    final days = <DateTime>[
      for (var d = first; !d.isAfter(end); d = d.addDays(1)) d,
    ];
    final weekday = List.filled(8, 0);
    var total = 0;
    var perfect = 0;
    var active = 0;
    for (final day in days) {
      var due = 0;
      var done = 0;
      for (final h in habits) {
        if (h.createdAt.atMidnight.isAfter(day)) continue;
        final isDone = h.isCompletedOn(day);
        final isDue = h.isScheduledOn(day) && !h.isPausedOn(day);
        if (isDue) due++;
        if (isDone) {
          done++;
          weekday[day.weekday]++;
        }
      }
      total += done;
      if (done > 0) active++;
      if (due > 0 && done >= due) perfect++;
    }
    if (total == 0) return null;

    final ranked = <RecapHabit>[];
    for (final h in habits) {
      var doneDays = 0;
      var due = 0;
      var run = 0;
      var best = 0;
      var amount = 0.0;
      for (final day in days) {
        if (h.createdAt.atMidnight.isAfter(day)) continue;
        if (h.isScheduledOn(day) && !h.isPausedOn(day)) due++;
        if (h.isCompletedOn(day)) {
          doneDays++;
          run++;
          if (run > best) best = run;
        } else {
          run = 0;
        }
        if (h.kind == HabitKind.quantitative) {
          amount += h.completions[day.dayKey]?.count ?? 0;
        }
      }
      if (doneDays < minDays) continue;
      var before = 0;
      for (var d = prevFirst; d.isBefore(first); d = d.addDays(1)) {
        if (h.isCompletedOn(d)) before++;
      }
      ranked.add(RecapHabit(
        habit: h,
        days: doneDays,
        scheduled: due < doneDays ? doneDays : due,
        bestRun: best,
        previousDays: before,
        amount: amount,
      ));
    }
    ranked.sort((a, b) {
      final c = b.days.compareTo(a.days);
      return c != 0 ? c : b.ratePct.compareTo(a.ratePct);
    });

    var bestDay = 0;
    for (var w = 1; w <= 7; w++) {
      if (weekday[w] > (bestDay == 0 ? 0 : weekday[bestDay])) bestDay = w;
    }
    return MonthlyRecap(
      month: first,
      habits: ranked.take(maxHabits).toList(),
      totalDone: total,
      perfectDays: perfect,
      activeDays: active,
      bestWeekday: bestDay,
    );
  }

  /// Recaps of up to [count] months, newest first, ending with this one.
  static List<MonthlyRecap> recent(
    List<Habit> all, {
    int count = 6,
    DateTime? today,
  }) {
    final now = today ?? AppClock.today();
    return [
      for (var i = 0; i < count; i++)
        ?MonthlyRecap.of(all, DateTime(now.year, now.month - i), today: now),
    ];
  }
}
