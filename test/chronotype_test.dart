import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/trackers/data/chronotype.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/widgets/rhythm_tracker.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  SleepNight night(DateTime day, {required int bed, required int wake}) {
    // [bed] minutes after midnight, negative before it; [wake] after midnight.
    final start = day.add(Duration(minutes: bed));
    final end = day.add(Duration(minutes: wake));
    return SleepNight(day: day.dayKey, start: start, end: end, asleepMinutes: end.difference(start).inMinutes);
  }

  test('a late sleeper with a short week shows as late, with social jetlag', () {
    final today = DateTime(2026, 12, 20); // a Sunday
    final nights = <String, SleepNight>{};
    for (var i = 0; i < 14; i++) {
      final d = today.addDays(-i);
      final free = d.weekday >= DateTime.saturday;
      // Work: 00:00–06:30; free: 01:30–10:30.
      nights[d.dayKey] = free ? night(d, bed: 90, wake: 630) : night(d, bed: 0, wake: 390);
    }
    final c = Chronotypes.analyse(today, nights: nights, free: (d) => d.weekday >= DateTime.saturday)!;
    expect(c.msw, closeTo(3.25, 0.01));
    expect(c.msf, closeTo(6.0, 0.01));
    expect(c.socialJetlag, closeTo(2.75, 0.01));
    // More sleep on free days: the corrected mid-sleep is earlier than the raw one.
    expect(c.msfsc, lessThan(c.msf));
    expect(c.type, Chronotype.late);
    expect(Chronotypes.analyse(today, nights: {}, free: (_) => false), isNull);
  });

  test('the rhythm moves a step once the current one held', () async {
    final today = AppClock.today();
    // Waking at 08:00 for a week, goal 07:00, steps of 15 min held 3 days.
    final nights = {
      for (var i = 0; i < 7; i++) today.addDays(-i).dayKey: night(today.addDays(-i), bed: -30, wake: 480),
    };
    await RhythmPrefs.setGoal(wake: 420, needMinutes: 480);
    final first = (await Rhythm.advance(today, needMinutes: 480, nights: nights))!;
    expect(first.wake, 480);
    expect(first.bed, (480 - 480 - 15) % 1440);
    expect(first.daysLeft, 12);

    // Three days later, all kept at 08:00: the step moves to 07:45.
    final later = today.addDays(3);
    final more = {
      ...nights,
      for (var i = 0; i < 3; i++) later.addDays(-i).dayKey: night(later.addDays(-i), bed: -30, wake: 480),
    };
    final next = (await Rhythm.advance(later, needMinutes: 480, nights: more))!;
    expect(next.wake, 465);
    expect(next.held, 0);
    // Not kept yet: it stays.
    final again = (await Rhythm.advance(later.addDays(1), needMinutes: 480, nights: more))!;
    expect(again.wake, 465);
    expect(Chronotypes.wakeFor(Chronotype.early, 480), 420);
  });

  testWidgets('the rhythm page sets a chronotype goal', (tester) async {
    await pumpScreen(tester, const RhythmPage());
    await tester.tap(find.byKey(const ValueKey('rhythm-goal-early')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(RhythmPrefs.goal, Chronotype.early);
    expect(RhythmPrefs.targetWake, 420);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
