import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/planner/pages/day_planner_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  final day = DateTime(2026, 12, 16);
  int h(int hour, [int min = 0]) => hour * 60 + min;

  test('events are fixed, work and workout around them, tasks in the gaps', () {
    final p = planDay(
      day: day,
      wake: h(7),
      bed: h(23),
      events: [(start: h(18), end: h(19), title: 'Dentist', lead: 30)],
      work: (start: h(9), minutes: 480, commute: 25),
      workout: (title: 'Zone 2 run', minutes: 60, shower: 20),
      tasks: [
        const PlanTask(id: 'a', title: 'Taxes', minutes: 90, priority: 3),
        PlanTask(id: 'b', title: 'Call mum', minutes: 15, due: day),
        const PlanTask(id: 'c', title: 'Huge', minutes: 400),
      ],
    );
    PlanItem of(String t) => p.items.firstWhere((i) => i.title == t && i.kind != PlanKind.travel);
    expect(of('Dentist').start, h(18));
    // The way there: the event's reminder; to work and back: the commute.
    final travel = p.items.firstWhere((i) => i.kind == PlanKind.travel);
    expect((travel.start, travel.end), (h(17, 30), h(18)));
    expect(
      [
        for (final i in p.items)
          if (i.kind == PlanKind.commute) (i.start, i.end),
      ],
      [
        (h(8, 35), h(9)),
        (h(17), h(17, 25)),
      ],
    );
    // The workout with its shower goes after work, not into the way there
    // or the event: there is no room before 17:30, so after the dentist.
    final run = of('Zone 2 run');
    final shower = p.items.firstWhere((i) => i.kind == PlanKind.shower);
    expect(run.start, greaterThanOrEqualTo(h(19)));
    expect(shower.start, run.end);
    expect(shower.minutes, 20);
    // Due first, then important; nothing overlaps a fixed block.
    final call = of('Call mum');
    final taxes = of('Taxes');
    expect(call.start, lessThan(taxes.start));
    for (final t in [call, taxes]) {
      expect(t.end <= h(8, 35) || t.start >= h(17, 25), isTrue);
      expect(t.end <= h(17, 30) || t.start >= h(19), isTrue);
    }
    expect(p.unplanned.single.id, 'c');
  });

  test('today plans from now on', () {
    final p = planDay(
      day: day,
      wake: h(7),
      bed: h(23),
      now: h(15, 2),
      tasks: const [PlanTask(id: 'a', title: 'A', minutes: 30)],
    );
    expect(p.items.firstWhere((i) => i.title == 'A').start, h(15, 5));
  });

  test('a wake time for a day is kept', () async {
    await PlannerPrefs.setWake(AppClock.today(), h(6, 15));
    expect(PlannerPrefs.wakeOn(AppClock.today()), h(6, 15));
    expect(PlannerPrefs.workStart, h(9));
  });

  testWidgets('the planner lays out a day', (tester) async {
    await pumpScreen(tester, const DayPlannerPage());
    await tester.pumpAndSettle();
    expect(find.text('Day plan'), findsOneWidget);
    expect(find.text('Get up'), findsOneWidget);
    expect(find.text('Wind down'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('planner-day-1')));
    await tester.pumpAndSettle();
    expect(find.text('Get up'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('get up: the sleep goal, a time set, or the end of last night', () async {
    final today = AppClock.today();
    expect(PlannerPrefs.wakeFor(today.addDays(3), h(7)), (minute: h(7), source: WakeSource.goal));
    await PlannerPrefs.setWake(today.addDays(3), h(6));
    expect(PlannerPrefs.wakeFor(today.addDays(3), h(7)).source, WakeSource.set);
    // Set the evening before, then slept until 7:40: the night counts.
    final tomorrow = today.addDays(1);
    await PlannerPrefs.setWake(tomorrow, h(6));
    final end = tomorrow.add(const Duration(hours: 7, minutes: 40));
    expect(PlannerPrefs.wakeFor(tomorrow, h(7), sleepEnd: end), (minute: h(7, 40), source: WakeSource.slept));
    // Corrected after getting up: the correction counts.
    final night = DateTime.now().subtract(const Duration(minutes: 5));
    await PlannerPrefs.setWake(night.atMidnight, h(8));
    expect(PlannerPrefs.wakeFor(night.atMidnight, h(7), sleepEnd: night).source, WakeSource.set);
  });

  test('most tasks a day; the rest waits', () {
    final p = planDay(
      day: day,
      wake: h(7),
      bed: h(23),
      maxTasks: 2,
      tasks: [for (var i = 0; i < 5; i++) PlanTask(id: '$i', title: 'T$i', minutes: 20)],
    );
    expect(p.items.where((i) => i.kind == PlanKind.task).length, 2);
    expect(p.unplanned.length, 3);
  });

  test('a day off', () async {
    final d = AppClock.today().addDays(2);
    expect(PlannerPrefs.isOffDay(d), isFalse);
    await PlannerPrefs.setOffDay(d, true);
    expect(PlannerPrefs.isOffDay(d), isTrue);
    await PlannerPrefs.setOffDay(d, false);
    expect(PlannerPrefs.isOffDay(d), isFalse);
    expect(PlannerPrefs.maxTasksWork, 5);
    expect(PlannerPrefs.maxTasksFree, 2);
  });
}
