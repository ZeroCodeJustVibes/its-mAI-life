// its mAI life: what the training is for, and the session that serves it on
// a day of a given intensity. With several goals, the one that got the least
// work in the last two weeks comes first.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';

enum TrainingGoal {
  /// A bigger aerobic base: run longer at the same heart rate.
  endurance,

  /// Faster: tempo and intervals.
  speed,

  /// Stronger uphill: climbing power on foot.
  uphill,

  /// Long days on trails: hours on the feet, with climbs.
  trail,

  /// Stronger: strength training.
  strength,

  /// Climbing and bouldering: finger and pulling strength, technique.
  climbing,

  /// Supple: yoga, stretching, mobility.
  mobility,

  /// Fit and healthy: a bit of everything, nothing too hard.
  health,
}

enum SessionKind {
  zone2,
  longRun,
  tempo,
  intervals,
  hillClimb,
  hillRepeats,
  longTrail,
  strength,
  easyHike,
  mobility,
  climbing,
}

/// A session to do: what, which sport, how long, and the run mode to start
/// it with, if it is a guided run.
class Session {
  const Session(this.kind, this.sport, this.minutes, {this.goal, this.runMode, this.runOption});

  final SessionKind kind;
  final Sport sport;
  final (int, int) minutes;
  final TrainingGoal? goal;
  final RunMode? runMode;
  final int? runOption;
}

/// The goals [w] worked on: from its sport, length, climb and heart rate.
Set<TrainingGoal> goalsServed(Workout w, {int maxHr = 190}) {
  final minutes = w.duration.inMinutes;
  final km = (w.meters ?? 0) / 1000;
  final climb = w.elevation ?? 0;
  final onFoot = w.sport == Sport.running || w.sport == Sport.hiking || w.sport == Sport.walking;
  final hard = (w.avgHr != null && w.avgHr! >= 0.8 * maxHr) || (w.effort ?? 0) >= 8;
  return {
    if ((w.sport == Sport.running ||
            w.sport == Sport.cycling ||
            w.sport == Sport.rowing ||
            w.sport == Sport.swimming) &&
        minutes >= 40 &&
        !hard)
      TrainingGoal.endurance,
    if (hard &&
        (w.sport == Sport.running || w.sport == Sport.cycling || w.sport == Sport.hiit || w.sport == Sport.rowing))
      TrainingGoal.speed,
    if (onFoot && (climb >= 300 || (km > 0 && climb / km >= 40))) TrainingGoal.uphill,
    if (onFoot && minutes >= 90) TrainingGoal.trail,
    if (w.sport == Sport.strength || w.sport == Sport.climbing || w.sport == Sport.hiit) TrainingGoal.strength,
    if (w.sport == Sport.climbing) TrainingGoal.climbing,
    if (w.sport == Sport.yoga) TrainingGoal.mobility,
    if (minutes >= 20) TrainingGoal.health,
  };
}

/// The goal to work on next: the one of [goals] (in order of importance)
/// served least in the 14 days before [today].
TrainingGoal? nextGoal(List<TrainingGoal> goals, List<Workout> workouts, DateTime today, {int maxHr = 190}) {
  if (goals.isEmpty) return null;
  final since = today.addDays(-14);
  final count = {for (final g in goals) g: 0};
  for (final w in workouts) {
    if (w.start.isBefore(since) || !w.start.isBefore(today.addDays(1))) continue;
    for (final g in goalsServed(w, maxHr: maxHr)) {
      if (count.containsKey(g)) count[g] = count[g]! + 1;
    }
  }
  // Fewest sessions first; ties go to the more important goal.
  return goals.reduce((a, b) => count[b]! < count[a]! ? b : a);
}

