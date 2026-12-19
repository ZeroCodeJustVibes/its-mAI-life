import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/medications.dart';
import 'package:its_mai_life/features/trackers/widgets/medication_tracker.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('medications keep their dose and plan', () async {
    await MedicationList.save(const [Medication('Ibuprofen', dose: '400 mg'), Medication('Vitamin D', perDay: 1)]);
    final all = MedicationList.all();
    expect(all.map((m) => m.name), ['Ibuprofen', 'Vitamin D']);
    expect(all.first.dose, '400 mg');
    expect(plannedPerDay(all), 1);
  });

  testWidgets('a tap on a medication logs an intake and counts the day', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 'm', name: 'Medication', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
        special: 'medication',
        tracking: true,
      ),
    ]);
    await tester.runAsync(() => MedicationList.save(const [Medication('Vitamin D', dose: '1000 IE', perDay: 2)]));
    await pumpScreen(tester, const SizedBox());
    final context = tester.element(find.byType(SizedBox).first);
    final habits = context.read<HabitsController>();
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: MedicationCard(habit: habits.byId('m')!)),
      ),
    );
    expect(find.text('Today 0 of 2 taken'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('med-take-Vitamin D')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(intakesOn(today).single.note, '1000 IE');
    expect(find.text('Today 1 of 2 taken'), findsOneWidget);
    expect(find.textContaining('Vitamin D 1000 IE ·'), findsOneWidget);
    final now = tester.element(find.byType(MedicationCard)).read<HabitsController>();
    expect(now.byId('m')!.amountOn(today), 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('medications are set up in their settings', (tester) async {
    await pumpScreen(tester, const MedicationSettingsPage());
    await tester.tap(find.byKey(const ValueKey('med-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('med-dialog-name')), 'Ibuprofen');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('med-dialog-save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(MedicationList.all().single.name, 'Ibuprofen');
    expect(find.text('Ibuprofen'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
