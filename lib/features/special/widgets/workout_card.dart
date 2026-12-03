// its mAI life: the Workout card on Today. Pick a sport, start and stop a
// recording, or log a workout afterwards.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:its_mai_life/features/profile/widgets/health_history_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/features/special/pages/workout_settings_page.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';

class WorkoutCard extends StatefulWidget {
  const WorkoutCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<WorkoutCard> createState() => _WorkoutCardState();
}

class _WorkoutCardState extends State<WorkoutCard> {
  Sport? _picked;

  Future<void> _start(Sport sport) async {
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
      messenger.showSnackBar(
        SnackBar(content: Text(l.workout_permission_denied)),
      );
    }
    await recorder.start(
      sport,
      title: title,
      gps: gps && allowed,
      steps: steps,
      keepScreenOn: prefs.keepScreenOn,
    );
    await workouts.setPrefs(prefs.copyWith(lastSport: sport));
  }

  Future<void> _stop() async {
    final recorder = context.read<WorkoutRecorder>();
    final workout = await recorder.stop();
    if (workout == null || !mounted) return;
    await AppNavigator.push(WorkoutFormPage(workout: workout, isNew: true));
  }

  Future<void> _discard() async {
    final ok = await showAppConfirmDialog(
      context,
      title: context.l10n.workout_discard,
      message: context.l10n.workout_discard_body,
      confirmLabel: context.l10n.workout_discard,
    );
    if (ok == true && mounted) await context.read<WorkoutRecorder>().discard();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final workouts = context.watch<WorkoutsController>();
    final recorder = context.watch<WorkoutRecorder>();
    final profile = context.watch<ProfileController>().profile;
    final color = widget.habit.color;
    final week = workouts.weekOf(AppClock.today());
    final goal = widget.habit.interval == HabitInterval.weekly
        ? widget.habit.targetFrequency
        : profile.weeklyWorkouts;
    final sports = workouts.quickSports;
    final sport =
        _picked ??
        (sports.contains(workouts.prefs.lastSport)
            ? workouts.prefs.lastSport
            : sports.first);
    final last = workouts.workouts.isEmpty ? null : workouts.workouts.first;

    return SpecialCard(
      habit: widget.habit,
      icon: LucideIcons.dumbbell,
      title: widget.habit.name,
      subtitle: l.workout_week(week.length, goal),
      progress: goal <= 0 ? null : (week.length / goal).clamp(0, 1).toDouble(),
      menu: [
        (
          LucideIcons.history,
          l.workout_history,
          () => AppNavigator.push(const WorkoutsPage()),
        ),
        (
          LucideIcons.history,
          l.health_history,
          () => pickHealthHistory(context, what: HealthHistory.workouts),
        ),
        (
          LucideIcons.slidersHorizontal,
          l.workout_settings,
          () => AppNavigator.push(WorkoutSettingsPage(habit: widget.habit)),
        ),
      ],
      child: recorder.isRecording
          ? _Recording(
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
                        last == null
                            ? l.workout_none_yet
                            : l.workout_last(workoutSummary(context, last)),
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
              ],
            ),
    );
  }
}

class _Recording extends StatelessWidget {
  const _Recording({
    required this.sport,
    required this.state,
    required this.color,
    required this.onStop,
    required this.onDiscard,
  });

  final Sport sport;
  final RecordingState state;
  final Color color;
  final VoidCallback onStop;
  final VoidCallback onDiscard;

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
      if (sport.has(SportMetric.distance) && sport.gps)
        (l.workout_distance, formatKm(state.meters)),
      if (sport.has(SportMetric.pace) && sport.gps)
        (l.workout_pace, pace == null ? '–' : formatPace(pace)),
      if (sport.has(SportMetric.speed))
        (
          l.workout_speed,
          speed == null ? '–' : '${speed.toStringAsFixed(1)} km/h',
        ),
      if (sport.has(SportMetric.steps)) (l.workout_steps, '${state.steps}'),
      if (sport.has(SportMetric.elevation) && sport.gps)
        (l.workout_elevation, '${state.elevation.round()} m'),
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
          ],
        ),
        const SizedBox(height: 8),
        Text(
          formatClock(state.elapsed),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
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
                      style: const TextStyle(
                        fontSize: 18,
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
  final count = await workouts.importFromHealth(habits);
  if (count > 0) {
    messenger?.showSnackBar(SnackBar(content: Text(text(count))));
  }
}

void scheduleWorkoutImport(BuildContext context) =>
    unawaited(importWorkouts(context));
