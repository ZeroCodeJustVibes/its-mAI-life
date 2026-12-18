// its mAI life: the Workout card on Today. Pick a sport, start and stop a
// recording, or log a workout afterwards.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/run_mode_widgets.dart';
import 'package:its_mai_life/features/special/widgets/workout_alerts_sheet.dart';
import 'package:its_mai_life/features/special/widgets/sensor_widgets.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

class WorkoutCard extends StatefulWidget {
  const WorkoutCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<WorkoutCard> createState() => _WorkoutCardState();
}

class _WorkoutCardState extends State<WorkoutCard> {
  Sport? _picked;

  Future<void> _start(Sport sport) => startWorkout(context, sport);

  Future<void> _stop() => finishWorkout(context);

  Future<void> _discard() => discardWorkout(context);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final workouts = context.watch<WorkoutsController>();
    final recorder = context.watch<WorkoutRecorder>();
    final profile = context.watch<ProfileController>().profile;
    final color = widget.habit.color;
    final week = workouts.weekOf(AppClock.today());
    final goal = widget.habit.interval == HabitInterval.weekly ? widget.habit.targetFrequency : profile.weeklyWorkouts;
    final sports = workouts.quickSports;
    final sport = _picked ?? (sports.contains(workouts.prefs.lastSport) ? workouts.prefs.lastSport : sports.first);
    final last = workouts.workouts.isEmpty ? null : workouts.workouts.first;

    return SpecialCard(
      habit: widget.habit,
      icon: LucideIcons.dumbbell,
      title: widget.habit.name,
      subtitle: l.workout_week(week.length, goal),
      progress: goal <= 0 ? null : (week.length / goal).clamp(0, 1).toDouble(),
      child: recorder.isRecording
          ? RecordingPanel(
              sport: recorder.sport!,
              state: recorder.state,
              color: color,
              onStop: _stop,
              onDiscard: _discard,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        onPressed: () async {
                          final s = await pickSport(context, sports, sport);
                          if (s != null) setState(() => _picked = s);
                        },
                        icon: Icon(sport.icon, size: 18),
                        label: Text(
                          sportLabel(context, sport),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: color),
                      onPressed: () => _start(sport),
                      icon: const Icon(LucideIcons.play, size: 18),
                      label: Text(l.workout_start),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        last == null ? l.workout_none_yet : l.workout_last(workoutSummary(context, last)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.tokens.muted,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => AppNavigator.push(
                        WorkoutFormPage.blank(sport),
                      ),
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: Text(l.workout_log_past),
                    ),
                  ],
                ),
                // No recording: just note that there was sport today.
                OutlinedButton.icon(
                  onPressed: () => showQuickWorkout(context, sport),
                  icon: const Icon(LucideIcons.zap, size: 16),
                  label: Text(l.quick_workout),
                ),
              ],
            ),
    );
  }
}

/// Notes a workout that was not recorded: the sport, how hard it felt
/// and roughly how long, today or yesterday.
Future<void> showQuickWorkout(BuildContext context, Sport sport) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _QuickWorkoutSheet(sport: sport),
);

class _QuickWorkoutSheet extends StatefulWidget {
  const _QuickWorkoutSheet({required this.sport});

  final Sport sport;

  @override
  State<_QuickWorkoutSheet> createState() => _QuickWorkoutSheetState();
}

class _QuickWorkoutSheetState extends State<_QuickWorkoutSheet> {
  late Sport _sport = widget.sport;
  int _effort = 2;
  int _minutes = 45;
  bool _yesterday = false;

  static const _durations = [15, 30, 45, 60, 90, 120];

  Future<void> _save() async {
    final workouts = context.read<WorkoutsController>();
    final habits = context.read<HabitsController>();
    final l = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final now = DateTime.now();
    final duration = Duration(minutes: _minutes);
    // Today it ended just now; yesterday in the early evening.
    final start = _yesterday ? AppClock.today().addDays(-1).add(const Duration(hours: 18)) : now.subtract(duration);
    final w = Workout(
      id: 'quick-${now.millisecondsSinceEpoch}',
      sport: _sport,
      start: start.isBefore(AppClock.today()) && !_yesterday ? AppClock.today() : start,
      duration: duration,
      effort: _effort,
    );
    await workouts.save(w, habits);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(content: Text(l.quick_workout_saved(workoutSummary(context, w)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final workouts = context.watch<WorkoutsController>();
    const colors = [Color(0xFF30D158), Color(0xFFFF9F0A), Color(0xFFFF453A)];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.quick_workout_title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              l.quick_workout_sub,
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(l.heart_today)),
                ButtonSegment(value: true, label: Text(l.quick_workout_yesterday)),
              ],
              selected: {_yesterday},
              onSelectionChanged: (v) => setState(() => _yesterday = v.first),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              onPressed: () async {
                final s = await pickSport(context, workouts.quickSports, _sport);
                if (s != null) setState(() => _sport = s);
              },
              icon: Icon(_sport.icon, size: 18),
              label: Text(sportLabel(context, _sport)),
            ),
            const SizedBox(height: 16),
            Text(l.effort_title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var e = 1; e <= 3; e++) ...[
                  if (e > 1) const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      showCheckmark: false,
                      selectedColor: colors[e - 1].withValues(alpha: 0.25),
                      side: BorderSide(color: colors[e - 1].withValues(alpha: _effort == e ? 1 : 0.35)),
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(effortLabel(context, e), textAlign: TextAlign.center),
                      ),
                      selected: _effort == e,
                      onSelected: (_) => setState(() => _effort = e),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Text(l.quick_workout_duration, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _durations)
                  ChoiceChip(
                    label: Text(formatDuration(Duration(minutes: m))),
                    selected: _minutes == m,
                    onSelected: (_) => setState(() => _minutes = m),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(LucideIcons.check),
              label: Text(l.quick_workout_save),
            ),
          ],
        ),
      ),
    );
  }
}

