import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/data/training_profile.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/widgets/radar_chart.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();
  final today = DateTime(2026, 12, 16);

  Workout w(String id, Sport s, int min, {double? climb, int? avgHr, int daysAgo = 2}) => Workout(
    id: id,
    sport: s,
    start: today.addDays(-daysAgo),
    duration: Duration(minutes: min),
    elevation: climb,
    avgHr: avgHr,
  );

  test('a workout shares out its time over the axes', () {
    final up = axesOf(w('a', Sport.running, 60, climb: 240));
    expect(up[TrainAxis.uphill], closeTo(0.5, 0.01));
    expect(up.values.fold(0.0, (a, b) => a + b), closeTo(1, 0.001));
    expect(axesOf(w('b', Sport.climbing, 120)), {TrainAxis.climbing: 0.7, TrainAxis.strength: 0.3});
    expect(axesOf(w('c', Sport.yoga, 30)), {TrainAxis.mobility: 1});
    final hard = axesOf(w('d', Sport.running, 40, avgHr: 175));
    expect(hard[TrainAxis.speed], 0.5);
  });

  test('short of the goals: what to do more of', () {
    final workouts = [
      for (var i = 0; i < 8; i++) w('r$i', Sport.running, 50, daysAgo: i * 3 + 1),
      w('b', Sport.climbing, 120, daysAgo: 5),
    ];
    final p = trainingProfile(
      workouts: workouts,
      today: today,
      series: (_) => null,
      goals: const [TrainingGoal.uphill, TrainingGoal.climbing],
    );
    expect(p.done[TrainAxis.endurance]!, greaterThan(0.6));
    expect(p.wanted[TrainAxis.uphill]!, greaterThan(0.2));
    expect(p.recommendations.first.axis, TrainAxis.uphill);
    expect(p.recommendations.first.session.kind, SessionKind.hillRepeats);
    expect(p.recommendations.map((r) => r.axis), contains(TrainAxis.climbing));
  });

  testWidgets('the radar chart draws', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(
        body: RadarChart(labels: ['A', 'B', 'C', 'D'], values: [1, 2, 3, 4], compare: [4, 3, 2, 1], color: Colors.blue),
      ),
    );
    expect(find.byType(RadarChart), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
