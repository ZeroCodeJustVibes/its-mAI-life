// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';

/// Create or edit a workout. Only the fields that make sense for the sport
/// are shown.
class WorkoutFormPage extends StatefulWidget {
  const WorkoutFormPage({super.key, required this.workout, this.isNew = false});

  WorkoutFormPage.blank(Sport sport, {super.key})
    : workout = Workout(
        id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
        sport: sport,
        start: DateTime.now().subtract(const Duration(hours: 1)),
        duration: const Duration(minutes: 45),
      ),
      isNew = true;

  final Workout workout;
  final bool isNew;

  @override
  State<WorkoutFormPage> createState() => _WorkoutFormPageState();
}

class _WorkoutFormPageState extends State<WorkoutFormPage> {
  late Workout _w = widget.workout;

  void _set(Workout w) => setState(() => _w = w);

  Future<double?> _number(
    String title,
    double? value, {
    String unit = '',
    bool decimals = false,
  }) => showNumberKeypadDialog(
    context,
    title: title,
    value: value ?? 0,
    unit: unit,
    decimals: decimals,
  );

  Future<void> _save() async {
    final workouts = context.read<WorkoutsController>();
    final habits = context.read<HabitsController>();
    final navigator = Navigator.of(context);
    await workouts.save(_w, habits);
    navigator.pop();
    // Logged afterwards: its heart rate and steps from what was stored.
    final saved = workouts.workouts.where((w) => w.id == _w.id).firstOrNull;
    if (saved != null && !saved.end.isAfter(DateTime.now()) && saved.source != WorkoutSource.recorded) {
      unawaited(workouts.loadSeries(saved));
    }
  }

