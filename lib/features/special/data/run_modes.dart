// its mAI life: guided runs. A mode is a plan of phases with a heart rate
// target each; while recording, the phone and the strap vibrate when the
// heart goes above the target (ease off) or below it (pick up), and at
// every change of phase.
// SPDX-License-Identifier: GPL-3.0-only

enum RunMode { free, zone2, endurance, tempo, vo2max, hiit }

enum PhaseKind { warmup, steady, work, recover, cooldown }

/// One stretch of a plan: [seconds] long (0 runs open-ended), the heart
/// rate between [low] and [high] as a share of the heart rate reserve.
/// [guard] says which way the vibration watches.
class RunPhase {
  const RunPhase(this.kind, this.seconds, this.low, this.high, {this.guardLow = true, this.guardHigh = true});

  final PhaseKind kind;
  final int seconds;
  final double low;
  final double high;

  /// Vibrate when below [low] (pick up) or above [high] (ease off).
  final bool guardLow;
  final bool guardHigh;
}

/// The heart rate for a share [p] of the reserve between [restHr] and
/// [maxHr] (Karvonen), or of the maximum without a resting heart rate.
int bpmAt(double p, int maxHr, int restHr) {
  if (restHr > 0 && maxHr > restHr + 20) return (restHr + p * (maxHr - restHr)).round();
  return (p * maxHr).round();
}

/// What can be chosen for a mode: the minutes of a steady run, the minutes
/// at tempo, or the repeats of intervals.
List<int> runOptions(RunMode m) => switch (m) {
  RunMode.free => const [],
  // Zone 2 pays off from about 45 minutes; past 90 it is a long run.
  RunMode.zone2 => const [45, 60, 75, 90],
  RunMode.endurance => const [75, 90, 120, 150],
  RunMode.tempo => const [15, 20, 30],
  RunMode.vo2max => const [4, 5, 6],
  RunMode.hiit => const [8, 10, 12],
};

/// Whether a mode's options are repeats (else minutes).
bool optionIsRepeats(RunMode m) => m == RunMode.vo2max || m == RunMode.hiit;

int defaultOption(RunMode m) => switch (m) {
  RunMode.free => 0,
  RunMode.zone2 => 60,
  RunMode.endurance => 90,
  RunMode.tempo => 20,
  RunMode.vo2max => 5,
  RunMode.hiit => 10,
};

/// The planned length of [plan] in minutes, warm-up and cool-down in.
int planMinutes(List<RunPhase> plan) => plan.fold(0, (a, p) => a + p.seconds) ~/ 60;

/// The plan of [mode] with [option] (its default when null or not one of
/// [runOptions]): warm-up, the main part and a cool-down, all timed, so the
/// coach says when the run is done.
List<RunPhase> phasesOf(RunMode mode, [int? option]) {
  final o = runOptions(mode).contains(option) ? option! : defaultOption(mode);
  return switch (mode) {
    RunMode.free => const [],
    // All of it in zone 2: talking pace, the base of endurance.
    RunMode.zone2 => [
      const RunPhase(PhaseKind.warmup, 5 * 60, 0.5, 0.7, guardLow: false),
      RunPhase(PhaseKind.steady, (o - 10) * 60, 0.6, 0.7),
      const RunPhase(PhaseKind.cooldown, 5 * 60, 0.0, 0.7, guardLow: false),
    ],
    // Long and easy, zones 2 to 3, the heart may drift up late.
    RunMode.endurance => [
      const RunPhase(PhaseKind.warmup, 10 * 60, 0.5, 0.7, guardLow: false),
      RunPhase(PhaseKind.steady, (o - 15) * 60, 0.6, 0.78),
      const RunPhase(PhaseKind.cooldown, 5 * 60, 0.0, 0.7, guardLow: false),
    ],
    // Comfortably hard, just under the threshold.
    RunMode.tempo => [
      const RunPhase(PhaseKind.warmup, 10 * 60, 0.5, 0.7, guardLow: false),
      RunPhase(PhaseKind.work, o * 60, 0.78, 0.87),
      const RunPhase(PhaseKind.cooldown, 10 * 60, 0.0, 0.7, guardLow: false),
    ],
    // Repeats of 3 minutes hard, 3 minutes easy: VO2max.
    RunMode.vo2max => [
      const RunPhase(PhaseKind.warmup, 12 * 60, 0.5, 0.7, guardLow: false),
      for (var i = 0; i < o; i++) ...[
        // The heart lags: no "pick up" in a repeat's first minute.
        const RunPhase(PhaseKind.work, 3 * 60, 0.88, 1.0, guardHigh: false),
        const RunPhase(PhaseKind.recover, 3 * 60, 0.0, 0.72, guardLow: false),
      ],
      const RunPhase(PhaseKind.cooldown, 10 * 60, 0.0, 0.7, guardLow: false),
    ],
    // 30 s all out, 30 s easy: too short for the heart, the time leads.
    RunMode.hiit => [
      const RunPhase(PhaseKind.warmup, 10 * 60, 0.5, 0.7, guardLow: false),
      for (var i = 0; i < o; i++) ...[
        const RunPhase(PhaseKind.work, 30, 0, 1.0, guardLow: false, guardHigh: false),
        const RunPhase(PhaseKind.recover, 30, 0, 1.0, guardLow: false, guardHigh: false),
      ],
      const RunPhase(PhaseKind.cooldown, 10 * 60, 0.0, 0.7, guardLow: false),
    ],
  };
}

/// Where a plan is after [seconds]: the phase, its index and the seconds
/// left in it (null when open-ended), or null past the last timed phase
/// of a plan that ends.
({RunPhase phase, int index, int? left})? phaseAt(List<RunPhase> plan, int seconds) {
  var t = 0;
  for (var i = 0; i < plan.length; i++) {
    final p = plan[i];
    if (p.seconds == 0) return (phase: p, index: i, left: null);
    if (seconds < t + p.seconds) return (phase: p, index: i, left: t + p.seconds - seconds);
    t += p.seconds;
  }
  return null;
}

enum ZoneStatus { none, inZone, high, low }

ZoneStatus zoneStatus(RunPhase phase, int bpm, int maxHr, int restHr) {
  if (bpm <= 0 || (!phase.guardHigh && !phase.guardLow)) return ZoneStatus.none;
  if (phase.guardHigh && bpm > bpmAt(phase.high, maxHr, restHr)) return ZoneStatus.high;
  if (phase.guardLow && bpm < bpmAt(phase.low, maxHr, restHr)) return ZoneStatus.low;
  return ZoneStatus.inZone;
}

/// The plan for the native coach: per phase kind, seconds, low and high
/// bpm, and which way it watches (1 low, 2 high, 3 both).
List<int> coachPlan(List<RunPhase> plan, int maxHr, int restHr) => [
  for (final p in plan) ...[
    p.kind.index,
    p.seconds,
    bpmAt(p.low, maxHr, restHr),
    bpmAt(p.high, maxHr, restHr),
    (p.guardLow ? 1 : 0) | (p.guardHigh ? 2 : 0),
  ],
];
