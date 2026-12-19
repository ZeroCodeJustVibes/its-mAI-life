import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';
import 'package:its_mai_life/features/planner/pages/day_planner_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  int h(int hour, [int min = 0]) => hour * 60 + min;

  DayPlan plan(DateTime day) => planDay(
    day: day,
    wake: h(7),
    bed: h(23),
    events: [(start: h(13), end: h(15), title: 'Strategy workshop', lead: 0)],
    work: (start: h(8), minutes: h(4), commute: 0),
    workout: (title: 'Zone 2 run', minutes: 60, shower: 20),
    tasks: const [PlanTask(id: 'a', title: 'Einkaufen bei Migros', minutes: 40)],
  );

  test('stops after long stretches, twists on routines, a first time, the evening', () {
    final day = DateTime(2026, 12, 20);
    final s = timeSuggestions(day, plan(day));
    final kinds = s.map((x) => x.kind).toList();
    expect(kinds.where((k) => k == PlanKind.stop).length, inInclusiveRange(1, 3));
    // The workshop (2 h) ends with a stop.
    expect(s.any((x) => x.kind == PlanKind.stop && x.at == h(15)), isTrue);
    final twists = s.where((x) => x.forItem != null).toList();
    expect(twists.map((x) => x.forItem!.title), containsAll(['Zone 2 run', 'Einkaufen bei Migros']));
    expect(twists.firstWhere((x) => x.forItem!.title == 'Zone 2 run').idea.fits, contains(TwistFor.run));
    expect(twists.firstWhere((x) => x.forItem!.title.startsWith('Einkauf')).idea.fits, contains(TwistFor.shopping));
    expect(kinds, contains(PlanKind.first));
    expect(s.last.kind, PlanKind.evening);
    // The same day gives the same suggestions.
    expect(timeSuggestions(day, plan(day)).map((x) => x.idea.id), s.map((x) => x.idea.id));
  });

  test('no idea twice in a row of kind, none more than twice in 30 days', () {
    final start = DateTime(2027, 1, 1);
    final picks = <(DateTime, TimeIdea)>[];
    for (var i = 0; i < 60; i++) {
      final d = start.addDays(i);
      // None at all once every idea had its two turns: better none than a routine.
      if (TimeLayerStore.pick(d, 'first', firstIdeas) case final idea?) picks.add((d, idea));
    }
    expect(picks.length, greaterThan(30));
    for (var i = 1; i < picks.length; i++) {
      if (picks[i].$1.difference(picks[i - 1].$1).inDays == 1) {
        expect(picks[i].$2.category, isNot(picks[i - 1].$2.category));
      }
    }
    for (final (d, idea) in picks) {
      final within = picks.where((p) => p.$2.id == idea.id && !p.$1.isBefore(d.addDays(-29)) && !p.$1.isAfter(d));
      expect(within.length, lessThanOrEqualTo(2));
    }
  });

  test('switched off, there are none', () async {
    await TimeLayerStore.setEnabled(false);
    expect(timeSuggestions(DateTime(2026, 12, 21), plan(DateTime(2026, 12, 21))), isEmpty);
    await TimeLayerStore.setEnabled(true);
  });

  testWidgets('the plan shows the evening anchor and takes a note', (tester) async {
    await pumpScreen(tester, const DayPlannerPage());
    await tester.pumpAndSettle();
    expect(find.text('Time factor'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('evening-note')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const ValueKey('evening-note')), 'A new bakery on the way');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(TimeLayerStore.note(AppClock.today()), 'A new bakery on the way');
    expect(timeFactor(AppClock.today()), 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
