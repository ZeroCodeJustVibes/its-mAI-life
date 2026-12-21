// its mAI life: the Workout tab. Start and track a workout, see what to
// train today and this week, how recovered you are and your training load.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_plan.dart';
import 'package:its_mai_life/features/trackers/data/illness_watch.dart';
import 'package:its_mai_life/features/special/pages/training_analysis_page.dart';
import 'package:its_mai_life/features/special/widgets/training_goal_names.dart';
import 'package:its_mai_life/features/wearables/widgets/energy_card.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_detail_page.dart';
import 'package:its_mai_life/features/special/pages/sensor_page.dart';
import 'package:its_mai_life/features/special/pages/training_info_page.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/features/special/pages/workout_settings_page.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/workout_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

String intensityName(BuildContext context, Intensity i) {
  final l = context.l10n;
  return switch (i) {
    Intensity.rest => l.plan_rest,
    Intensity.easy => l.plan_easy,
    Intensity.moderate => l.plan_moderate,
    Intensity.hard => l.plan_hard,
    Intensity.done => l.plan_done,
  };
}

Color intensityColor(Intensity i) => switch (i) {
  Intensity.rest => zoneColors[0],
  Intensity.easy => zoneColors[1],
  Intensity.moderate => zoneColors[2],
  Intensity.hard => zoneColors[3],
  Intensity.done => const Color(0xFF30D158),
};

IconData intensityIcon(Intensity i) => switch (i) {
  Intensity.rest => LucideIcons.bed,
  Intensity.easy => LucideIcons.feather,
  Intensity.moderate => LucideIcons.activity,
  Intensity.hard => LucideIcons.flame,
  Intensity.done => LucideIcons.circleCheck,
};

String reasonText(BuildContext context, PlanReason r, WorkoutPlan plan) {
  final l = context.l10n;
  final left = (plan.goal - plan.weekDone).clamp(0, 99);
  return switch (r) {
    PlanReason.doneToday => l.plan_why_done,
    PlanReason.recoveryLow => l.plan_why_recovery_low,
    PlanReason.recoveryHigh => l.plan_why_recovery_high,
    PlanReason.hardYesterday => l.plan_why_hard_yesterday,
    PlanReason.loadHigh => l.plan_why_load_high,
    PlanReason.goalReached => l.plan_why_goal_reached,
    PlanReason.behind => l.plan_why_behind(left),
    PlanReason.restedLong => l.plan_why_rested,
    PlanReason.spacing => l.plan_why_spacing,
    PlanReason.steady => l.plan_why_steady,
    PlanReason.energyLow => l.plan_why_energy_low,
    PlanReason.illness => l.plan_why_illness,
  };
}

class WorkoutHubPage extends StatefulWidget {
  const WorkoutHubPage({super.key});

  @override
  State<WorkoutHubPage> createState() => _WorkoutHubPageState();
}

class _WorkoutHubPageState extends State<WorkoutHubPage> {
  Sport? _picked;

