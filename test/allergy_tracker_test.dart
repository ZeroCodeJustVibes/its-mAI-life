import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/allergies.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/allergy_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_day.dart';
import 'package:its_mai_life/services/backup_archive.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  Habit allergy() => testHabit(
    id: 'al',
    name: 'Allergies',
    kind: HabitKind.quantitative,
    perDayTarget: 0,
  ).copyWith(special: 'allergy', tracking: true);

  test('a reaction keeps allergen and symptom together, and the breakdown counts them', () async {
    final today = AppClock.today();
    await Measurements.save(
      MeasureType.allergy,
      newReaction('Birch', 'Itchy eyes', 6, today.add(const Duration(hours: 9))),
    );
    await Measurements.save(
      MeasureType.allergy,
      newReaction('Birch', 'Sneezing', 4, today.add(const Duration(hours: 10))),
    );
    await Measurements.save(
      MeasureType.allergy,
      newReaction('Cat', 'Itchy eyes', 8, today.add(const Duration(hours: 18))),
    );
    final r = reactionOf(reactionsOn(today).first);
    expect((r.allergen, r.symptom), ('Birch', 'Itchy eyes'));
    final b = reactionBreakdown(reactionsOn(today));
    expect(b.allergens['Birch']!.n, 2);
    expect(b.symptoms['Itchy eyes']!.mean, 7);
    expect(b.combos['Cat · Itchy eyes']!.n, 1);
    expect(recentCombos().first.allergen, 'Cat');
    expect(AllergyLists.clean('a|b'), 'a/b');
    expect(newReaction('x', 'y', 14, today).value, 10);
    expect(backupSettingKeys, containsAll(['lifeAllergy', 'lifeMeasure_allergy']));
    expect(isEntryTracker(allergy()), isTrue);
  });

  testWidgets('the sheet logs one reaction per symptom, and a tap logs a combination again', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [allergy()]);
    await pumpScreen(tester, const SizedBox());
    final habits = tester.element(find.byType(SizedBox).first).read<HabitsController>();
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: AllergyCard(habit: habits.byId('al')!)),
      ),
    );
    expect(find.text('No reaction yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('allergy-log')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('allergen-Grass')));
    await tester.tap(find.byKey(const ValueKey('allergy-symptom-Sneezing')));
    await tester.tap(find.byKey(const ValueKey('allergy-symptom-Itchy eyes')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('allergy-save')));
    await tester.tap(find.byKey(const ValueKey('allergy-save')));
    // Each write after the other: give each its real time.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final logged = reactionsOn(today);
    expect(logged.map((m) => reactionOf(m).symptom), unorderedEquals(['Sneezing', 'Itchy eyes']));
    expect(logged.every((m) => reactionOf(m).allergen == 'Grass'), isTrue);
    final now = tester.element(find.byType(AllergyCard)).read<HabitsController>();
    expect(now.byId('al')!.amountOn(today), 4);

    await tester.tap(find.byKey(const ValueKey('allergy-quick-Grass-Sneezing')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    expect(reactionsOn(today).length, 3);
    expect(find.text('3 reactions today'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('allergens are set up in the settings', (tester) async {
    await pumpScreen(tester, const AllergySettingsPage());
    await tester.tap(find.byKey(const ValueKey('allergen-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('allergy-new-name')), 'Ragweed');
    await tester.tap(find.byKey(const ValueKey('allergy-new-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(AllergyLists.allergens(), contains('Ragweed'));
    expect(find.text('Ragweed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
