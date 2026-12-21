import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/pages/wearables_page.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/features/wearables/widgets/data_sources.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  sourcesTests();

  // Relative to today: minutes older than [HrMinutes.keep] days are dropped.
  final day = AppClock.today().addDays(-2);

  test('resting heart rate needs ten readings close together', () {
    final course = [
      for (var m = 0; m < 60; m++) HrMinute(m, m < 30 ? 70 : 55),
      // A single low reading far off does not count.
      const HrMinute(600, 40),
    ];
    expect(restingOf(course), 55);
    expect(restingOf(course.take(5).toList()), isNull);
    // Ten readings spread over hours are not a resting stretch.
    final sparse = [for (var m = 0; m < 10; m++) HrMinute(m * 60, 50)];
    expect(restingOf(sparse), isNull);
  });

  test('Health Connect samples become minutes of the day', () {
    final t = day.millisecondsSinceEpoch;
    final minutes = minutesOfSamples([
      t + 1000, 60,
      t + 30000, 70,
      t + 61000, 80,
      // The day before and after are left out.
      t - 1000, 99,
      t + 86400000, 99,
    ], day);
    expect(minutes.length, 2);
    expect(minutes.first.minute, 0);
    expect(minutes.first.avg, 65);
    expect(minutes.first.low, 60);
    expect(minutes.first.high, 70);
    expect(minutes.last, const HrMinute(1, 80, low: 80, high: 80));
  });

  test('own minutes win over Health Connect', () {
    final merged = mergeMinutes(
      [const HrMinute(5, 100, low: 90, high: 110, hrv: 30)],
      [const HrMinute(5, 60), const HrMinute(6, 61)],
    );
    expect(merged.map((m) => m.avg), [100, 61]);
    final stats = statsOfMinutes(merged, own: 1)!;
    expect(stats.min, 61);
    expect(stats.max, 110);
    expect(stats.hrv, 30);
    expect(stats.ownMinutes, 1);
  });

  test('monitored minutes are kept by day and fill the heart day', () async {
    final at = day.add(const Duration(hours: 23, minutes: 58)).millisecondsSinceEpoch ~/ 60000;
    final days = await HrMinutes.addOwn([
      [at, 58.0, 55, 61, 42.0],
      [at + 1, 57.0, 54, 60, -1],
      // Past midnight: the next day.
      [at + 3, 56.0, 52, 59, 40.0],
    ]);
    expect(days, {day, day.addDays(1)});
    expect(HrMinutes.own(day).map((m) => m.minute), [1438, 1439]);
    expect(HrMinutes.own(day).last.hrv, isNull);
    expect(HrMinutes.own(day.addDays(1)).single.minute, 1);
    // A minute seen again replaces the old one.
    await HrMinutes.addOwn([
      [at, 62.0, 60, 64, -1],
    ]);
    expect(HrMinutes.own(day).first.avg, 62);
    final summary = (await HrMinutes.summary(day))!;
    expect(summary.min, 54);
    expect(summary.max, 64);
    final filled = const HeartDay(avg: 70, resting: 50).fill(summary);
    expect(filled.min, 54);
    expect(filled.avg, 70);
    expect(filled.resting, 50);
  });

  test('Health Connect minutes and own minutes share a day', () async {
    await HrMinutes.setHealth(day, [const HrMinute(10, 70), const HrMinute(11, 72)]);
    final at = day.add(const Duration(minutes: 11)).millisecondsSinceEpoch ~/ 60000;
    await HrMinutes.addOwn([
      [at, 80.0, 78, 82, -1],
    ]);
    expect(HrMinutes.course(day).map((m) => m.avg), [70, 80]);
    expect(HrMinutes.health(day).length, 2);
    expect(HrMinutes.stats(day)!.ownMinutes, 1);
  });

  testWidgets('wearables tab', (tester) async {
    final today = AppClock.today();
    await tester.runAsync(() async {
      final start = today.millisecondsSinceEpoch ~/ 60000;
      await HrMinutes.addOwn([
        for (var m = 0; m < 600; m += 2)
          [start + m, 60 + 15 * math.sin(m / 90), 55, 80, 35.0],
      ]);
      await stepDays.save({
        for (var i = 0; i < 7; i++) today.addDays(-i).dayKey: 6000 + i * 900,
      });
    });
    await pumpScreen(tester, const WearablesPage());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Wearables'), findsWidgets);
    // The day comes first, the devices at the end.
    await tester.scrollUntilVisible(
      find.byTooltip('Previous day'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    // The day's tiles keep their places, a missing value as a dash.
    expect(find.byKey(const ValueKey('pulse-tile')), findsOneWidget);
    expect(find.byKey(const ValueKey('scores-tile')), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-tile')), findsOneWidget);
    expect(find.text('Floors'), findsNothing);
    expect(find.text('SpO₂'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Heart rate through the day'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Heart rate through the day'), findsOneWidget);
    expect(find.textContaining('300 minutes measured'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.textContaining('No heart rate for this day'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('No heart rate for this day'), findsOneWidget);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Details'), 200, scrollable: list);
    expect(find.text('Details'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Data sources'), 200, scrollable: list);
    expect(find.text('DEVICES AND SOURCES'), findsOneWidget);
    expect(find.text('Data sources'), findsOneWidget);
  });
}

void sourcesTests() {
  group('data sources', () {
    tearDown(() => HealthConnect.debugAccess = null);

    test('switched off, nothing is read until it is asked for again', () async {
      HealthConnect.debugAccess = HealthAccess.granted;
      expect(HealthConnect.enabled, isTrue);
      await HealthConnect.setEnabled(false);
      expect(await HealthConnect.access(const [HealthKind.heart]), HealthAccess.denied);
      expect(await HealthConnect.allowed(const [HealthKind.heart]), HealthAccess.granted);
      expect(await HealthConnect.heartSamples(DateTime(2026), DateTime(2027)), isNull);
      // Asking again turns it back on.
      await HealthConnect.request(const [HealthKind.heart]);
      expect(HealthConnect.enabled, isTrue);
    });

    testWidgets('Health Connect is turned off from the card', (tester) async {
      HealthConnect.debugAccess = HealthAccess.granted;
      await pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: DataSourcesCard())));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Data sources'), findsOneWidget);
      expect(find.text('No device paired yet'), findsOneWidget);
      final health = find.byType(Switch).last;
      expect(tester.widget<Switch>(health).value, isTrue);
      await tester.tap(health);
      await tester.pumpAndSettle();
      expect(find.text('Stop using Health Connect?'), findsOneWidget);
      await tester.tap(find.text('Only stop reading'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      }
      await tester.pumpAndSettle();
      expect(HealthConnect.enabled, isFalse);
      expect(tester.widget<Switch>(find.byType(Switch).last).value, isFalse);
      expect(find.textContaining('nothing is read from Health Connect'), findsOneWidget);
      expect(find.textContaining('No source is on'), findsOneWidget);
    });
  });
}
