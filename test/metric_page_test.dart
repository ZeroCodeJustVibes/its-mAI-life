// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/today/smart_settings.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/backup_archive.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test("a metric's values come from its day store", () async {
    final today = AppClock.today();
    await HeartDays.save({
      today.dayKey: const HeartDay(resting: 52, hrv: 61),
      today.addDays(-3).dayKey: const HeartDay(resting: 58),
    });
    expect(HealthMetric.resting.byDay(), {today.dayKey: 52, today.addDays(-3).dayKey: 58});
    expect(HealthMetric.hrv.byDay(), {today.dayKey: 61});
    expect(HealthMetric.resting.latest(), (today.dayKey, 52.0));
    expect(HealthMetric.sleep.latest(), isNull);
    expect(HealthMetric.sleep.format(7.5), '7:30 h');
    expect(HealthMetric.resting.format(52), '52 bpm');
  });

  testWidgets('HRV over time, on its own page', (tester) async {
    final today = AppClock.today();
    await tester.runAsync(() async {
      await HeartDays.save({
        for (var i = 0; i < 20; i++) today.addDays(-i).dayKey: HeartDay(hrv: 50.0 + i % 5),
      });
    });
    await pumpScreen(tester, const MetricPage(metric: HealthMetric.hrv));
    await tester.pump();
    expect(find.byType(HeartTrackerPage), findsNothing);
    expect(find.text('50 ms'), findsWidgets);
    expect(find.text('Average'), findsOneWidget);
    expect(find.text('20'), findsOneWidget); // days measured
    await tester.scrollUntilVisible(find.text('What it means'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Every day'), findsOneWidget);
  });

  test('which cards show on Home is kept in backups', () async {
    expect(backupSettingKeys, contains(HomeTrackers.storeKey));
    await HomeTrackers.setShown('a', true);
    expect(HomeTrackers.shows('a'), isTrue);
    await HomeTrackers.setShown('a', false);
    expect(HomeTrackers.shows('a'), isFalse);
  });

  testWidgets('a tracker chosen for Home shows its card there', (tester) async {
    await seedHabits(tester, [
      testHabit(id: 'h', name: 'Heart rate', kind: HabitKind.quantitative).copyWith(special: 'heart'),
    ]);
    await tester.runAsync(() => LocalStore.writeSetting(HomeTrackers.storeKey, ['h']));
    await pumpScreen(tester, const HomePage());
    expect(find.text('Smart tracker'), findsWidgets);
    await tester.tap(find.byTooltip('Settings').first);
    await tester.pumpAndSettle();
    expect(find.text('Show on Home'), findsOneWidget);
    expect(find.text('Health data over time'), findsOneWidget);
  });

  testWidgets("a metric's page shows a day through the day, a day picked", (tester) async {
    final today = AppClock.today();
    await tester.runAsync(() async {
      await HeartDays.save({today.dayKey: const HeartDay(hrv: 50), today.addDays(-1).dayKey: const HeartDay(hrv: 55)});
      await StrapSeriesStore.add({
        today.addDays(-1).dayKey: const StrapSeries(
          hrv: [(minute: 60, value: 48), (minute: 120, value: 52), (minute: 180, value: 57)],
        ),
      });
    });
    await pumpScreen(tester, const MetricPage(metric: HealthMetric.hrv));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Through the day'), 300, scrollable: find.byType(Scrollable).first);
    // Today has no readings: the course opens on yesterday, which has.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('No readings through this day.'), findsNothing);
    expect(find.byType(CourseChart), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('day-course-back')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('No readings through this day.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("stress shows today's course from the strap's readings", (tester) async {
    final today = AppClock.today();
    await tester.runAsync(() async {
      await strapDays.save({today.dayKey: const StrapDay(stress: 30)});
      await StrapSeriesStore.add({
        today.dayKey: const StrapSeries(
          stress: [(minute: 60, value: 20), (minute: 61, value: 25), (minute: 62, value: 40)],
        ),
      });
    });
    await pumpScreen(tester, const MetricPage(metric: HealthMetric.stress));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Through the day'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byType(CourseChart), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('heart rate opens the one heart page, also without a heart tracker', (tester) async {
    await pumpScreen(tester, const MetricPage(metric: HealthMetric.resting));
    await tester.pumpAndSettle();
    expect(find.byType(HeartTrackerPage), findsOneWidget);
    expect(find.text('Heart rate'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('active energy and distance have pages, summed through the day', (tester) async {
    final today = AppClock.today();
    await tester.runAsync(
      () => StrapActivity.add({
        today.dayKey: {
          600: [120, 50000, 0, 100],
          601: [80, 30000, 0, 80],
        },
      }),
    );
    expect(HealthMetric.kcal.byDay()[today.dayKey], 200);
    expect(HealthMetric.distance.byDay()[today.dayKey], closeTo(0.8, 0.001));
    await pumpScreen(tester, const MetricPage(metric: HealthMetric.kcal));
    await tester.pumpAndSettle();
    expect(find.text('200 kcal'), findsWidgets);
    await tester.scrollUntilVisible(find.byType(CourseChart), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byType(CourseChart), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
