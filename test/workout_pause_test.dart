import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('pauses come out of the time line', () {
    // Paused from 60 s to 120 s and from 200 s to 230 s.
    const pauses = [60.0, 120.0, 200.0, 230.0];
    expect(withoutPauses(30, pauses), 30);
    expect(withoutPauses(90, pauses), isNull);
    expect(withoutPauses(150, pauses), 90);
    expect(withoutPauses(300, pauses), 210);
    final hr = cutPauses([const Pt(10, 100), const Pt(70, 90), const Pt(130, 150)], pauses);
    expect([for (final p in hr) p.t], [10, 70]);
    expect(cutPausesFlat([10, 1, 80, 2, 130, 3], 2, pauses), [10, 1, 70, 3]);
    final s = cutSeriesPauses(WorkoutSeries(hr: [const Pt(100, 80), const Pt(300, 160)]), pauses);
    expect(s.hr.single.t, 210);
  });

  test('a recording pauses and resumes, the pause left out', () async {
    final recorder = WorkoutRecorder();
    await recorder.start(Sport.climbing, title: 'Bouldering', gps: false, steps: false);
    expect(recorder.isRecording, isTrue);
    await recorder.pause();
    expect(recorder.isPaused, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await recorder.resume();
    expect(recorder.isPaused, isFalse);
    final w = await recorder.stop();
    expect(w, isNotNull);
    expect(w!.duration.inMilliseconds, lessThan(1000));
    recorder.dispose();
  });
}