  Future<void> _delete() async {
    final l = context.l10n;
    final ok = await showAppConfirmDialog(
      context,
      title: l.workout_delete,
      message: workoutSummary(context, _w),
      confirmLabel: l.delete,
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    await context.read<WorkoutsController>().remove(
      _w.id,
      context.read<HabitsController>(),
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final w = _w;
    final sport = w.sport;
    final profile = context.watch<ProfileController>().profile;
    final sports = context.read<WorkoutsController>().quickSports;
    final estimate = profile.kcalFor(met: sport.met, duration: w.duration).round();
    String opt(num? v, String unit) => v == null ? '–' : '${v is double ? v.round() : v}$unit';

    final metricRows = <Widget>[
      if (sport.has(SportMetric.distance))
        PickerRow(
          icon: LucideIcons.route,
          title: l.workout_distance,
          subtitle: [
            if (sport.has(SportMetric.pace) && w.paceMinPerKm != null) formatPace(w.paceMinPerKm!),
            if (sport.has(SportMetric.speed) && w.speedKmh != null) '${w.speedKmh!.toStringAsFixed(1)} km/h',
          ].join(' · ').ifEmptyNull,
          value: w.meters == null ? '–' : formatKm(w.meters!),
          onTap: () async {
            final v = await _number(
              l.workout_distance,
              w.meters == null ? null : w.meters! / 1000,
              unit: 'km',
              decimals: true,
            );
            if (v != null) _set(w.copyWith(meters: v * 1000));
          },
        ),
      if (sport.has(SportMetric.laps))
        PickerRow(
          icon: LucideIcons.repeat,
          title: l.workout_laps,
          value: opt(w.laps, ''),
          onTap: () async {
            final v = await _number(l.workout_laps, w.laps?.toDouble());
            if (v != null) _set(w.copyWith(laps: v.round()));
          },
        ),
      if (sport.has(SportMetric.steps))
        PickerRow(
          icon: LucideIcons.footprints,
          title: l.workout_steps,
          value: opt(w.steps, ''),
          onTap: () async {
            final v = await _number(l.workout_steps, w.steps?.toDouble());
            if (v != null) _set(w.copyWith(steps: v.round()));
          },
        ),
      if (sport.has(SportMetric.elevation))
        PickerRow(
          icon: LucideIcons.mountain,
          title: l.workout_elevation,
          value: opt(w.elevation, ' m'),
          onTap: () async {
            final v = await _number(
              l.workout_elevation,
              w.elevation,
              unit: 'm',
            );
            if (v != null) _set(w.copyWith(elevation: v));
          },
        ),
      if (sport.has(SportMetric.routes))
        PickerRow(
          icon: LucideIcons.flag,
          title: l.workout_routes,
          value: opt(w.routes, ''),
          onTap: () async {
            final v = await _number(l.workout_routes, w.routes?.toDouble());
            if (v != null) _set(w.copyWith(routes: v.round()));
          },
        ),
      if (sport.has(SportMetric.grade))
        PickerRow(
          icon: LucideIcons.signal,
          title: l.workout_grade,
          value: w.grade.isEmpty ? '–' : w.grade,
          onTap: () async {
            final v = await showTextInputDialog(
              context,
              title: l.workout_grade,
              initial: w.grade,
              hint: l.workout_grade_hint,
            );
            if (v != null) _set(w.copyWith(grade: v.trim()));
          },
        ),
      if (sport.has(SportMetric.sets))
        PickerRow(
          icon: LucideIcons.layers,
          title: l.workout_sets,
          value: opt(w.sets, ''),
          onTap: () async {
            final v = await _number(l.workout_sets, w.sets?.toDouble());
            if (v != null) _set(w.copyWith(sets: v.round()));
          },
        ),
      if (sport.has(SportMetric.reps))
        PickerRow(
          icon: LucideIcons.hash,
          title: l.workout_reps,
          value: opt(w.reps, ''),
          onTap: () async {
            final v = await _number(l.workout_reps, w.reps?.toDouble());
            if (v != null) _set(w.copyWith(reps: v.round()));
          },
        ),
      if (sport.has(SportMetric.heartRate)) ...[
        PickerRow(
          icon: LucideIcons.heartPulse,
          title: l.workout_avg_hr,
          value: opt(w.avgHr, ' bpm'),
          onTap: () async {
            final v = await _number(
              l.workout_avg_hr,
              w.avgHr?.toDouble(),
              unit: 'bpm',
            );
            if (v != null) _set(w.copyWith(avgHr: v.round()));
          },
        ),
        PickerRow(
          icon: LucideIcons.activity,
          title: l.workout_max_hr,
          value: opt(w.maxHr, ' bpm'),
          onTap: () async {
            final v = await _number(
              l.workout_max_hr,
              w.maxHr?.toDouble(),
              unit: 'bpm',
            );
            if (v != null) _set(w.copyWith(maxHr: v.round()));
          },
        ),
      ],
      if (sport.has(SportMetric.kcal))
        PickerRow(
          icon: LucideIcons.flame,
          title: l.workout_kcal,
          subtitle: w.kcal == null ? l.workout_kcal_estimate(estimate) : null,
          value: opt(w.kcal, ' kcal'),
          onTap: () async {
            final v = await _number(
              l.workout_kcal,
              w.kcal ?? estimate.toDouble(),
              unit: 'kcal',
            );
            if (v != null) _set(w.copyWith(kcal: v));
          },
        ),
    ];

    // A finished recording is not kept until it is saved: leaving asks.
    final unsaved = widget.isNew && _w.source == WorkoutSource.recorded;
    return PopScope(
      canPop: !unsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.isNew ? l.workout_new : l.workout_edit),
          actions: [
            if (!widget.isNew)
              IconButton(
                tooltip: l.workout_delete,
                onPressed: _delete,
                icon: const Icon(LucideIcons.trash2),
              ),
            TextButton(onPressed: _save, child: Text(l.save)),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Card(
              child: Column(
                children: [
                  PickerRow(
                    icon: sport.icon,
                    title: l.workout_sport,
                    value: sportLabel(context, sport),
                    onTap: () => showOptionSheet(
                      context,
                      title: l.workout_sport,
                      options: [for (final s in sports) sportLabel(context, s)],
                      index: sports.indexOf(sport),
                      onSelected: (i) => _set(w.copyWith(sport: sports[i])),
                    ),
                  ),
                  settingsDivider(context),
                  PickerRow(
                    icon: LucideIcons.calendarClock,
                    title: l.workout_when,
                    value: DateFormat.MMMEd().add_Hm().format(w.start),
                    onTap: () async {
                      final day = await showDatePicker(
                        context: context,
                        initialDate: w.start,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (day == null || !context.mounted) return;
                      final minute = await pickMinuteOfDay(
                        context,
                        w.start.hour * 60 + w.start.minute,
                      );
                      final m = minute ?? w.start.hour * 60 + w.start.minute;
                      _set(
                        w.copyWith(
                          start: DateTime(
                            day.year,
                            day.month,
                            day.day,
                            m ~/ 60,
                            m % 60,
                          ),
                        ),
                      );
                    },
                  ),
                  settingsDivider(context),
                  PickerRow(
                    icon: LucideIcons.timer,
                    title: l.workout_duration,
                    value: formatDuration(w.duration),
                    onTap: () async {
                      final v = await showNumberKeypadDialog(
                        context,
                        title: l.workout_duration,
                        value: w.duration.inMinutes.toDouble(),
                        clock: true,
                      );
                      if (v != null && v > 0) {
                        _set(w.copyWith(duration: Duration(minutes: v.round())));
                      }
                    },
                  ),
                ],
              ),
            ),
            if (metricRows.isNotEmpty) ...[
              const SizedBox(height: 16),
              SectionLabel(sportLabel(context, sport)),
              Card(
                child: Column(
                  children: [
                    for (var i = 0; i < metricRows.length; i++) ...[
                      if (i > 0) settingsDivider(context),
                      metricRows[i],
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  PickerRow(
                    icon: LucideIcons.type,
                    title: l.workout_title_field,
                    value: w.title.isEmpty ? '–' : w.title,
                    onTap: () async {
                      final v = await showTextInputDialog(
                        context,
                        title: l.workout_title_field,
                        initial: w.title,
                      );
                      if (v != null) _set(w.copyWith(title: v.trim()));
                    },
                  ),
                  settingsDivider(context),
                  SettingRow(
                    icon: LucideIcons.gauge,
                    title: l.effort_title,
                    trailing: Segmented(
                      options: ['–', l.effort_easy, l.effort_medium, l.effort_hard],
                      index: w.effort ?? 0,
                      onChanged: (i) => _set(w.copyWith(effort: i)),
                    ),
                  ),
                  settingsDivider(context),
                  PickerRow(
                    icon: LucideIcons.notebookPen,
                    title: l.workout_notes,
                    subtitle: w.notes.isEmpty ? null : w.notes,
                    value: w.notes.isEmpty ? '–' : null,
                    onTap: () async {
                      final v = await showTextInputDialog(
                        context,
                        title: l.workout_notes,
                        initial: w.notes,
                        maxLines: 5,
                      );
                      if (v != null) _set(w.copyWith(notes: v.trim()));
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                switch (w.source) {
                  WorkoutSource.health =>
                    workoutAppName(w.app).isEmpty
                        ? l.workout_source_health
                        : l.workout_source_app(workoutAppName(w.app)),
                  WorkoutSource.recorded => l.workout_source_recorded,
                  WorkoutSource.manual => l.workout_source_manual,
                },
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Leaving an unsaved recording: save it, stay, or throw it away.
  Future<void> _leave() async {
    final l = context.l10n;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l.workout_unsaved_title),
        content: Text(l.workout_unsaved_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'discard'),
            style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
            child: Text(l.workout_discard),
          ),
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(l.workout_keep_editing)),
          FilledButton(onPressed: () => Navigator.pop(dialog, 'save'), child: Text(l.save)),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'save') return _save();
    if (choice != 'discard') return;
    final sure = await showAppConfirmDialog(
      context,
      title: l.workout_discard_title,
      message: l.workout_discard_sure(formatClock(_w.duration)),
      confirmLabel: l.workout_discard,
    );
    if (sure != true || !mounted) return;
    final navigator = Navigator.of(context);
    await WorkoutSeriesStore.remove(_w.id);
    navigator.pop();
  }
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
