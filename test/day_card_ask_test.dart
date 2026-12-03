// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/today/day_cards.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('a habit set to "Start my day" is ticked off in that card', (
    tester,
  ) async {
    await seedHabits(tester, [
      testHabit(id: 'v', name: 'Vitamins').copyWith(askIn: DayCardAsk.start),
      testHabit(id: 'r', name: 'Read', order: 1),
    ]);
    await pumpScreen(
      tester,
      const HomePage(),
      settings: {
        DayCardsController.storeKey: {'start': true, 'end': false},
        'lifeProfile': {'wakeMinute': 0},
      },
    );
    final card = find.ancestor(
      of: find.text('Good morning'),
      matching: find.byType(Card),
    );
    final tile = find.descendant(
      of: card,
      matching: find.widgetWithText(CheckboxListTile, 'Vitamins'),
    );
    expect(tile, findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.widgetWithText(CheckboxListTile, 'Read'),
      ),
      findsNothing,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(HomePage));
    final habits = Provider.of<HabitsController>(ctx, listen: false);
    expect(habits.byId('v')!.isCompletedOn(AppClock.today()), isTrue);
    final cards = Provider.of<DayCardsController>(ctx, listen: false);
    expect(cards.startEnabled, isTrue);
  });

  test('askIn survives saving', () {
    final h = testHabit(id: 'v', name: 'V').copyWith(askIn: DayCardAsk.end);
    expect(Habit.fromMap(h.toMap()).askIn, DayCardAsk.end);
    expect(Habit.fromMap(testHabit(id: 'x', name: 'X').toMap()).askIn,
        DayCardAsk.none);
  });
}
