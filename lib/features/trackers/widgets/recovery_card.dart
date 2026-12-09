// its mAI life: the recovery tracker's card and page.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/readiness.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/services/health_sync.dart';

Color recoveryColor(RecoveryLevel l) => switch (l) {
  RecoveryLevel.high => const Color(0xFF30D158),
  RecoveryLevel.normal => const Color(0xFFFFB300),
  RecoveryLevel.low => const Color(0xFFFF5722),
};

/// Recovery of [day] with the goals of the sleep tracker, if there is one.
Recovery? recoveryOn(BuildContext context, DateTime day) {
  final habits = context.read<HabitsController>().habits;
  final profile = context.read<ProfileController>().profile;
  final sleep = habits.where((h) => h.special == 'sleep').firstOrNull;
  final goals = sleep != null
      ? sleepGoalsOf(sleep, profile)
      : SleepGoals(
          minutes: profile.sleepGoalMinutes,
          bedMinute: profile.bedtimeMinute,
          wakeMinute: profile.wakeMinute,
        );
  return Recovery.on(
    day,
    nights: SleepNights.all(),
    heart: HeartDays.all(),
    goals: goals,
    drinks: Measurements.of(MeasureType.drink),
    training: _trainingBefore(context, day),
  );
}

/// Training load of the two days before [day], by day key.
Map<String, double> _trainingBefore(BuildContext context, DateTime day) {
  final WorkoutsController workouts;
  try {
    workouts = context.read<WorkoutsController>();
  } on ProviderNotFoundException {
    return const {};
  }
  final profile = context.read<ProfileController>().profile;
  final maxHr = maxHrFor(profile.maxHeartRateOn(day), workouts.workouts);
  final out = <String, double>{};
  for (var i = 1; i <= 2; i++) {
    final d = day.addDays(-i);
    for (final w in workouts.on(d)) {
      out[d.dayKey] =
          (out[d.dayKey] ?? 0) +
          workoutLoad(w, WorkoutSeriesStore.of(w.id), maxHr);
    }
  }
  return out;
}

class _Ring extends StatelessWidget {
  const _Ring({required this.r});

  final Recovery r;
  static const size = 86.0;

