// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/widgets/habit_goal_cards.dart';

import 'support/app_harness.dart';

Habit _pushups({double minimum = 0, double logged = 0, bool atMost = false}) {
  final today = AppClock.today();
  return testHabit(
    id: 'push',
    name: 'Push-ups',
    kind: HabitKind.quantitative,
    perDayTarget: 50,
  ).copyWith(
    minimumAmount: minimum,
    atMost: atMost,
    completions: {
      if (logged > 0)
        today.dayKey: Completion(date: today.dayKey, count: logged),
    },
  );
}

void main() {
  useEmptyStore();
  final today = AppClock.today();

  group('minimum on bad days', () {
    test('without a minimum the goal has to be reached', () {
      expect(_pushups(logged: 10).isCompletedOn(today), isFalse);
      expect(_pushups(logged: 10).isPartialOn(today), isFalse);
    });

    test('reaching the minimum keeps the streak as a partial day', () {
      final habit = _pushups(minimum: 10, logged: 12);
      expect(habit.isCompletedOn(today), isTrue);
      expect(habit.isPartialOn(today), isTrue);
      expect(habit.currentStreak, 1);
    });

    test('reaching the goal is a full day', () {
      final habit = _pushups(minimum: 10, logged: 50);
      expect(habit.isCompletedOn(today), isTrue);
      expect(habit.isPartialOn(today), isFalse);
    });

    test('below the minimum is not done', () {
      expect(_pushups(minimum: 10, logged: 5).isCompletedOn(today), isFalse);
    });

    test('a minimum means nothing for a limit habit', () {
      final habit = _pushups(minimum: 10, logged: 12, atMost: true);
      expect(habit.hasMinimum, isFalse);
    });
  });

  test('new fields survive a backup and old backups read defaults', () {
    final habit = _pushups(minimum: 10).copyWith(
      holdAmount: 10,
      stackAfter: 'coffee',
      special: 'workout',
    );
    final back = Habit.fromMap(habit.toMap());
    expect(back.minimumAmount, 10);
    expect(back.holdAmount, 10);
    expect(back.stackAfter, 'coffee');
    expect(back.special, 'workout');
    final old = Habit.fromMap(
      testHabit(id: 'x', name: 'X').toMap()
        ..remove('minimumAmount')
        ..remove('holdAmount'),
    );
    expect(old.minimumAmount, 0);
    expect(old.holdAmount, 0);
    expect(old.stackAfter, '');
    expect(old.special, '');
  });

  test('goals map onto habit kinds and back', () {
    for (final goal in HabitGoal.values) {
      final (kind, most) = kindOf(goal);
      expect(goalOf(kind, most), goal);
    }
  });

  testWidgets('a locked amount habit can only switch between amount goals', (
    tester,
  ) async {
    HabitKind? kind;
    bool? most;
    await pumpScreen(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => HabitGoalCards(
            kind: kind ?? HabitKind.quantitative,
            atMost: most ?? false,
            locked: true,
            color: Colors.teal,
            target: 2000,
            unit: 'ml',
            onChanged: (k, m) => setState(() {
              kind = k;
              most = m;
            }),
          ),
        ),
      ),
    );
    expect(find.textContaining('2000 ml or more'), findsOneWidget);

    await tester.tap(find.text('Do it'));
    await tester.pump();
    expect(kind, isNull);

    await tester.tap(find.text('Stay under'));
    await tester.pumpAndSettle();
    expect(kind, HabitKind.quantitative);
    expect(most, isTrue);
  });
}
