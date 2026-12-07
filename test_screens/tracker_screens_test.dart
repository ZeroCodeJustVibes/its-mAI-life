// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/blood_pressure_page.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/services/health_connect.dart';

import '../test/support/app_harness.dart';
import 'screens_support.dart';

Widget backed(Widget child) => Builder(
      builder: (context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: child,
      ),
    );

Map<String, Completion> series(int days, double Function(int i) value) {
  final today = AppClock.today();
  return {
    for (var i = 0; i < days; i++)
      today.addDays(-i).dayKey: Completion(
        date: today.addDays(-i).dayKey,
        count: value(i),
      ),
  };
}

/// A night with a plausible stage pattern; [i] days ago.
SleepNight night(int i) {
  final day = AppClock.today().addDays(-i);
  final bedShift = [0, 15, -10, 40, 5, 70, -5, 20, 0, 55, 10, -20, 30, 5][i % 14];
  final wakeShift = [0, 10, -15, 25, 0, 60, 5, -5, 15, 45, 0, -10, 20, 0][i % 14];
  final start = DateTime(day.year, day.month, day.day - 1, 23, 0).add(Duration(minutes: bedShift));
  final end = DateTime(day.year, day.month, day.day, 7, 0).add(Duration(minutes: wakeShift));
  final total = end.difference(start).inMinutes;
  const pattern = [
    (SleepStage.light, 20), (SleepStage.deep, 45), (SleepStage.light, 30),
    (SleepStage.rem, 20), (SleepStage.awake, 4), (SleepStage.light, 35),
    (SleepStage.deep, 30), (SleepStage.light, 30), (SleepStage.rem, 30),
    (SleepStage.light, 40), (SleepStage.awake, 6), (SleepStage.light, 30),
    (SleepStage.rem, 35), (SleepStage.light, 40), (SleepStage.rem, 25),
  ];
  final stages = <StageSpan>[];
  var at = 0;
  for (final (type, len) in pattern) {
    if (at >= total) break;
    final to = (at + len + (i * 3 + len) % 7).clamp(0, total);
    stages.add((from: at, to: to, type: type));
    at = to;
  }
  if (at < total) stages.add((from: at, to: total, type: SleepStage.light));
  int sum(int type) => stages.where((s) => s.type == type).fold(0, (a, s) => a + s.to - s.from);
  final awake = sum(SleepStage.awake);
  return SleepNight(
    day: day.dayKey,
    start: start,
    end: end,
    asleepMinutes: total - awake,
    awakeMinutes: awake,
    lightMinutes: sum(SleepStage.light),
    deepMinutes: sum(SleepStage.deep),
    remMinutes: sum(SleepStage.rem),
    stages: stages,
  );
}

Future<void> seedTrackers(WidgetTester tester) async {
  final today = AppClock.today();
  final nights = [for (var i = 0; i < 30; i++) night(i)];
  await tester.runAsync(() async {
    await LocalStore.writeSetting(SleepNights.key, {
      for (final n in nights) n.day: n.toMap(),
    });
    await LocalStore.writeSetting('lifeHeartDays', {
      for (var i = 0; i < 60; i++)
        today.addDays(-i).dayKey: {
          'min': 48 + (i * 7) % 6,
          'avg': 68 + (i * 5) % 9,
          'max': 118 + (i * 13) % 45,
          'resting': 54 + (i * 3) % 5 + (i > 30 ? 2 : 0),
          'hrv': 38.0 + (i * 11) % 17 + (i < 7 ? 6 : 0),
        },
    });
    await LocalStore.writeSetting(BloodPressure.key, [
      for (var i = 0; i < 30; i++)
        if (i % 3 != 2)
          BpReading(
            id: 'bp$i',
            at: today.addDays(-i).add(Duration(hours: 7, minutes: 20 + i)),
            systolic: 118 + (i * 7) % 26,
            diastolic: 76 + (i * 5) % 15,
            pulse: 62 + (i * 3) % 12,
            note: i == 0 ? 'after coffee' : '',
          ).toMap(),
    ]);
  });
  await seedHabits(tester, [
    testHabit(
      id: 'sl',
      name: 'Sleep',
      kind: HabitKind.quantitative,
      perDayTarget: 450,
      color: const Color(0xFF5E5CE6),
    ).copyWith(
      special: 'sleep',
      quantKind: QuantKind.time,
      completions: {
        for (final n in nights)
          n.day: Completion(date: n.day, count: n.asleepMinutes.toDouble()),
      },
    ),
    testHabit(
      id: 'hr',
      name: 'Heart rate',
      kind: HabitKind.quantitative,
      perDayTarget: 0,
      unitLabel: 'bpm',
      color: const Color(0xFFFF3B30),
    ).copyWith(special: 'heart', tracking: true, completions: series(30, (i) => 54.0 + (i * 3) % 5)),
    testHabit(
      id: 'bp',
      name: 'Blood pressure',
      kind: HabitKind.quantitative,
      perDayTarget: 0,
      unitLabel: 'mmHg',
      color: const Color(0xFFE53935),
    ).copyWith(special: 'bp', tracking: true),
    testHabit(
      id: 'wo',
      name: 'Workout',
      color: const Color(0xFFFF6D00),
    ).copyWith(special: 'workout'),
    testHabit(id: 'r', name: 'Read'),
  ]);
}

void main() {
  useEmptyStore();
  setUpAll(loadAppFonts);

  testWidgets('smart views: habits and trackers', (tester) async {
    await seedTrackers(tester);
    await pumpScreen(tester, const HomePage());
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('3 trackers'), findsOneWidget);
    await shoot(tester, 'tracker_home');
    await openSmartViews(tester);
    await tester.pump(const Duration(seconds: 1));
    await shoot(tester, 'tracker_smart_1');
    for (var k = 2; k <= 4; k++) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
      await tester.pumpAndSettle();
      await shoot(tester, 'tracker_smart_$k');
    }
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('heart tracker page', (tester) async {
    await seedTrackers(tester);
    await pumpScreen(tester, backed(const HeartTrackerPage(habitId: 'hr')));
    await shoot(tester, 'tracker_heart_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_heart_2');
  });

  testWidgets('sleep tracker page', (tester) async {
    await seedTrackers(tester);
    await pumpScreen(tester, backed(const SleepTrackerPage(habitId: 'sl')));
    await shoot(tester, 'tracker_sleep_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_sleep_2');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_sleep_3');
    await tester.tap(find.text('Log night'));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_sleep_log');
  });

  testWidgets('blood pressure page and entry', (tester) async {
    await seedTrackers(tester);
    await pumpScreen(tester, backed(const BloodPressurePage(habitId: 'bp')));
    await shoot(tester, 'tracker_bp_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_bp_2');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '128');
    await tester.enterText(find.byType(TextField).at(1), '84');
    await tester.enterText(find.byType(TextField).at(2), '66');
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_bp_entry');
  });

  testWidgets('templates split into habits and trackers', (tester) async {
    await pumpScreen(tester, backed(const TemplatesPage()));
    await shoot(tester, 'tracker_templates_1');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shoot(tester, 'tracker_templates_2');
  });
}
