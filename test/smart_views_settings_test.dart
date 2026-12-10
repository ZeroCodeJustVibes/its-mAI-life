import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/today/smart_settings.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('templates leave out smart habits and trackers', (tester) async {
    await pumpScreen(tester, const TemplatesPage());
    expect(find.text('Sleep'), findsNothing);
    expect(find.text('Caffeine'), findsNothing);
    expect(find.text('Drink water'), findsWidgets);
  });

  testWidgets('smart views switch a tracker on, onto Home and off again', (tester) async {
    await pumpScreen(tester, const SmartViewsSettingsPage());
    final row = find.ancestor(of: find.text('Caffeine'), matching: find.byType(Row)).first;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final switches = find.descendant(of: row, matching: find.byType(Switch));
    expect(switches, findsNWidgets(2));
    expect(tester.widget<Switch>(switches.last).onChanged, isNull);

    await tester.tap(switches.first);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    final habits = tester.element(find.byType(SmartViewsSettingsPage)).read<HabitsController>();
    final caffeine = habits.habits.singleWhere((h) => h.special == 'caffeine');
    expect(caffeine.atMost, isTrue);

    final row2 = find.ancestor(of: find.text(caffeine.name), matching: find.byType(Row)).first;
    await tester.tap(find.descendant(of: row2, matching: find.byType(Switch)).last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(HomeTrackers.shows(caffeine.id), isTrue);

    await tester.tap(find.descendant(of: row2, matching: find.byType(Switch)).first);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(habits.habits.where((h) => h.special == 'caffeine'), isEmpty);
    expect(habits.archived.single.special, 'caffeine');
    // Let the home widget's delayed sync run.
    await tester.pump(const Duration(seconds: 1));
  });
}
