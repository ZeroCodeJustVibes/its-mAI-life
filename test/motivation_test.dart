// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/motivation/data/motivation.dart';
import 'package:its_mai_life/features/motivation/pages/motivation_page.dart';

import 'support/app_harness.dart';

final _today = AppClock.today();

Habit _daily(String id, Set<int> doneAgo, {int age = 9, double count = 1}) =>
    testHabit(id: id, name: id).copyWith(
      createdAt: _today.addDays(-age),
      completions: {
        for (final i in doneAgo)
          _today.addDays(-i).dayKey: Completion(
            date: _today.addDays(-i).dayKey,
            count: count,
          ),
      },
    );

void main() {
  useEmptyStore();

  test('levels grow with points', () {
    expect(MotivationRules.levelFor(0), 0);
    expect(MotivationRules.levelFor(99), 0);
    expect(MotivationRules.levelFor(100), 1);
    expect(MotivationRules.levelFor(300), 2);
    expect(MotivationRules.levelFor(599), 2);
  });

  test('habit days, perfect days and discipline', () {
    final a = _daily('a', {0, 1, 2});
    final b = _daily('b', {0, 1});
    final s = MotivationSummary.compute(
      habits: [a, b],
      tasks: const [],
      today: _today,
    );
    expect(s.habitDays, 5);
    expect(s.perfectDays, 2);
    // 5 habit days × 10 + 2 perfect days × 25.
    expect(s.earned, 100);
    expect(s.todayPoints, 45);
    // 20 scheduled habit-days over 10 days, 5 done.
    expect(s.discipline, 25);
    expect(s.level, 1);
  });

  test('an unfinished today does not lower discipline', () {
    final a = _daily('a', {1, 2}, age: 2);
    final s = MotivationSummary.compute(
      habits: [a],
      tasks: const [],
      today: _today,
    );
    expect(s.discipline, 100);
  });

  test('minimum days count half', () {
    final h =
        testHabit(
          id: 'w',
          name: 'Water',
          kind: HabitKind.quantitative,
          perDayTarget: 8,
        ).copyWith(
          minimumAmount: 2,
          createdAt: _today.addDays(-1),
          completions: {
            _today.addDays(-1).dayKey: Completion(
              date: _today.addDays(-1).dayKey,
              count: 3,
            ),
          },
        );
    final s = MotivationSummary.compute(
      habits: [h],
      tasks: const [],
      today: _today,
    );
    expect(s.partialDays, 1);
    expect(s.discipline, 50);
  });

  test('urgent and on-time tasks earn more', () {
    final s = MotivationSummary.compute(
      habits: const [],
      tasks: [
        DoneTask(doneAt: _today),
        DoneTask(doneAt: _today, urgent: true, onTime: true),
      ],
      today: _today,
      spent: 10,
    );
    expect(s.earned, 5 + 20);
    expect(s.urgentTasks, 1);
    expect(s.balance, 15);
  });

  test('achievement tiers', () {
    const a = Achievement(AchievementMetric.bestStreak, [7, 30, 100]);
    expect(a.tierFor(3), 0);
    expect(a.tierFor(30), 2);
    expect(a.nextFor(30), 100);
    expect(a.nextFor(100), isNull);
  });

  test('rewards survive a round trip', () {
    const r = Reward(id: 'x', name: 'Movie', cost: 300, redeemed: 2);
    final back = Reward.fromMap(r.toMap());
    expect(back.name, 'Movie');
    expect(back.cost, 300);
    expect(back.redeemed, 2);
  });

  testWidgets('the motivation page shows level and achievements', (
    tester,
  ) async {
    await seedHabits(tester, [
      _daily('a', {0, 1, 2}),
    ]);
    await pumpScreen(tester, const MotivationPage());
    expect(find.text('Level 1'), findsOneWidget);
    expect(find.text('Unbroken'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Add reward'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Add reward'), findsOneWidget);
  });
}
