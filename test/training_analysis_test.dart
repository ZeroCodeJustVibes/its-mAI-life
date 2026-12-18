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

  testWidgets('the analysis page shows goals, mix and trends', (tester) async {
    await pumpScreen(tester, const TrainingAnalysisPage());
    await tester.pumpAndSettle();
    expect(find.text('Training analysis'), findsOneWidget);
    expect(find.textContaining('Set training goals'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
