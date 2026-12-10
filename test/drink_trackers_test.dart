import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  Future<void> drink(String tag, double value, DateTime at) => Measurements.save(
    MeasureType.drink,
    Measurement(id: '$tag-${at.millisecondsSinceEpoch}', at: at, value: value, tag: tag),
  );

  testWidgets('the old drinks tracker splits into caffeine and alcohol, both limits', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'd', name: 'Drinks', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
        special: 'drinks',
        tracking: true,
      ),
    ]);
    await tester.runAsync(() async {
      await drink('coffee', 80, today.add(const Duration(hours: 9)));
      await drink('espresso', 60, today.add(const Duration(hours: 15)));
      await drink('wine', 1.2, today.add(const Duration(hours: 20)));
    });
    await pumpScreen(tester, const SizedBox());
    final context = tester.element(find.byType(SizedBox).first);
    await tester.runAsync(() => splitDrinksTracker(context));
    final habits = context.read<HabitsController>();
    final caffeine = habits.habits.firstWhere((h) => h.special == 'caffeine');
    final alcohol = habits.habits.firstWhere((h) => h.special == 'alcohol');
    expect(caffeine.id, 'd');
    expect(caffeine.atMost, isTrue);
    expect(caffeine.perDayTarget, 400);
    expect(alcohol.atMost, isTrue);
    expect(alcohol.perDayTarget, 1);
    expect(caffeine.amountOn(today), 140);
    expect(alcohol.amountOn(today), closeTo(1.2, 0.001));
    expect(habits.habits.where((h) => h.special == 'drinks'), isEmpty);
    // A second run changes nothing.
    await tester.runAsync(() => splitDrinksTracker(context));
    expect(habits.habits.where((h) => h.special == 'alcohol').length, 1);
  });

  testWidgets('each tracker page shows its own drinks and stats', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'c', name: 'Caffeine', kind: HabitKind.quantitative, perDayTarget: 100).copyWith(
        special: 'caffeine',
        atMost: true,
      ),
      testHabit(id: 'a', name: 'Alcohol', kind: HabitKind.quantitative, perDayTarget: 2).copyWith(
        special: 'alcohol',
        atMost: true,
      ),
    ]);
    await tester.runAsync(() async {
      await drink('coffee', 80, today.add(const Duration(hours: 9)));
      await drink('coffee', 80, today.add(const Duration(hours: 16)));
      await drink('beer', 1, today.add(const Duration(hours: 20)));
    });
    await pumpScreen(tester, const DrinkTrackerPage(habitId: 'c'));
    expect(find.text('Days over limit'), findsOneWidget);
    expect(find.text('Last caffeine, avg.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('By drink'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('By time of day'), findsOneWidget);
    expect(find.text('Beer'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, const DrinkTrackerPage(habitId: 'a'));
    expect(find.text('Per drinking day'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('By drink'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('By week'), findsOneWidget);
    expect(find.textContaining('Coffee'), findsNothing);
  });
}
