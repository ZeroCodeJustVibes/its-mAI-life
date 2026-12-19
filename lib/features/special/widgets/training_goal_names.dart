// its mAI life: names of training goals and sessions.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/data/training_goals.dart';

String goalName(BuildContext context, TrainingGoal g) {
  final l = context.l10n;
  return switch (g) {
    TrainingGoal.endurance => l.goal_endurance,
    TrainingGoal.speed => l.goal_speed,
    TrainingGoal.uphill => l.goal_uphill,
    TrainingGoal.trail => l.goal_trail,
    TrainingGoal.strength => l.goal_strength,
    TrainingGoal.climbing => l.goal_climbing,
    TrainingGoal.mobility => l.goal_mobility,
    TrainingGoal.health => l.goal_health,
  };
}

String goalAbout(BuildContext context, TrainingGoal g) {
  final l = context.l10n;
  return switch (g) {
    TrainingGoal.endurance => l.goal_endurance_sub,
    TrainingGoal.speed => l.goal_speed_sub,
    TrainingGoal.uphill => l.goal_uphill_sub,
    TrainingGoal.trail => l.goal_trail_sub,
    TrainingGoal.strength => l.goal_strength_sub,
    TrainingGoal.climbing => l.goal_climbing_sub,
    TrainingGoal.mobility => l.goal_mobility_sub,
    TrainingGoal.health => l.goal_health_sub,
  };
}

IconData goalIcon(TrainingGoal g) => switch (g) {
  TrainingGoal.endurance => LucideIcons.route,
  TrainingGoal.speed => LucideIcons.zap,
  TrainingGoal.uphill => LucideIcons.mountain,
  TrainingGoal.trail => LucideIcons.trees,
  TrainingGoal.strength => LucideIcons.dumbbell,
  TrainingGoal.climbing => LucideIcons.mountainSnow,
  TrainingGoal.mobility => LucideIcons.personStanding,
  TrainingGoal.health => LucideIcons.heart,
};

String sessionName(BuildContext context, SessionKind k) {
  final l = context.l10n;
  return switch (k) {
    SessionKind.zone2 => l.session_zone2,
    SessionKind.longRun => l.session_long_run,
    SessionKind.tempo => l.session_tempo,
    SessionKind.intervals => l.session_intervals,
    SessionKind.hillClimb => l.session_hill_climb,
    SessionKind.hillRepeats => l.session_hill_repeats,
    SessionKind.longTrail => l.session_long_trail,
    SessionKind.strength => l.session_strength,
    SessionKind.easyHike => l.session_easy_hike,
    SessionKind.mobility => l.session_mobility,
    SessionKind.climbing => l.session_climbing,
  };
}
