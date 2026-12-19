// its mAI life: which check-in to recommend this morning.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';

enum CheckinReason { shortSleep, poorSleep, lateTrigger, lateWorkout }

class CheckinAdvice {
  const CheckinAdvice(this.tier, this.reasons);

  final CheckinTier tier;

  /// Why the deep dive is recommended, each with a detail to show (hours
  /// slept, efficiency, habit or workout name).
  final List<(CheckinReason, String)> reasons;

  bool get escalated => tier == CheckinTier.audit;
}

/// Minutes slept last night: the night that ended today, from a strap or
/// Health Connect. With such a source but no night for today yet (not
/// synced), null, so an older night is not taken for last night. Without
/// any source, the smart Sleep habit (counted on the day you wake up).
double? sleptMinutes(Iterable<Habit> habits, DateTime today, {Map<String, SleepNight>? nights}) {
  final all = nights ?? SleepNights.all();
  if (all[today.dayKey] case final n?) return n.asleepMinutes.toDouble();
  final recent = all.keys.any((k) => dayKeyEpoch(k) >= today.addDays(-7).epochDay);
  if (recent) return null;
  for (final h in habits) {
    if (h.special != 'sleep' || h.isArchived) continue;
    final minutes = h.completions[today.dayKey]?.count;
    if (minutes != null && minutes > 0) return minutes;
  }
  return null;
}

/// Habits picked as triggers that were logged yesterday evening. One logged
/// with a time counts from [CheckinPrefs.triggerHour] on; one without a
/// time counts whenever it was logged.
List<Habit> lateTriggers(
  Iterable<Habit> habits,
  CheckinPrefs prefs,
  DateTime today,
) {
  final yesterday = today.addDays(-1).dayKey;
  return [
    for (final h in habits)
      if (prefs.triggerHabits.contains(h.id))
        if (h.completions[yesterday] case final entry?)
          if (entry.count > 0 &&
              (entry.times.isEmpty ||
                  entry.times.any((m) => m >= prefs.triggerHour * 60)))
            h,
  ];
}

/// Hard workouts that ended yesterday after [CheckinPrefs.lateWorkoutHour]:
/// hard by average heart rate, or, without one, by lasting an hour or more.
List<Workout> lateWorkouts(
  Iterable<Workout> workouts,
  CheckinPrefs prefs,
  DateTime today,
) {
  final yesterday = today.addDays(-1);
  return [
    for (final w in workouts)
      if (w.start.atMidnight == yesterday &&
          w.end.hour + (w.end.atMidnight.isAfter(yesterday) ? 24 : 0) >=
              prefs.lateWorkoutHour &&
          (w.avgHr != null
              ? w.avgHr! >= prefs.hardHr
              : w.duration.inMinutes >= 60))
        w,
  ];
}

/// The Focus check by default; the Executive audit after a short or poor
/// night, a trigger habit last evening or a late hard workout.
CheckinAdvice adviseCheckin({
  required CheckinPrefs prefs,
  double? sleepMinutes,
  double? efficiencyPct,
  List<String> triggers = const [],
  List<String> workouts = const [],
}) {
  final reasons = <(CheckinReason, String)>[
    if (sleepMinutes != null && sleepMinutes < prefs.sleepHours * 60)
      (CheckinReason.shortSleep, '${sleepMinutes.round()}'),
    if (efficiencyPct != null && efficiencyPct < prefs.efficiencyPct)
      (CheckinReason.poorSleep, '${efficiencyPct.round()}'),
    for (final t in triggers) (CheckinReason.lateTrigger, t),
    for (final w in workouts) (CheckinReason.lateWorkout, w),
  ];
  return CheckinAdvice(
    reasons.isEmpty ? CheckinTier.focus : CheckinTier.audit,
    reasons,
  );
}
