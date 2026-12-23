import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/meals.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/meal_tracker.dart';
import 'package:its_mai_life/services/backup_archive.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('a meal of several foods knows whether it had carbs and when the day ended', () async {
    await FoodList.save(const [Food('Pasta', carbs: true), Food('Vegetables'), Food('Meat')]);
    final today = AppClock.today();
    final lunch = newMeal(['Pasta', 'Vegetables', 'Meat'], today.add(const Duration(hours: 12, minutes: 30)));
    final dinner = newMeal(['Vegetables', 'Meat'], today.add(const Duration(hours: 20)));
    await Measurements.save(MeasureType.meal, lunch);
    await Measurements.save(MeasureType.meal, dinner);
    expect(mealFoods(lunch), ['Pasta', 'Vegetables', 'Meat']);
    expect(mealHasCarbs(lunch), isTrue);
    expect(mealHasCarbs(dinner), isFalse);
    final t = mealTimes(today);
    expect(t.last, dinner.at);
    expect(t.lastCarbs, lunch.at);
    expect(FoodList.clean('a|b'), 'a/b');
    expect(backupSettingKeys, containsAll(['lifeFoods', 'lifeMeasure_meal']));
  });

  testWidgets('a dish logs with one tap, and its time can be changed afterwards', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'e', name: 'Meals', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
        special: 'meals',
        tracking: true,
      ),
    ]);
    await tester.runAsync(() => FoodList.save(const [Food('Muesli', carbs: true, dish: true)]));
    await pumpScreen(tester, const SizedBox());
    final habits = tester.element(find.byType(SizedBox).first).read<HabitsController>();
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: MealCard(habit: habits.byId('e')!)),
      ),
    );
    expect(find.text('No meal yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meal-eat-Muesli')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final meal = mealsOn(today).single;
    expect(mealHasCarbs(meal), isTrue);
    expect(find.textContaining('1 meals'), findsOneWidget);
    final now = tester.element(find.byType(MealCard)).read<HabitsController>();
    expect(now.byId('e')!.amountOn(today), 1);

    // Later: the same meal, an hour earlier.
    final earlier = newMeal(mealFoods(meal), meal.at.subtract(const Duration(hours: 1)), id: meal.id);
    await tester.runAsync(() => Measurements.save(MeasureType.meal, earlier));
    await tester.pumpAndSettle();
    expect(mealsOn(today).single.at, earlier.at);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('foods are set up in the settings, carbs marked', (tester) async {
    await pumpScreen(tester, const MealSettingsPage());
    await tester.tap(find.byKey(const ValueKey('food-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('food-dialog-name')), 'Rice');
    await tester.tap(find.byKey(const ValueKey('food-dialog-carbs')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('food-dialog-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final rice = FoodList.all().single;
    expect((rice.name, rice.carbs, rice.dish), ('Rice', true, false));
    expect(find.text('Rice'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a meal is put together from several ingredients in the sheet', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'e', name: 'Meals', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
        special: 'meals',
        tracking: true,
      ),
    ]);
    await tester.runAsync(() => FoodList.save(const [Food('Pasta', carbs: true), Food('Vegetables')]));
    await pumpScreen(tester, const SizedBox());
    final habits = tester.element(find.byType(SizedBox).first).read<HabitsController>();
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: MealCard(habit: habits.byId('e')!)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('meal-log')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meal-food-Pasta')));
    await tester.tap(find.byKey(const ValueKey('meal-food-Vegetables')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('meal-save')));
    await tester.tap(find.byKey(const ValueKey('meal-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final meal = mealsOn(today).single;
    expect(mealFoods(meal), unorderedEquals(['Pasta', 'Vegetables']));
    expect(mealHasCarbs(meal), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
