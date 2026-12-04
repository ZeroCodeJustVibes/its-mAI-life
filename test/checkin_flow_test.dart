// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_analysis.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_page.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_tasks.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/home_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

Habit _checkin() => testHabit(
      id: 'c',
      name: 'Morning check-in',
      kind: HabitKind.quantitative,
      perDayTarget: 1,
    ).copyWith(special: 'checkin', anyAmount: true);

/// Builds [child] only after "go" is tapped, so the screen's own set-up
/// time does not run the task's clock.
class _Starter extends StatefulWidget {
  const _Starter(this.child);

  final Widget child;

  @override
  State<_Starter> createState() => _StarterState();
}

class _StarterState extends State<_Starter> {
  var _go = false;

  @override
  Widget build(BuildContext context) => _go
      ? widget.child
      : Center(
          child: TextButton(
            onPressed: () => setState(() => _go = true),
            child: const Text('go'),
          ),
        );
}

Future<void> _start(WidgetTester tester) async {
  await tester.tap(find.text('go'));
  await tester.pump();
}

/// Lets the store's disk writes, which do not run on the fake clock, end.
Future<void> _settleWrites(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  useEmptyStore();

  testWidgets('the Pulse saves sleepiness and clarity and checks the habit',
      (tester) async {
    await seedHabits(tester, [_checkin()]);
    await pumpScreen(tester, const CheckinPage(habitId: 'c'));

    await tester.tap(find.text('Pulse'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rather alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await _settleWrites(tester);

    expect(find.text('Check-in saved'), findsOneWidget);
    expect(find.text('Sleepiness 4/9 · clarity 4/5'), findsOneWidget);
    final saved = CheckinStore.on(AppClock.today().dayKey)!;
    expect(saved.tier, CheckinTier.pulse);
    expect(saved.kss, 4);
    expect(saved.clarity, 4);
    expect(saved.clean, isTrue);
    final habits = Provider.of<HabitsController>(
      tester.element(find.byType(CheckinPage)),
      listen: false,
    );
    expect(habits.byId('c')!.isCompletedOn(AppClock.today()), isTrue);
    // The longer tasks can be added afterwards.
    expect(find.text('Add the reaction test'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a check-in after coffee is saved but flagged', (tester) async {
    await seedHabits(tester, [_checkin()]);
    await pumpScreen(tester, const CheckinPage(habitId: 'c'));

    await tester.tap(find.text('No caffeine yet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('marked'), findsOneWidget);
    await tester.tap(find.text('Pulse'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Okay'));
    await tester.pumpAndSettle();
    await _settleWrites(tester);
    expect(CheckinStore.on(AppClock.today().dayKey)!.clean, isFalse);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the PVT times taps, counts false starts and timeouts',
      (tester) async {
    PvtResult? result;
    int now() => tester.binding.clock.now().millisecondsSinceEpoch;
    await pumpScreen(
      tester,
      Scaffold(
        body: _Starter(PvtTask(
          seconds: 20,
          random: math.Random(3),
          clock: now,
          onDone: (r) => result = r,
        )),
      ),
    );
    await _start(tester);
    // A tap before any cue is a false start.
    await tester.tapAt(const Offset(200, 400));
    await tester.pump();
    var reacted = 0;
    var waited = 0;
    while (result == null && waited < 40000) {
      await tester.pump(const Duration(milliseconds: 50));
      waited += 50;
      if (find.byKey(const Key('pvt-cue')).evaluate().isNotEmpty) {
        if (reacted == 0) {
          // React to the first cue after 250 ms.
          await tester.pump(const Duration(milliseconds: 250));
          await tester.tapAt(const Offset(200, 400));
          reacted++;
        } else if (reacted == 1) {
          // Let the second cue time out.
          await tester.pump(const Duration(milliseconds: 3100));
          reacted++;
        } else {
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tapAt(const Offset(200, 400));
        }
      }
    }
    expect(result, isNotNull);
    expect(result!.falseStarts, 1);
    expect(result!.reactions.first, inInclusiveRange(250, 320));
    expect(result!.reactions[1], pvtTimeoutMs);
    expect(result!.lapses, greaterThanOrEqualTo(2));
  });

  testWidgets('Stroop records right and wrong answers by ink', (tester) async {
    StroopResult? result;
    int now() => tester.binding.clock.now().millisecondsSinceEpoch;
    await pumpScreen(
      tester,
      Scaffold(
        body: _Starter(StroopTask(
          seconds: 5,
          random: math.Random(1),
          clock: now,
          onDone: (r) => result = r,
        )),
      ),
    );
    await _start(tester);
    var waited = 0;
    while (result == null && waited < 10000) {
      await tester.pump(const Duration(milliseconds: 300));
      waited += 300;
      final word = find.byKey(const Key('stroop-word'));
      if (word.evaluate().isEmpty) continue;
      final ink = tester.widget<Text>(word).style!.color!;
      final index = StroopTask.inks.indexOf(ink);
      final buttons = ['Red', 'Green', 'Blue', 'Yellow'];
      await tester.tap(find.bySemanticsLabel(buttons[index]));
    }
    expect(result, isNotNull);
    expect(result!.trials, isNotEmpty);
    expect(result!.accuracyPct, 100);
  });

  testWidgets('2-Back scores matches two letters back', (tester) async {
    NBackResult? result;
    await pumpScreen(
      tester,
      Scaffold(
        body: _Starter(NBackTask(
          seconds: 20,
          random: math.Random(5),
          onDone: (r) => result = r,
        )),
      ),
    );
    await _start(tester);
    final seen = <String>[];
    var shown = '';
    var waited = 0;
    while (result == null && waited < 30000) {
      final text =
          tester.widget<Text>(find.byKey(const Key('nback-letter'))).data ?? '';
      if (text.isNotEmpty && shown.isEmpty) {
        seen.add(text);
        if (seen.length > 2 && seen.last == seen[seen.length - 3]) {
          await tester.tap(find.text('Match'));
        }
      }
      shown = text;
      await tester.pump(const Duration(milliseconds: 100));
      waited += 100;
    }
    expect(result, isNotNull);
    expect(result!.trials, 8);
    expect(result!.accuracyPct, 100);
  });

  testWidgets('the smart card shows on Today with the recommended tier',
      (tester) async {
    await seedHabits(tester, [_checkin()]);
    await pumpScreen(
      tester,
      const HomePage(),
      settings: const {'smartViewsOpen': true},
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Start Focus check'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  test('rolling averages and correlations line up by day', () {
    final today = AppClock.today();
    final checkins = [
      for (var i = 0; i < 8; i++)
        Checkin(
          date: today.addDays(-i).dayKey,
          startedAt: today,
          tier: CheckinTier.focus,
          kss: 3 + i % 3,
          pvtMedianMs: 280 + i * 10,
          pvtLapses: i,
        ),
    ];
    final avg = rollingAverage(checkins, (c) => c.pvtLapses, today: today);
    expect(avg.last, closeTo((0 + 1 + 2 + 3 + 4 + 5 + 6) / 7, 1e-9));
    final sleep = testHabit(
      id: 's',
      name: 'Sleep',
      kind: HabitKind.quantitative,
      perDayTarget: 480,
    ).copyWith(special: 'sleep', completions: {
      for (var i = 0; i < 8; i++)
        today.addDays(-i).dayKey: Completion(
          date: today.addDays(-i).dayKey,
          count: 480.0 - i * 20,
        ),
    });
    final factors = checkinFactors(
      checkins: checkins,
      habits: [sleep],
      workouts: const [],
      triggerHabits: const {},
    );
    final slept = factors.firstWhere((f) => f.kind == CheckinFactorKind.sleep);
    expect(slept.days, 8);
    // Less sleep, more lapses: a clean negative line.
    expect(slept.lapsesR, closeTo(-1, 1e-9));
  });
}
