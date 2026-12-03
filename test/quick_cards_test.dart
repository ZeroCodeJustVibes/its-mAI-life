// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/widgets/scale_faces.dart';
import 'package:its_mai_life/features/special/widgets/quick_cards.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('drinks and mood cards log with one tap', (tester) async {
    await seedHabits(tester, [
      testHabit(
        id: 'w',
        name: 'Drinks',
        kind: HabitKind.quantitative,
        perDayTarget: 2000,
        unitLabel: 'ml',
      ).copyWith(special: 'water', incrementAmount: 250),
      testHabit(
        id: 'm',
        name: 'Mood',
        kind: HabitKind.quantitative,
        perDayTarget: 0,
        order: 1,
      ).copyWith(special: 'mood', quantKind: QuantKind.scale),
    ]);
    await pumpScreen(tester, const HomePage());
    expect(find.byType(DrinksCard), findsOneWidget);
    expect(find.byType(MoodCard), findsOneWidget);

    await tester.tap(find.text('+500 ml'));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(HomePage));
    final habits = Provider.of<HabitsController>(ctx, listen: false);
    final today = AppClock.today();
    expect(habits.byId('w')!.amountOn(today), 500);

    await tester.tap(
      find.descendant(
        of: find.byType(MoodCard),
        matching: find.byType(ScaleFace),
      ).at(3),
    );
    await tester.pumpAndSettle();
    expect(habits.byId('m')!.amountOn(today), 4);
  });
}