/// Starts recording [sport] with the GPS and step counter as set.
/// Starts recording [sport]; a run asks for its mode unless [mode] (with
/// [option]) is given, as the plan does.
Future<void> startWorkout(BuildContext context, Sport sport, {RunMode? mode, int? option}) async {
  final workouts = context.read<WorkoutsController>();
  final recorder = context.read<WorkoutRecorder>();
  final prefs = workouts.prefs;
  final l = context.l10n;
  final gps = prefs.useGps && sport.gps;
  final steps = prefs.useStepCounter && sport.has(SportMetric.steps);
  final messenger = ScaffoldMessenger.of(context);
  final title = sportLabel(context, sport);
  final allowed = await recorder.askPermissions(gps: gps, steps: steps);
  if (!allowed && gps) {
    messenger.showSnackBar(SnackBar(content: Text(l.workout_permission_denied)));
  }
  // The paired heart rate strap records along, when Bluetooth allows it.
  final sensor = prefs.hasSensor && await HrSensor.permissions() ? prefs.sensorAddress : null;
  // Without another strap, the Helio Strap's live heart rate records along.
  final helio = sensor == null && Helio.paired && await HrSensor.permissions();
  // A run can be guided: zone 2, endurance, tempo, intervals.
  ({RunMode mode, int option, int maxHr, int restHr, String title})? guide;
  if (sport == Sport.running && context.mounted) {
    final profile = context.read<ProfileController>().profile;
    final maxHr = maxHrFor(profile, workouts.workouts, AppClock.today());
    final restHr = zoneRestHrFor(profile);
    final pick = mode != null
        ? (mode: mode, option: option ?? defaultOption(mode))
        : await pickRunMode(context, maxHr: maxHr, restHr: restHr, hasHr: sensor != null || helio);
    if (pick == null || !context.mounted) return;
    final chosen = pick.mode;
    guide = (
      mode: chosen,
      option: pick.option,
      maxHr: maxHr,
      restHr: restHr,
      title: chosen == RunMode.free ? '' : runModeName(context, chosen),
    );
  }
  await recorder.start(
    sport,
    title: title,
    gps: gps && allowed,
    steps: steps,
    keepScreenOn: prefs.keepScreenOn,
    sensor: sensor,
    helio: helio ? (address: Helio.address, key: Helio.key) : null,
    guide: guide,
  );
  await workouts.setPrefs(prefs.copyWith(lastSport: sport));
}

/// Asks whether to save, go on or throw the recording away; the clock
/// stands still while it asks. Saving stops it and opens the new workout.
Future<void> finishWorkout(BuildContext context) async {
  final recorder = context.read<WorkoutRecorder>();
  final l = context.l10n;
  final wasPaused = recorder.isPaused;
  if (!wasPaused) await recorder.pause();
  if (!context.mounted) return;
  final choice = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(l.workout_finish_title),
      content: Text(l.workout_finish_body(formatClock(recorder.state.elapsed))),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, 'discard'),
          style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
          child: Text(l.workout_discard),
        ),
        TextButton(onPressed: () => Navigator.pop(dialog, 'resume'), child: Text(l.workout_resume)),
        FilledButton(onPressed: () => Navigator.pop(dialog, 'save'), child: Text(l.save)),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'save':
      final workout = await recorder.stop();
      if (workout == null || !context.mounted) return;
      await AppNavigator.push(WorkoutFormPage(workout: workout, isNew: true));
    case 'discard':
      if (!await discardWorkout(context) && !wasPaused) await recorder.resume();
    default:
      if (!wasPaused) await recorder.resume();
  }
}

/// Throws the recording away after asking; true when it went.
Future<bool> discardWorkout(BuildContext context) async {
  final recorder = context.read<WorkoutRecorder>();
  final ok = await showAppConfirmDialog(
    context,
    title: context.l10n.workout_discard_title,
    message: context.l10n.workout_discard_sure(formatClock(recorder.state.elapsed)),
    confirmLabel: context.l10n.workout_discard,
  );
  if (ok == true && context.mounted) {
    await recorder.discard();
    return true;
  }
  return false;
}

class RecordingPanel extends StatelessWidget {
  const RecordingPanel({
    super.key,
    required this.sport,
    required this.state,
    required this.color,
    required this.onStop,
    required this.onDiscard,
    this.large = false,
  });