/// The session for [goal] on a day of [intensity]. [weekend] allows the
/// long ones; [scale] shortens it (low energy).
Session? sessionFor(TrainingGoal goal, Intensity intensity, {bool weekend = false, double scale = 1}) {
  (int, int) m(int a, int b) => ((a * scale / 5).round() * 5, (b * scale / 5).round() * 5);
  return switch ((goal, intensity)) {
    (_, Intensity.rest || Intensity.done) => null,
    (TrainingGoal.climbing, Intensity.easy) => Session(SessionKind.mobility, Sport.yoga, m(20, 30), goal: goal),
    (TrainingGoal.climbing, _) => Session(SessionKind.climbing, Sport.climbing, m(90, 150), goal: goal),
    (TrainingGoal.mobility, _) => Session(SessionKind.mobility, Sport.yoga, m(20, 40), goal: goal),
    (TrainingGoal.strength, Intensity.easy) => Session(SessionKind.mobility, Sport.yoga, m(20, 30), goal: goal),
    (TrainingGoal.strength, _) => Session(SessionKind.strength, Sport.strength, m(40, 60), goal: goal),
    (TrainingGoal.uphill, Intensity.easy) => Session(SessionKind.easyHike, Sport.hiking, m(60, 90), goal: goal),
    (TrainingGoal.uphill, Intensity.moderate) => Session(
      SessionKind.hillClimb,
      Sport.running,
      m(45, 60),
      goal: goal,
      runMode: RunMode.endurance,
      runOption: 75,
    ),
    (TrainingGoal.uphill, Intensity.hard) => Session(
      SessionKind.hillRepeats,
      Sport.running,
      m(45, 60),
      goal: goal,
      runMode: RunMode.vo2max,
      runOption: 5,
    ),
    (TrainingGoal.trail, Intensity.easy) => Session(
      SessionKind.zone2,
      Sport.running,
      m(45, 60),
      goal: goal,
      runMode: RunMode.zone2,
      runOption: 60,
    ),
    (TrainingGoal.trail, _) when weekend => Session(SessionKind.longTrail, Sport.hiking, m(120, 180), goal: goal),
    (TrainingGoal.trail, Intensity.moderate) => Session(
      SessionKind.hillClimb,
      Sport.running,
      m(60, 75),
      goal: goal,
      runMode: RunMode.endurance,
      runOption: 75,
    ),
    (TrainingGoal.trail, _) => Session(
      SessionKind.hillRepeats,
      Sport.running,
      m(45, 60),
      goal: goal,
      runMode: RunMode.vo2max,
      runOption: 5,
    ),
    (TrainingGoal.speed, Intensity.easy) => Session(
      SessionKind.zone2,
      Sport.running,
      m(40, 50),
      goal: goal,
      runMode: RunMode.zone2,
      runOption: 45,
    ),
    (TrainingGoal.speed, Intensity.moderate) => Session(
      SessionKind.tempo,
      Sport.running,
      m(40, 50),
      goal: goal,
      runMode: RunMode.tempo,
      runOption: 20,
    ),
    (TrainingGoal.speed, _) => Session(
      SessionKind.intervals,
      Sport.running,
      m(45, 55),
      goal: goal,
      runMode: RunMode.vo2max,
      runOption: 5,
    ),
    (TrainingGoal.endurance, Intensity.moderate) when weekend => Session(
      SessionKind.longRun,
      Sport.running,
      m(75, 120),
      goal: goal,
      runMode: RunMode.endurance,
      runOption: 90,
    ),
    (TrainingGoal.endurance, Intensity.hard) => Session(
      SessionKind.tempo,
      Sport.running,
      m(45, 55),
      goal: goal,
      runMode: RunMode.tempo,
      runOption: 20,
    ),
    (TrainingGoal.endurance, _) => Session(
      SessionKind.zone2,
      Sport.running,
      intensity == Intensity.easy ? m(45, 60) : m(60, 90),
      goal: goal,
      runMode: RunMode.zone2,
      runOption: intensity == Intensity.easy ? 45 : 75,
    ),
    (TrainingGoal.health, Intensity.hard) => Session(
      SessionKind.intervals,
      Sport.running,
      m(30, 40),
      goal: goal,
      runMode: RunMode.hiit,
      runOption: 8,
    ),
    (TrainingGoal.health, _) => Session(
      SessionKind.zone2,
      Sport.running,
      m(30, 45),
      goal: goal,
      runMode: RunMode.zone2,
      runOption: 45,
    ),
  };
}

/// How far today's energy (0–100, the strap's battery) allows the plan:
/// below 35 a hard day turns moderate, below 50 sessions get shorter.
({Intensity intensity, double scale, bool lowered}) energyAdjusted(Intensity intensity, double? energy) {
  if (energy == null) return (intensity: intensity, scale: 1, lowered: false);
  if (energy < 35 && intensity == Intensity.hard) return (intensity: Intensity.moderate, scale: 0.8, lowered: true);
  if (energy < 50) return (intensity: intensity, scale: 0.8, lowered: intensity != Intensity.rest);
  return (intensity: intensity, scale: 1, lowered: false);
}
