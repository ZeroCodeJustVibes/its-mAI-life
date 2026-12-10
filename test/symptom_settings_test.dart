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
}
