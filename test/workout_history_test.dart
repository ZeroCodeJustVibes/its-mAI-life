import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('a workout logged afterwards takes the heart rate the strap kept', () async {
    final day = AppClock.today().addDays(-1);
    final from = day.add(const Duration(hours: 18));
    // The strap's minutes from 17:30 to 19:30, 150 bpm while climbing.
    await HrMinutes.addOwn([
      for (var i = -30; i < 90; i++)
        [from.millisecondsSinceEpoch ~/ 60000 + i, i >= 0 && i < 60 ? 150 : 70, 60, 160, -1],
    ]);
    final controller = WorkoutsController();
    final habits = HabitsController();
    final w = Workout(id: 'm1', sport: Sport.climbing, start: from, duration: const Duration(hours: 1));
    await controller.save(w, habits);

    final points = await WorkoutsController.historyHeartRate(w.start, w.end);
    expect(points.length, 60);
    final series = await controller.loadSeries(w);
    expect(series?.hr, isNotEmpty);
    final filled = controller.workouts.firstWhere((x) => x.id == 'm1');
    expect(filled.avgHr, 150);
    expect(filled.maxHr, 150);
    expect(workoutLoad(filled, series, 190), greaterThan(60 * 2));

    // Moved to a time without heart rate: what was found goes again.
    await controller.save(filled.copyWith(start: day.add(const Duration(hours: 21))), habits);
    final moved = controller.workouts.firstWhere((x) => x.id == 'm1');
    expect(moved.avgHr, isNull);
    expect(WorkoutSeriesStore.ids(), isNot(contains('m1')));
    expect(await controller.loadSeries(moved), isNull);
  });
}