  @override
  Widget build(BuildContext context) {
    final color = recoveryColor(r.level);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: r.score / 100,
            strokeWidth: 8,
            strokeCap: StrokeCap.round,
            color: color,
            backgroundColor: color.withValues(alpha: 0.15),
          ),
          Center(
            child: Text(
              '${r.score}',
              style: TextStyle(
                fontSize: size * 0.32,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _levelTitle(BuildContext context, RecoveryLevel level) {
  final l = context.l10n;
  return switch (level) {
    RecoveryLevel.high => l.recovery_high,
    RecoveryLevel.normal => l.recovery_normal,
    RecoveryLevel.low => l.recovery_low,
  };
}

String _levelAdvice(BuildContext context, RecoveryLevel level) {
  final l = context.l10n;
  return switch (level) {
    RecoveryLevel.high => l.recovery_high_sub,
    RecoveryLevel.normal => l.recovery_normal_sub,
    RecoveryLevel.low => l.recovery_low_sub,
  };
}

/// The parts of a score as bars with what went into them.
class _Parts extends StatelessWidget {
  const _Parts({required this.r, required this.day});

  final Recovery r;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final heart = HeartDays.on(day);
    String pct(double now, double? base) {
      if (base == null) return '';
      final p = ((now / base - 1) * 100).round();
      return ' · ${p > 0 ? '+' : ''}$p %';
    }

    final rows = [
      if (r.sleep != null)
        (l.recovery_sleep, r.sleep!, l.sleep_quality_value(r.sleepScore!)),
      if (r.hrv != null)
        (
          l.heart_hrv,
          r.hrv!,
          '${heart!.hrv!.round()} ms${pct(heart.hrv!, r.hrvBase)}',
        ),
      if (r.resting != null)
        (
          l.heart_resting,
          r.resting!,
          '${heart!.resting} bpm${pct(heart.resting!.toDouble(), r.restingBase)}',
        ),
      if (r.readiness?.sleepBalance case final b?)
        (
          l.recovery_sleep_balance,
          b / 100,
          l.recovery_debt(((r.readiness!.sleepDebtMinutes ?? 0) / 60).toStringAsFixed(1)),
        ),
    ];
    final ready = r.readiness;
    return Column(
      children: [
        for (final (label, value, detail) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.tokens.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 5,
                    color: recoveryColor(
                      value >= 0.7
                          ? RecoveryLevel.high
                          : value >= 0.4
                          ? RecoveryLevel.normal
                          : RecoveryLevel.low,
                    ),
                    backgroundColor: context.tokens.muted.withValues(
                      alpha: 0.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (ready != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              [
                switch (ready.phase) {
                  ReadinessPhase.learning => l.recovery_phase_learning('${ready.validNights}'),
                  ReadinessPhase.scored => l.recovery_phase_scored('${ready.validNights}'),
                  ReadinessPhase.calibrated => l.recovery_phase_calibrated('${ready.validNights}'),
                },
                if (ready.capped) l.recovery_capped,
              ].join(' · '),
              style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
            ),
          ),
        if (Recovery.trainingCost(r.training) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                const Icon(LucideIcons.dumbbell, size: 14, color: Color(0xFFFF6D00)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.recovery_training(Recovery.trainingCost(r.training)),
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
                ),
              ],
            ),
          ),
        if (r.alcohol > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.wine,
                  size: 14,
                  color: Color(0xFFBF5AF2),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.recovery_alcohol(r.alcohol.toStringAsFixed(1)),
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class RecoveryCard extends StatelessWidget {
  const RecoveryCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    context.watch<HabitsController>();
    return ValueListenableBuilder<int>(
      valueListenable: SleepNights.revision,
      builder: (context, _, _) {
        final today = AppClock.today();
        final r = recoveryOn(context, today);
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.batteryCharging,
          title: habit.name,
          subtitle: r == null ? l.recovery_none : _levelTitle(context, r.level),
          onOpen: () => AppNavigator.push(RecoveryPage(habitId: habit.id)),
          child: r == null
              ? Text(
                  l.recovery_hint,
                  style: TextStyle(fontSize: 13, color: context.tokens.muted),
                )
              : Row(
                  children: [
                    _Ring(r: r),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _levelAdvice(context, r.level),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _Parts(r: r, day: today),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class RecoveryPage extends StatefulWidget {
  const RecoveryPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<RecoveryPage> {
  TrackerRange _range = TrackerRange.month;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = context.watch<HabitsController>().byId(widget.habitId);
    if (habit == null) return const Scaffold();
    final today = AppClock.today();
    final first = today.addDays(-(_range.days - 1));
    final scores = [
      for (var i = 0; i < _range.days; i++)
        recoveryOn(context, first.addDays(i)),
    ];
    final values = [for (final r in scores) r?.score.toDouble()];
    final present = [for (final v in values) ?v];
    final selected = _selected ?? scores.lastIndexWhere((r) => r != null);
    final focus = selected < 0 ? null : scores[selected];
    final locale = Localizations.localeOf(context).toString();
    final muted = context.tokens.muted;
    final color = habit.color;
    final week = values.skip(values.length - 7).whereType<double>().toList();
    return Scaffold(
      appBar: AppBar(title: Text(habit.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: scores.last?.score.toString() ?? '–',
                label: l.recovery_today,
                color: color,
                strong: true,
              ),
              TrackerStat(
                value: week.isEmpty
                    ? '–'
                    : (week.reduce((a, b) => a + b) / week.length)
                          .round()
                          .toString(),
                label: l.recovery_avg_7,
                color: color,
              ),
              TrackerStat(
                value:
                    '${scores.where((r) => r?.level == RecoveryLevel.high).length}',
                label: l.recovery_high_days,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: TrackerRangePicker(
              value: _range,
              onChanged: (r) => setState(() {
                _range = r;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          TrackerSection(
            title: l.recovery_chart,
            child: present.isEmpty
                ? SizedBox(
                    height: 80,
                    child: Center(
                      child: Text(
                        l.recovery_hint,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted),
                      ),
                    ),
                  )
                : LineSeriesChart(
                    values: values,
                    firstDay: first,
                    color: color,
                    selected: selected < 0 ? null : selected,
                    onSelect: (i) => setState(() => _selected = i),
                    guides: [
                      (
                        value: 70,
                        label: '70',
                        color: recoveryColor(RecoveryLevel.high),
                      ),
                      (
                        value: 40,
                        label: '40',
                        color: recoveryColor(RecoveryLevel.low),
                      ),
                    ],
                    height: 170,
                  ),
          ),
          if (focus != null)
            TrackerSection(
              title: DateFormat.MMMMEEEEd(
                locale,
              ).format(first.addDays(selected)),
              subtitle: _levelTitle(context, focus.level),
              child: Row(
                children: [
                  _Ring(r: focus),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _Parts(r: focus, day: first.addDays(selected)),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              l.recovery_explain,
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's recovery for the Workout tab: the ring, the advice and its
/// parts. Opens the recovery page when there is a recovery tracker.
class RecoverySummary extends StatelessWidget {
  const RecoverySummary({super.key, required this.recovery});

  final Recovery? recovery;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = recovery;
    final tracker = context
        .watch<HabitsController>()
        .habits
        .where((h) => h.special == 'recovery' && !h.isArchived)
        .firstOrNull;
    return TrackerSection(
      title: l.recovery_title,
      subtitle: r == null ? l.recovery_none : _levelTitle(context, r.level),
      trailing: tracker == null
          ? null
          : IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  AppNavigator.push(RecoveryPage(habitId: tracker.id)),
              icon: const Icon(LucideIcons.chevronRight),
            ),
      child: r == null
          ? Text(
              l.recovery_hint,
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            )
          : Row(
              children: [
                _Ring(r: r),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _levelAdvice(context, r.level),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _Parts(r: r, day: AppClock.today()),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
