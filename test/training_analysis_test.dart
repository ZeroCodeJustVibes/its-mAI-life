import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_analysis.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/training_analysis_page.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  final today = DateTime(2026, 12, 16);

  // Runs twice a week for twelve weeks: 10 km in 55 min; the heart rate
  // falls from 160 to 149 while the pace stays, and a hilly run each week.
  List<Workout> runs() => [
    for (var i = 0; i < 24; i++)
      Workout(
        id: 'r$i',
        sport: Sport.running,
        start: today.addDays(-83 + i * 3.5 ~/ 1).add(const Duration(hours: 7)),
        duration: const Duration(minutes: 55),
        meters: 10000,
        avgHr: 160 - (i / 2).round(),
        elevation: i.isEven ? 400 : 50,
      ),
  ];

  test('economy gets better as the heart rate falls at the same pace', () {
    final a = analyzeTraining(
      workouts: runs(),
      series: (_) => null,
      today: today,
      maxHr: 190,
      goals: const [TrainingGoal.endurance, TrainingGoal.uphill, TrainingGoal.speed],
    );
    final eff = a.trends[Metric.efficiency]!;
    expect(eff.verdict, 1);
    expect(eff.change!, greaterThan(0.03));
    expect(a.trends[Metric.climbRate]!.recent, closeTo(400 / (55 / 60), 1));
    expect(a.trends[Metric.weeklyMinutes]!.recent, closeTo(110, 1)); // two runs a week
    final dose = {for (final g in a.goals) g.goal: g.sessions};
    expect(dose[TrainingGoal.endurance], greaterThanOrEqualTo(6));
    expect(dose[TrainingGoal.speed], lessThanOrEqualTo(1)); // steady runs, hardly any hard one
    expect(a.mix, isNull); // no heart rate courses
  });

  test('the mix of easy, middle and hard time', () {
    final w = Workout(id: 'x', sport: Sport.running, start: today.addDays(-2), duration: const Duration(minutes: 60));
    final s = WorkoutSeries(hr: [for (var t = 0; t < 3600; t += 10) Pt(t.toDouble(), t < 2700 ? 120 : 180)]);
    final a = analyzeTraining(workouts: [w], series: (_) => s, today: today, maxHr: 190);
    expect(a.mix!.easy, closeTo(0.75, 0.02));
    expect(a.mix!.hard, closeTo(0.25, 0.02));
  });

  test('pace in zone 2, bests and what stands out', () {
    // A run at 3 m/s with the heart at 125 (zone 2 of 190, share of the max).
    final s = WorkoutSeries(
      hr: [for (var t = 0; t <= 1800; t += 5) Pt(t.toDouble(), 125)],
      speed: [for (var t = 0; t <= 1800; t += 5) Pt(t.toDouble(), 3)],
    );
    expect(zone2Speed(s, 114, 133), closeTo(3, 0.01));
    expect(zone2Speed(s, 140, 150), isNull);
    final a = analyzeTraining(
      workouts: runs(),
      series: (id) => id == 'r23' ? s : null,
      today: today,
      maxHr: 190,
      load: (w) => w.duration.inMinutes.toDouble(),
    );
    expect(a.trends[Metric.z2Pace]!.recent, closeTo(1000 / 3 / 60, 0.01));
    expect(a.trends[Metric.weeklyLoad]!.recent, isNotNull);
    expect(a.records.map((r) => r.kind), containsAll([RecordKind.longestRun, RecordKind.biggestClimb]));
    expect(a.records.firstWhere((r) => r.kind == RecordKind.biggestClimb).value, 400);
    expect(a.highlights.first.metric, Metric.efficiency);
    expect(a.sports[Sport.running], greaterThan(0));
  });

  testWidgets('the analysis page shows goals, mix and trends', (tester) async {
    await pumpScreen(tester, const TrainingAnalysisPage());
    await tester.pumpAndSettle();
    expect(find.text('Training analysis'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Set training goals'), 200);
    expect(find.textContaining('Set training goals'), findsOneWidget);
    // The zones as worked out: 220 − age is not known here, so a max of 190.
    expect(find.text('Your heart rate zones'), findsOneWidget);
    expect(find.text('≥ 171 bpm'), findsOneWidget);
    expect(find.text('114–132 bpm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
