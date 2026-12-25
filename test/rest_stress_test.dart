import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/experimental/data/rest_stress.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/experimental/pages/experimental_page.dart';
import 'package:its_mai_life/features/experimental/pages/rest_event_page.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  final start = DateTime(2026, 12, 20, 15);
  List<RestMinute> run(List<(int steps, double hr, double? hrv)> spec) => [
    for (var i = 0; i < spec.length; i++)
      (at: start.add(Duration(minutes: i)), steps: spec[i].$1, hr: spec[i].$2, hrv: spec[i].$3),
  ];
  const base = (hr: 62.0, hrv: 50.0, minutes: 300);

  test('still for 10 minutes and the heart up for 5 raises one event, then 20 quiet minutes', () {
    final minutes = run([
      for (var i = 0; i < 6; i++) (0, 63.0, 50.0), // still, calm
      for (var i = 0; i < 40; i++) (0, 72.0, 48.0), // still, heart +10
    ]);
    final events = RestStress.detect(minutes, base);
    // Raised from minute 6; 10 still minutes by minute 9, 5 raised by minute 10.
    expect(events.first.at, start.add(const Duration(minutes: 10)));
    expect(events.first.byHr, isTrue);
    // The next only after the 20-minute cooldown (and 5 raised minutes again).
    expect(events[1].at.difference(events.first.at).inMinutes, greaterThanOrEqualTo(20));
  });

  test('walking breaks it, and a low HRV alone counts too', () {
    final moving = run([for (var i = 0; i < 30; i++) (i % 4 == 0 ? 12 : 0, 75.0, 40.0)]);
    expect(RestStress.detect(moving, base), isEmpty);
    final lowHrv = run([for (var i = 0; i < 20; i++) (0, 64.0, 38.0)]);
    final e = RestStress.detect(lowHrv, base);
    expect(e.single.byHr, isFalse);
    // A gap in the minutes starts the still run again.
    final gap = [
      ...run([for (var i = 0; i < 8; i++) (0, 75.0, null)]),
      for (var i = 0; i < 8; i++) (at: start.add(Duration(minutes: 30 + i)), steps: 0, hr: 75.0, hrv: null),
    ];
    expect(RestStress.detect(gap, base), isEmpty);
  });

  test('the baseline is the median of still minutes only', () {
    final minutes = [
      ...run([for (var i = 0; i < 150; i++) (0, 60.0 + i % 5, 45.0 + i % 10)]),
      for (var i = 0; i < 60; i++) (at: start.add(Duration(minutes: 200 + i)), steps: 80, hr: 110.0, hrv: 20.0),
    ];
    final b = RestStress.baseline(start, minutes: minutes)!;
    expect(b.hr, 62);
    expect(b.minutes, 150);
    expect(RestStress.baseline(start, minutes: run([for (var i = 0; i < 30; i++) (0, 60.0, null)])), isNull);
  });

  testWidgets('the experimental page leads to the feature, off by default', (tester) async {
    await pumpScreen(tester, const ExperimentalPage());
    expect(RestStressPrefs.on, isFalse);
    await tester.tap(find.byKey(const ValueKey('exp-rest-stress')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rest-on')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(RestStressPrefs.on, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a moment opens with every reading around it on one time line', (tester) async {
    final day = DateTime(2026, 12, 20);
    final at = day.add(const Duration(hours: 15, minutes: 20));
    await tester.runAsync(
      () => StrapSeriesStore.add({
        day.dayKey: const StrapSeries(
          stress: [(minute: 905, value: 40), (minute: 915, value: 62), (minute: 925, value: 70)],
          breath: [(minute: 910, value: 14), (minute: 920, value: 17)],
        ),
      }),
    );
    final w = EventWindow(at.subtract(const Duration(minutes: 22)), at.add(const Duration(minutes: 30)))..fill();
    expect(w.stress.length, 3);
    expect(w.breath.first.$1, 12 * 60);
    expect(EventWindow.mean(w.stress), closeTo(57.3, 0.1));
    await pumpScreen(
      tester,
      RestEventPage(
        event: (at: at, hr: 74, hrv: null, stillMinutes: 12, byHr: true),
        baseline: (hr: 63.0, hrv: null, minutes: 300),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('+11'), findsOneWidget);
    expect(find.byType(CourseChart), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
