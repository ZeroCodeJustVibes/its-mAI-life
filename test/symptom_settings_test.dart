import 'package:provider/provider.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/trackers/data/symptom_list.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('own symptoms are kept once, and built-in ones can be hidden', () async {
    expect(await SymptomList.add('Migraine'), isTrue);
    expect(await SymptomList.add(' migraine '), isFalse);
    await SymptomList.rename('Migraine', 'Migräne');
    expect(SymptomList.own, ['Migräne']);
    await SymptomList.setShown('cold', false);
    expect(SymptomList.hidden, {'cold'});
    await SymptomList.setShown('cold', true);
    expect(SymptomList.hidden, isEmpty);
    await SymptomList.remove('Migräne');
    expect(SymptomList.own, isEmpty);
  });

  testWidgets('the settings page adds a symptom and offers it', (tester) async {
    await pumpScreen(tester, const SymptomSettingsPage());
    expect(find.text('Symptom settings'), findsOneWidget);
    expect(find.textContaining('drink', findRichText: true), findsNothing);
    await tester.tap(find.text('Add symptom'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Migraine');
    await tester.tap(find.text('Save'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Migraine'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Cold'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(SymptomSettingsPage));
    final names = symptomNames(context, const []);
    expect(names, contains('Migraine'));
    expect(names, isNot(contains('Cold')));
  });

  testWidgets('a symptom logs with one tap, as bad as last time', (tester) async {
    final today = AppClock.today();
    await seedHabits(tester, [
      testHabit(id: 's', name: 'Symptoms', kind: HabitKind.quantitative, perDayTarget: 0).copyWith(
        special: 'symptoms',
        tracking: true,
      ),
    ]);
    await tester.runAsync(
      () => Measurements.save(
        MeasureType.symptom,
        Measurement(id: 'old', at: today.subtract(const Duration(days: 3)), value: 7, tag: 'Migraine'),
      ),
    );
    await pumpScreen(tester, const SizedBox());
    final habit = tester.element(find.byType(SizedBox).first).read<HabitsController>().byId('s')!;
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: SymptomsCard(habit: habit)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('symptom-quick-Migraine')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final todays = Measurements.of(MeasureType.symptom).where((m) => m.at.atMidnight == today).toList();
    expect(todays.single.tag, 'Migraine');
    expect(todays.single.value, 7);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
