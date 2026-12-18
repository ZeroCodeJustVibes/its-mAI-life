import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/features/profile/pages/profile_page.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';
import 'package:its_mai_life/features/special/pages/workout_settings_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:provider/provider.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  testWidgets('training goals can be ticked and unticked', (tester) async {
    await pumpScreen(tester, const WorkoutSettingsPage());
    await tester.pumpAndSettle();
    final speed = find.byKey(const ValueKey('goal-speed'));
    await tester.scrollUntilVisible(speed, 150);
    await tester.ensureVisible(speed);
    await tester.pumpAndSettle();
    await tester.tap(speed);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final controller = Provider.of<WorkoutsController>(tester.element(speed), listen: false);
    expect(controller.prefs.goals, [TrainingGoal.speed]);
    await tester.tap(find.byKey(const ValueKey('goal-uphill')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(controller.prefs.goals, [TrainingGoal.speed, TrainingGoal.uphill]);
    expect(find.textContaining('2. '), findsOneWidget);
    await tester.tap(speed);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(controller.prefs.goals, [TrainingGoal.uphill]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('detected heart rates are shown, not edited, and can be recalculated', (tester) async {
    await pumpScreen(tester, const ProfilePage());
    await tester.pumpAndSettle();
    final recalc = find.byKey(const ValueKey('profile-hr-recalc'));
    await tester.scrollUntilVisible(recalc, 200);
    await tester.pumpAndSettle();
    // Detected values are plain rows, not pickers: they open no number pad.
    expect(find.byKey(const ValueKey('profile-max-auto')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-rest-auto')), findsOneWidget);
    await tester.tap(recalc);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.textContaining('max 190 bpm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