  /// Today's energy now, 0–100, once worked out.
  double? _energy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final profile = context.read<ProfileController>().profile;
      final today = AppClock.today();
      final maxHr = maxHrFor(profile, context.read<WorkoutsController>().workouts, today);
      final e = await energyOf(today, maxHr: maxHr, needMinutes: profile.sleepGoalMinutes);
      if (mounted && e?.now != null) setState(() => _energy = e!.now);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<WorkoutsController>();
    final recorder = context.watch<WorkoutRecorder>();
    final profile = context.watch<ProfileController>().profile;
    final habits = context.watch<HabitsController>().habits;
    final habit = habits.where(WorkoutsController.isWorkoutHabit).firstOrNull;
    final today = AppClock.today();
    final goal = habit != null && habit.interval == HabitInterval.weekly
        ? habit.targetFrequency
        : profile.weeklyWorkouts;
    final maxHr = maxHrFor(profile, controller.workouts, today);
    final series = WorkoutSeriesStore.all();
    final restHr = restingHrFor(profile);
    final since = today.addDays(-35);
    final recent = [
      for (final w in controller.workouts)
        if (!w.start.isBefore(since)) w,
    ];
    final loads = {
      for (final w in recent) w.id: workoutLoad(w, series[w.id], maxHr, restHr: restHr),
    };
    return ValueListenableBuilder<int>(
      valueListenable: SleepNights.revision,
      builder: (context, _, _) {
        final recovery = recoveryOn(context, today);
        final plan = WorkoutPlan.of(
          today: today,
          workouts: recent,
          loads: loads,
          goal: goal,
          recovery: recovery?.level,
          cutoffHour: AppClock.cutoffHour,
          since: controller.prefs.loadSince ?? loadStart(controller.workouts, AppClock.cutoffHour),
          goals: controller.prefs.goals,
          energy: _energy,
          maxHr: maxHr,
          illness:
              IllnessWatch.on(
                today,
                loadBefore: loads.entries
                    .where(
                      (e) => controller.workouts.any((w) => w.id == e.key && w.start.atMidnight == today.addDays(-1)),
                    )
                    .fold(0.0, (a, e) => a + e.value),
              )?.level ==
              IllnessLevel.likely,
        );
        final sports = controller.quickSports;
        final sport =
            _picked ??
            (plan.today.intensity == Intensity.rest || plan.today.intensity == Intensity.done
                ? (sports.contains(controller.prefs.lastSport) ? controller.prefs.lastSport : sports.first)
                : plan.today.sport);
        return Scaffold(
          appBar: AppBar(
            title: Text(l.workout_tab),
            actions: [
              IconButton(
                tooltip: l.tinfo_title,
                onPressed: () => AppNavigator.push(const TrainingInfoPage()),
                icon: const Icon(LucideIcons.info),
              ),
              IconButton(
                key: const ValueKey('training-analysis'),
                tooltip: l.ta_title,
                onPressed: () => AppNavigator.push(const TrainingAnalysisPage()),
                icon: const Icon(LucideIcons.chartLine),
              ),
              IconButton(
                tooltip: l.workouts_title,
                onPressed: () => AppNavigator.push(const WorkoutsPage()),
                icon: const Icon(LucideIcons.history),
              ),
              IconButton(
                tooltip: l.workout_settings,
                onPressed: () => AppNavigator.push(WorkoutSettingsPage(habit: habit)),
                icon: const Icon(LucideIcons.settings2),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => importWorkouts(context),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 120),
              children: [
                if (recorder.isRecording)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: RecordingPanel(
                        sport: recorder.sport!,
                        state: recorder.state,
                        color: workoutColor,
                        large: true,
                        onStop: () => finishWorkout(context),
                        onDiscard: () => discardWorkout(context),
                      ),
                    ),
                  )
                else
                  _StartCard(
                    sports: sports,
                    sport: sport,
                    onPick: (s) => setState(() => _picked = s),
                  ),
                _TodayCard(plan: plan),
                RecoverySummary(recovery: recovery),
                _WeekCard(plan: plan),
                _LoadCard(load: plan.load),
                _RecentCard(workouts: controller.workouts, loads: loads),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.sports,
    required this.sport,
    required this.onPick,
  });

  final List<Sport> sports;
  final Sport sport;
  final ValueChanged<Sport> onPick;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final shown = [
      sport,
      for (final s in sports)
        if (s != sport) s,
    ].take(6).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.workout_start_title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in shown)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        avatar: Icon(s.icon, size: 16),
                        label: Text(sportLabel(context, s)),
                        selected: s == sport,
                        showCheckmark: false,
                        onSelected: (_) => onPick(s),
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(LucideIcons.ellipsis, size: 16),
                    label: Text(l.workout_more_sports),
                    onPressed: () async {
                      final s = await pickSport(context, sports, sport);
                      if (s != null) onPick(s);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: workoutColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: () => startWorkout(context, sport),
                icon: const Icon(LucideIcons.play, size: 22),
                label: Text(
                  l.workout_start_sport(sportLabel(context, sport)),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(child: _SensorChip()),
                TextButton.icon(
                  onPressed: () => AppNavigator.push(WorkoutFormPage.blank(sport)),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: Text(l.workout_log_past),
                ),
              ],
            ),
            // No recording: just note that there was sport today.
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => showQuickWorkout(context, sport),
              icon: const Icon(LucideIcons.zap, size: 18),
              label: Text(l.quick_workout),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.plan});

  final WorkoutPlan plan;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = plan.today;
    final color = intensityColor(s.intensity);
    final training = switch (s.intensity) {
      Intensity.easy || Intensity.moderate || Intensity.hard => true,
      _ => false,
    };
    final session = s.session;
    final title = session != null
        ? sessionName(context, session.kind)
        : training
        ? l.plan_title(intensityName(context, s.intensity), sportLabel(context, s.sport))
        : intensityName(context, s.intensity);
    final details = [
      if (session?.goal case final g?) l.plan_for_goal(goalName(context, g)),
      if (training || s.intensity == Intensity.rest) l.plan_minutes(s.minutes.$1, s.minutes.$2),
      if (s.zone > 0) l.plan_zone(s.zone, zoneName(context, s.zone)),
      if (s.intensity == Intensity.rest) l.plan_rest_sub,
      if (s.intensity == Intensity.hard) l.plan_hard_sub,
      if (s.intensity == Intensity.easy) l.plan_easy_sub,
    ];
    return TrackerSection(
      title: l.plan_today,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(intensityIcon(s.intensity), color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details.join(' · '),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final r in s.reasons)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      reasonText(context, r, plan),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          if (training) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: context.watch<WorkoutRecorder>().isRecording
                    ? null
                    : () => startWorkout(context, s.sport, mode: session?.runMode, option: session?.runOption),
                icon: Icon(s.sport.icon, size: 18),
                label: Text(l.workout_start_sport(sportLabel(context, s.sport))),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.plan});

  final WorkoutPlan plan;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final today = AppClock.today();
    final minutes = plan.week.expand((d) => d.done).fold(0, (a, w) => a + w.duration.inMinutes);
    return TrackerSection(
      title: l.plan_week,
      subtitle: l.plan_week_sub(
        plan.weekDone,
        plan.goal,
        formatDuration(Duration(minutes: minutes)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final d in plan.week)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        DateFormat.E(locale).format(d.day).substring(0, 2),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: d.day == today ? FontWeight.w800 : FontWeight.w500,
                          color: d.day == today ? null : context.tokens.muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _DayDot(day: d),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (final i in [
                Intensity.easy,
                Intensity.moderate,
                Intensity.hard,
                Intensity.rest,
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: intensityColor(i), width: 2),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      intensityName(context, i),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.tokens.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.day});

  final PlanDay day;

  @override
  Widget build(BuildContext context) {
    if (day.done.isNotEmpty) {
      return Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(
          color: workoutColor,
          shape: BoxShape.circle,
        ),
        child: Icon(day.done.first.sport.icon, size: 18, color: Colors.white),
      );
    }
    final p = day.planned;
    if (p == null) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.tokens.muted.withValues(alpha: 0.1),
        ),
      );
    }
    final color = intensityColor(p);
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: Icon(intensityIcon(p), size: 16, color: color),
    );
  }
}

