import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

Habit _habit({
  required HabitKind kind,
  required int daysOld,
  double dailyCost = 8,
  List<DateTime> relapses = const [],
}) =>
    Habit(
      id: 'h',
      name: 'Smoke',
      color: const Color(0xFF00FF00),
      order: 0,
      kind: kind,
      dailyCost: dailyCost,
      createdAt: AppClock.now().subtract(Duration(days: daysOld)),
      completions: {
        for (final day in relapses)
          day.dayKey: Completion(date: day.dayKey, count: 1),
      },
    );

void main() {
  final today = AppClock.now();

  test('the day it was created already counts as clean', () {
    expect(_habit(kind: HabitKind.negative, daysOld: 0).cleanDays, 1);
  });

  test('every day without a relapse counts as clean', () {
    final habit = _habit(kind: HabitKind.negative, daysOld: 9);

    expect(habit.cleanDays, 10);
    expect(habit.moneySaved, 0); // money is not tracked
  });

  test('a relapse breaks the clean run', () {
    final habit = _habit(
      kind: HabitKind.negative,
      daysOld: 9,
      relapses: [today.subtract(const Duration(days: 2)), today],
    );

    expect(habit.cleanDays, 8);
    expect(habit.moneySaved, 0); // money is not tracked
  });

  test('a relapse older than the habit pulls its start back', () {
    final habit = _habit(
      kind: HabitKind.negative,
      daysOld: 3,
      relapses: [today.addDays(-40)],
    );

    expect(habit.cleanDays, 40);
    expect(habit.moneySaved, 0); // money is not tracked
  });

  test('a stored cost is kept but never shown', () {
    final habit = _habit(kind: HabitKind.negative, daysOld: 9);

    expect(habit.hasCost, false);
    expect(habit.moneySaved, 0); // money is not tracked
  });

  test('only avoid habits save money', () {
    final habit = _habit(kind: HabitKind.positive, daysOld: 9);

    expect(habit.hasCost, false);
    expect(habit.cleanDays, 0);
    expect(habit.moneySaved, 0); // money is not tracked
  });
}
