import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/widgets/run_mode_widgets.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('zone bounds from the heart rate reserve', () {
    // Rest 55, max 190: 60–70 % of the reserve.
    expect(bpmAt(0.6, 190, 55), 136);
    expect(bpmAt(0.7, 190, 55), 150);
    expect(bpmAt(0.6, 190, 0), 114); // without resting heart rate: of the max
  });

  test('a plan walks through its phases', () {
    final plan = phasesOf(RunMode.vo2max);
    expect(plan.where((p) => p.kind == PhaseKind.work).length, 5);
    expect(phaseAt(plan, 0)!.phase.kind, PhaseKind.warmup);
    final first = phaseAt(plan, 12 * 60)!;
    expect(first.phase.kind, PhaseKind.work);
    expect(first.left, 180);
    expect(phaseAt(plan, 12 * 60 + 200)!.phase.kind, PhaseKind.recover);
    expect(phaseAt(plan, 99999)!.phase.kind, PhaseKind.cooldown);
    expect(phaseAt(phasesOf(RunMode.zone2), 3600)!.left, isNull);
    expect(coachPlan(plan, 190, 55).length, plan.length * 5);
  });

  test('the heart against the target', () {
    final z2 = phasesOf(RunMode.zone2).last;
    expect(zoneStatus(z2, 160, 190, 55), ZoneStatus.high);
    expect(zoneStatus(z2, 120, 190, 55), ZoneStatus.low);
    expect(zoneStatus(z2, 142, 190, 55), ZoneStatus.inZone);
    expect(zoneStatus(z2, 0, 190, 55), ZoneStatus.none);
    final sprint = phasesOf(RunMode.hiit)[1];
    expect(zoneStatus(sprint, 180, 190, 55), ZoneStatus.none);
  });

  testWidgets('a run mode is picked and its banner says what to do', (tester) async {
    RunMode? picked;
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await pickRunMode(context, maxHr: 190, restHr: 55, hasHr: true),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('136–150 bpm'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('run-mode-zone2')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(picked, RunMode.zone2);

    final coach = (mode: RunMode.zone2, plan: phasesOf(RunMode.zone2), maxHr: 190, restHr: 55, title: 'Zone 2');
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(
      tester,
      Scaffold(
        body: CoachBanner(
          coach: coach,
          state: const RecordingState(running: true, elapsed: Duration(minutes: 10), sensor: SensorState(hr: 162)),
          color: Colors.orange,
        ),
      ),
    );
    expect(find.text('Ease off'), findsOneWidget);
    expect(find.text('Target 136–150 bpm'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