class _LoadCard extends StatelessWidget {
  const _LoadCard({required this.load});

  final TrainingLoad load;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = load.status;
    final (label, sub, color) = switch (status) {
      LoadStatus.none => (l.load_none, l.load_none_sub, zoneColors[0]),
      LoadStatus.building => (
        l.load_building,
        l.load_building_sub(load.daysToBaseline),
        zoneColors[1],
      ),
      LoadStatus.low => (l.load_low, l.load_low_sub, zoneColors[1]),
      LoadStatus.optimal => (l.load_optimal, l.load_optimal_sub, zoneColors[2]),
      LoadStatus.high => (l.load_high, l.load_high_sub, zoneColors[3]),
      LoadStatus.veryHigh => (
        l.load_very_high,
        l.load_very_high_sub,
        zoneColors[4],
      ),
    };
    final today = AppClock.today();
    return TrackerSection(
      title: l.load_title,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: '${load.acute.round()}',
                label: l.load_7d,
                color: color,
                strong: true,
              ),
              TrackerStat(
                value: '${load.chronic.round()}',
                label: l.load_28d,
                color: color,
              ),
              TrackerStat(
                value: load.ratio == null ? '–' : load.ratio!.toStringAsFixed(2),
                label: l.load_ratio,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 8),
          TrackerStats(
            children: [
              TrackerStat(value: load.strain.toStringAsFixed(1), label: l.load_strain, color: color),
              TrackerStat(
                value: load.fitness == null ? '–' : load.fitness!.fitness.round().toString(),
                label: l.load_fitness,
                color: color,
              ),
              TrackerStat(
                value: load.fitness == null ? '–' : load.fitness!.fatigue.round().toString(),
                label: l.load_fatigue,
                color: color,
              ),
              TrackerStat(
                value: load.fitness == null
                    ? '–'
                    : '${load.fitness!.form >= 0 ? '+' : ''}${load.fitness!.form.round()}',
                label: l.load_form,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 12),
          GoalBarChart(
            values: [for (final v in load.daily) (v ?? 0) > 0 ? v : null],
            firstDay: today.addDays(-27),
            color: workoutColor,
            goal: load.chronic / 7,
            goalLabel: 'Ø',
            height: 120,
          ),
          const SizedBox(height: 8),
          Text(sub, style: TextStyle(fontSize: 12.5, color: context.tokens.muted)),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l.load_model_about, style: TextStyle(fontSize: 11.5, color: context.tokens.muted)),
          ),
          if (load.days < 28)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l.load_since(
                  DateFormat.yMMMd(
                    Localizations.localeOf(context).toString(),
                  ).format(today.addDays(1 - load.days)),
                ),
                style: TextStyle(fontSize: 12, color: context.tokens.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.workouts, required this.loads});

  final List<Workout> workouts;
  final Map<String, double> loads;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    return TrackerSection(
      title: l.workout_recent,
      trailing: TextButton(
        onPressed: () => AppNavigator.push(const WorkoutsPage()),
        child: Text(l.workout_all),
      ),
      child: workouts.isEmpty
          ? Text(
              l.workout_set_auto_import_sub,
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            )
          : Column(
              children: [
                for (final w in workouts.take(5))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: workoutColor.withValues(alpha: 0.15),
                      foregroundColor: workoutColor,
                      child: Icon(w.sport.icon, size: 20),
                    ),
                    title: Text(
                      workoutSummary(context, w),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        DateFormat.MMMEd(locale).add_Hm().format(w.start),
                        if (w.avgHr != null) 'Ø ${w.avgHr} bpm',
                      ].join(' · '),
                    ),
                    trailing: loads[w.id] == null
                        ? const Icon(LucideIcons.chevronRight, size: 18)
                        : Text(
                            '${loads[w.id]!.round()}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: loadColor(loadLevelOf(loads[w.id]!)),
                            ),
                          ),
                    onTap: () => openWorkout(w),
                  ),
              ],
            ),
    );
  }
}

/// The paired heart rate strap, or a way to pair one.
class _SensorChip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = context.watch<WorkoutsController>().prefs;
    // Without another sensor the paired Helio Strap records along.
    final helio = !p.hasSensor && Helio.paired;
    final on = p.hasSensor || helio;
    // Without a strap the heart rate comes from Health Connect afterwards.
    final health = !on && HealthConnect.enabled;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => AppNavigator.push(const SensorPage()),
        icon: Icon(
          on
              ? LucideIcons.heartPulse
              : health
              ? LucideIcons.watch
              : LucideIcons.bluetooth,
          size: 16,
          color: on ? hrColor : null,
        ),
        label: Text(
          on
              ? (helio ? 'Helio Strap' : p.sensorName)
              : health
              ? l.sensor_hr_hc
              : l.sensor_pair,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
