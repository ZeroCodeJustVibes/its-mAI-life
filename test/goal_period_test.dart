// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

import 'support/app_harness.dart';

Habit _habit({
  HabitKind kind = HabitKind.quantitative,
  double target = 3,
  bool atMost = false,
  GoalPeriod period = GoalPeriod.week,
  bool rolling = false,
  int allowance = 0,
  Map<int, double> logged = const {},
  int daysOld = 70,
  Unanswered unanswered = Unanswered.missed,
  double unansweredValue = 0,
  QuantKind quant = QuantKind.generic,
}) {
  final today = AppClock.today();
  return testHabit(id: 'h', name: 'H', kind: kind, daysOld: daysOld).copyWith(
    perDayTarget: target,
    atMost: atMost,
    goalPeriod: period,
    rollingWindow: rolling,
    allowance: allowance,
    unanswered: unanswered,
    unansweredValue: unansweredValue,
    quantKind: quant,
    completions: {
      for (final MapEntry(key: ago, value: count) in logged.entries)
        today.addDays(-ago).dayKey: Completion(
          date: today.addDays(-ago).dayKey,
          count: count,
        ),
    },
  );
}

void main() {
  useEmptyStore();

  setUp(() => Habit.weekStart = DateTime.monday);

  // Days ago that fall in this week, last week and the week before.
  int ago(int weeksBack, int weekday) {
    final today = AppClock.today();
    final monday = today.startOfWeek(DateTime.monday);
    final day = monday.addDays(-7 * weeksBack + weekday - 1);
    return today.difference(day).inDays;
  }

  test('a weekly limit adds the week up', () {
    final h = _habit(
      atMost: true,
      logged: {ago(1, 1): 1, ago(1, 3): 2, ago(2, 2): 4},
    );
    final lastWeekEnd = AppClock.today().addDays(-ago(1, 7));
    expect(h.goalValue(lastWeekEnd, whole: true), 3);
    expect(h.goalMetOn(lastWeekEnd, whole: true), isTrue);
    final twoAgo = AppClock.today().addDays(-ago(2, 7));
    expect(h.goalMetOn(twoAgo, whole: true), isFalse);
    // The day it went over is red, the days before are fine.
    expect(h.isCompletedOn(AppClock.today().addDays(-ago(2, 1))), isTrue);
    expect(h.isCompletedOn(AppClock.today().addDays(-ago(2, 2))), isFalse);
    // Calendar weeks count whole weeks: two weeks ago went over, last week
    // kept it and this week still does.
    expect(h.streakUnit, StreakUnit.week);
    expect(h.currentStreak, 2);
    expect(h.longestStreak, greaterThanOrEqualTo(2));
  });

  test('a weekly target counts weeks that reached it', () {
    final h = _habit(
      target: 10,
      logged: {ago(1, 2): 6, ago(1, 5): 5, ago(2, 1): 3},
    );
    final lastWeek = AppClock.today().addDays(-ago(1, 7));
    expect(h.goalMetOn(lastWeek, whole: true), isTrue);
    // Calendar weeks count whole weeks: last week met it, two weeks ago
    // did not, and this week can still make it.
    expect(h.streakUnit, StreakUnit.week);
    expect(h.currentStreak, 1);
    expect(h.longestStreak, 1);
  });

  test('a quit habit with one slip a month', () {
    final today = AppClock.today();
    final firstOfMonth = DateTime(today.year, today.month, 1);
    final slip = today.difference(firstOfMonth).inDays;
    final h = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      allowance: 1,
      logged: {slip: 1},
    );
    expect(h.goalValue(today), 1);
    expect(h.goalMetOn(today), isTrue);
    expect(h.isCompletedOn(today), isTrue);
    final twice = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      allowance: 1,
      logged: {slip: 1, 0: 1},
    );
    if (slip > 0) expect(twice.goalMetOn(today), isFalse);
  });

  test('a rolling window looks at the last seven days', () {
    final h = _habit(atMost: true, rolling: true, logged: {2: 2, 9: 5});
    final today = AppClock.today();
    expect(h.goalWindow(today).$1, today.addDays(-6));
    expect(h.goalValue(today), 2);
    expect(h.goalMetOn(today.addDays(-9)), isFalse);
    // The day that went over was nine days ago; the streak counts from the
    // day after it.
    expect(h.currentStreak, 9);
  });

  test('a scale goal looks at the average', () {
    final h = _habit(
      target: 4,
      quant: QuantKind.scale,
      logged: {ago(1, 1): 5, ago(1, 2): 3, ago(1, 3): 5},
    );
    final lastWeek = AppClock.today().addDays(-ago(1, 7));
    expect(h.goalValue(lastWeek, whole: true), closeTo(4.33, 0.01));
    expect(h.goalMetOn(lastWeek, whole: true), isTrue);
  });

  test('unanswered days can count as a value or be skipped', () {
    final under = _habit(
      atMost: true,
      period: GoalPeriod.day,
      unanswered: Unanswered.value,
      daysOld: 5,
    );
    final yesterday = AppClock.today().addDays(-1);
    expect(under.amountOn(yesterday), 0);
    expect(under.isCompletedOn(yesterday), isTrue);
    expect(under.longestStreak, greaterThanOrEqualTo(5));

    final skip = testHabit(
      id: 's',
      name: 'S',
      daysOld: 5,
      done: [AppClock.today().addDays(-4)],
    ).copyWith(unanswered: Unanswered.skipped);
    expect(skip.isNeutralOn(yesterday), isTrue);
    expect(skip.longestStreak, 1);
  });

  test('the new fields survive a round trip', () {
    final h = _habit(
      period: GoalPeriod.month,
      rolling: true,
      allowance: 2,
      unanswered: Unanswered.value,
      unansweredValue: 1.5,
    ).copyWith(section: HabitSection.occasional);
    final back = Habit.fromMap(h.toMap());
    expect(back.goalPeriod, GoalPeriod.month);
    expect(back.rollingWindow, isTrue);
    expect(back.allowance, 2);
    expect(back.section, HabitSection.occasional);
    expect(back.unanswered, Unanswered.value);
    expect(back.unansweredValue, 1.5);
  });

  test('only the slip that breaks the allowance is a failed day', () {
    final h = _habit(
      kind: HabitKind.negative,
      allowance: 1,
      logged: {ago(1, 2): 1, ago(1, 4): 1},
    );
    final today = AppClock.today();
    DateTime day(int a) => today.addDays(-a);
    expect(h.isAllowedSlipOn(day(ago(1, 2))), isTrue);
    expect(h.isFailDayOn(day(ago(1, 2))), isFalse);
    expect(h.isFailDayOn(day(ago(1, 4))), isTrue);
    // The clean days after the failed one stay clean.
    expect(h.isFailDayOn(day(ago(1, 5))), isFalse);
    expect(h.isCompletedOn(day(ago(1, 5))), isTrue);
    expect(h.isCompletedOn(day(ago(1, 4))), isFalse);
  });

  test('a weekly limit marks only the day that went over', () {
    final h = _habit(
      atMost: true,
      logged: {ago(1, 1): 2, ago(1, 3): 2, ago(1, 5): 1},
    );
    final today = AppClock.today();
    DateTime day(int a) => today.addDays(-a);
    expect(h.isFailDayOn(day(ago(1, 1))), isFalse);
    expect(h.isFailDayOn(day(ago(1, 3))), isTrue);
    expect(h.isFailDayOn(day(ago(1, 4))), isFalse);
    expect(h.isFailDayOn(day(ago(1, 5))), isTrue);
  });

  test('quiet days of amount habits are shaded when the streak runs through',
      () {
    final today = AppClock.today();
    DateTime day(int a) => today.addDays(-a);
    final under = _habit(atMost: true, logged: {ago(1, 1): 1, ago(2, 2): 4});
    // A quiet day while the weekly limit holds keeps the streak.
    expect(under.isQuietOn(day(ago(1, 2))), isTrue);
    // A day with an amount logged is not quiet.
    expect(under.isQuietOn(day(ago(1, 1))), isFalse);
    // Neither is a day after the limit broke.
    expect(under.isQuietOn(day(ago(2, 2))), isFalse);
    final target = _habit(target: 10, logged: {ago(1, 2): 6, ago(1, 5): 5});
    // Last week reached its 10: its quiet days count.
    expect(target.isQuietOn(day(ago(1, 3))), isTrue);
    // Two weeks ago had nothing: no shade.
    expect(target.isQuietOn(day(ago(2, 3))), isFalse);
  });

  test('a calendar month quit habit counts months', () {
    final today = AppClock.today();
    final lastMonth = DateTime(today.year, today.month - 1, 10);
    final slip = today.difference(lastMonth).inDays;
    final ok = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      allowance: 1,
      daysOld: 120,
      logged: {slip: 1},
    );
    expect(ok.streakUnit, StreakUnit.month);
    expect(ok.streakInDays, isFalse);
    // Last month used its one slip and still counts; so does this month.
    expect(ok.currentStreak, greaterThanOrEqualTo(2));
    final broken = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      allowance: 1,
      daysOld: 120,
      logged: {slip: 1, slip - 1: 1},
    );
    // Two slips broke last month: only this month counts.
    expect(broken.currentStreak, 1);
    final now = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      allowance: 0,
      daysOld: 120,
      logged: {0: 1},
    );
    // A slip today breaks this month at once.
    expect(now.currentStreak, 0);
  });

  test('a quit streak counts the days since the slip that broke it', () {
    final h = _habit(
      kind: HabitKind.negative,
      period: GoalPeriod.month,
      rolling: true,
      allowance: 1,
      daysOld: 120,
      logged: {61: 1, 60: 1},
    );
    expect(h.isFailDayOn(AppClock.today().addDays(-60)), isTrue);
    expect(h.currentStreak, 60);
    expect(h.longestStreak, 60);
  });

  Habit doIt(List<int> doneAgo) {
    final today = AppClock.today();
    return testHabit(id: 'd', name: 'D', daysOld: 80).copyWith(
      interval: HabitInterval.monthly,
      targetFrequency: 4,
      rollingWindow: true,
      completions: {
        for (final ago in doneAgo)
          today.addDays(-ago).dayKey: Completion(
            date: today.addDays(-ago).dayKey,
            count: 1,
          ),
      },
    );
  }

  test('a rolling frequency keeps a day streak while the window holds', () {
    final h = doIt([50, 45, 40, 35, 25, 20, 15, 10, 5]);
    expect(h.streakInDays, isTrue);
    expect(h.streakUnit, StreakUnit.day);
    expect(h.currentStreak, 51);
  });

  test('a broken rolling frequency restarts on the next done day', () {
    // 50 and 45 days ago never made four in any 30 days, so they never
    // counted; the streak starts on the first of the four that did.
    final h = doIt([50, 45, 20, 15, 10, 5]);
    expect(h.currentStreak, 21);
    expect(h.longestStreak, 21);
  });

  test('a calendar month counts whole months that met the rule', () {
    final today = AppClock.today();
    DateTime monthDay(int back, int day) =>
        DateTime(today.year, today.month - back, day);
    Habit monthly(List<DateTime> days) =>
        testHabit(id: 'm', name: 'M', daysOld: 120).copyWith(
          interval: HabitInterval.monthly,
          targetFrequency: 4,
          completions: {
            for (final d in days) d.dayKey: Completion(date: d.dayKey, count: 1),
          },
        );
    final twoFull = [
      for (final back in [1, 2])
        for (final day in [2, 9, 16, 23]) monthDay(back, day),
    ];
    final h = monthly(twoFull);
    expect(h.streakUnit, StreakUnit.month);
    expect(h.streakInDays, isFalse);
    // Two full months; this one is still open and can make it.
    final daysLeft = DateTime(today.year, today.month + 1, 0).day - today.day + 1;
    expect(h.currentStreak, daysLeft >= 4 ? 2 : 0);
    // Four this month as well: three months.
    final three = monthly([
      ...twoFull,
      for (var i = 0; i < 4 && i < today.day; i++) monthDay(0, 1 + i),
    ]);
    if (today.day >= 4) expect(three.currentStreak, 3);
    // A month in between with only one: the streak starts over after it.
    final gap = monthly([
      for (final day in [2, 9, 16, 23]) monthDay(3, day),
      monthDay(2, 5),
      for (final day in [2, 9, 16, 23]) monthDay(1, day),
    ]);
    expect(gap.longestStreak, 1);
  });


  test('a rolling frequency never counts while the rule was not met', () {
    // Twice in the last 30 days is not four: no streak at all.
    expect(doIt([20, 19]).currentStreak, 0);
    expect(doIt([20, 19]).longestStreak, 0);
    // Four in a row 60 days ago held for 30 days, until the first dropped
    // out of the window.
    final old = doIt([60, 59, 58, 57]);
    expect(old.currentStreak, 0);
    expect(old.longestStreak, 30);
    // Four in the last 30 days today: counted from the first of them.
    expect(doIt([12, 8, 3, 0]).currentStreak, 13);
  });

  test('a calendar month with too few is no streak', () {
    final today = AppClock.today();
    final lastEnd = DateTime(today.year, today.month, 0);
    final h = testHabit(id: 'c', name: 'C', daysOld: 70).copyWith(
      interval: HabitInterval.monthly,
      targetFrequency: 4,
      completions: {
        for (final d in [lastEnd.addDays(-1), lastEnd])
          d.dayKey: Completion(date: d.dayKey, count: 1),
      },
    );
    // Only twice last month: no month met the rule.
    expect(h.longestStreak, 0);
  });
}