  final Sport sport;
  final RecordingState state;
  final Color color;
  final VoidCallback onStop;
  final VoidCallback onDiscard;

  /// Bigger numbers, for the Workout tab.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final pace = state.meters > 50 && state.elapsed.inSeconds > 0
        ? state.elapsed.inSeconds / 60 / (state.meters / 1000)
        : null;
    final speed = state.meters > 50 && state.elapsed.inSeconds > 0
        ? (state.meters / 1000) / (state.elapsed.inSeconds / 3600)
        : null;
    final tiles = <(String, String)>[
      if (sport.has(SportMetric.distance) && sport.gps) (l.workout_distance, formatKm(state.meters)),
      if (sport.has(SportMetric.pace) && sport.gps) (l.workout_pace, pace == null ? '–' : formatPace(pace)),
      if (sport.has(SportMetric.speed))
        (
          l.workout_speed,
          speed == null ? '–' : '${speed.toStringAsFixed(1)} km/h',
        ),
      if (sport.has(SportMetric.steps)) (l.workout_steps, '${state.steps}'),
      if (sport.has(SportMetric.elevation) && sport.gps) (l.workout_elevation, '${state.elevation.round()} m'),
      // A strap with running dynamics, for indoor runs without GPS.
      if (state.sensor case final s? when s.speed > 0 && !sport.gps)
        (l.workout_speed, '${(s.speed * 3.6).toStringAsFixed(1)} km/h'),
      if (state.sensor case final s? when s.bikeRpm > 0) (l.wd_bike_cadence, '${s.bikeRpm.round()} rpm'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(sport.icon, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${l.workout_recording} · ${sportLabel(context, sport)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (sport.gps && !state.gpsFix && state.running)
              Text(
                l.workout_gps_waiting,
                style: TextStyle(fontSize: 12, color: context.tokens.muted),
              ),
            IconButton(
              key: const ValueKey('workout-alerts'),
              tooltip: l.alert_title,
              visualDensity: VisualDensity.compact,
              onPressed: () => showWorkoutAlerts(context, sport),
              icon: Badge(
                isLabelVisible: context.watch<WorkoutRecorder>().alerts.count > 0,
                label: Text('${context.watch<WorkoutRecorder>().alerts.count}'),
                child: Icon(LucideIcons.bellRing, size: 20, color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          formatClock(state.elapsed),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: large ? 56 : 40,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()],
            color: state.paused ? context.tokens.muted : null,
          ),
        ),
        if (state.paused)
          Text(
            l.workout_paused,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFFF9500)),
          ),
        if (context.watch<WorkoutRecorder>().coach case final c?) ...[
          const SizedBox(height: 8),
          CoachBanner(coach: c, state: state, color: color),
        ],
        if (state.sensor case final s?) ...[
          const SizedBox(height: 8),
          LiveHeart(sensor: s, large: large),
        ],
        if (tiles.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 16,
            runSpacing: 8,
            children: [
              for (final (label, value) in tiles)
                Column(
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: large ? 22 : 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.tokens.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            TextButton(onPressed: onDiscard, child: Text(l.workout_discard)),
            const Spacer(),
            OutlinedButton.icon(
              key: const ValueKey('workout-pause'),
              onPressed: () {
                final recorder = context.read<WorkoutRecorder>();
                state.paused ? recorder.resume() : recorder.pause();
              },
              icon: Icon(state.paused ? LucideIcons.play : LucideIcons.pause, size: 16),
              label: Text(state.paused ? l.workout_resume : l.workout_pause),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: color),
              onPressed: onStop,
              icon: const Icon(LucideIcons.square, size: 16),
              label: Text(l.workout_stop),
            ),
          ],
        ),
      ],
    );
  }
}

/// Quick sport picker: most used sports first.
Future<Sport?> pickSport(
  BuildContext context,
  List<Sport> sports,
  Sport selected,
) {
  return showModalBottomSheet<Sport>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in sports)
              ListTile(
                leading: Icon(s.icon),
                title: Text(sportLabel(context, s)),
                trailing: s == selected ? const Icon(LucideIcons.check) : null,
                onTap: () => Navigator.of(context).pop(s),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Imports Health Connect workouts quietly and says how many came in.
Future<void> importWorkouts(BuildContext context) async {
  final workouts = context.read<WorkoutsController>();
  final habits = context.read<HabitsController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final text = context.l10n.workout_imported;
  // Asks only for what is missing, such as heart rate for workouts
  // connected before it was part of the request.
  if (await HealthConnect.access([HealthKind.exercise]) == HealthAccess.granted) {
    await HealthConnect.request([HealthKind.exercise]);
  }
  final count = await workouts.importFromHealth(habits);
  if (await HealthConnect.access([HealthKind.heart]) == HealthAccess.granted) {
    await workouts.fillHeartRate();
  }
  if (count > 0) {
    messenger?.showSnackBar(SnackBar(content: Text(text(count))));
  }
}

void scheduleWorkoutImport(BuildContext context) => unawaited(importWorkouts(context));
