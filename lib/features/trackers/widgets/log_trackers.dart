// its mAI life: the trackers you log as things happen: symptoms with how
// bad they are, and caffeine and alcohol by the drink.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart'
    show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

// ---------------------------------------------------------------- symptoms

/// Symptoms offered before you have logged any of your own.
List<String> defaultSymptoms(BuildContext context) {
  final l = context.l10n;
  return [
    l.symptom_headache,
    l.symptom_back,
    l.symptom_stomach,
    l.symptom_fatigue,
    l.symptom_cold,
    l.symptom_joints,
    l.symptom_allergy,
  ];
}

/// The names you used, most frequent first, then the defaults.
List<String> symptomNames(BuildContext context, List<Measurement> all) {
  final counts = <String, int>{};
  for (final m in all) {
    counts[m.tag] = (counts[m.tag] ?? 0) + 1;
  }
  final used = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [
    ...used,
    for (final d in defaultSymptoms(context))
      if (!counts.containsKey(d)) d,
  ];
}

Color severityColor(double v) => Color.lerp(
  const Color(0xFFFFC107),
  const Color(0xFFE53935),
  (v / 10).clamp(0.0, 1.0),
)!;

Future<void> _syncSymptomDay(
  HabitsController habits,
  Habit habit,
  DateTime at,
) async {
  final day = at.atMidnight;
  final same = Measurements.of(
    MeasureType.symptom,
  ).where((m) => m.at.atMidnight == day);
  await habits.setProgress(
    habit.id,
    day,
    same.isEmpty ? 0 : same.map((m) => m.value).reduce(math.max),
  );
}

Future<void> logSymptom(
  BuildContext context,
  Habit habit, {
  Measurement? initial,
}) async {
  final habits = context.read<HabitsController>();
  final m = await showModalBottomSheet<Measurement>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SymptomSheet(color: habit.color, initial: initial),
  );
  if (m == null) return;
  await Measurements.save(MeasureType.symptom, m);
  await _syncSymptomDay(habits, habit, m.at);
  if (initial != null && initial.at.atMidnight != m.at.atMidnight) {
    await _syncSymptomDay(habits, habit, initial.at);
  }
}

class _SymptomSheet extends StatefulWidget {
  const _SymptomSheet({required this.color, this.initial});

  final Color color;
  final Measurement? initial;

  @override
  State<_SymptomSheet> createState() => _SymptomSheetState();
}

class _SymptomSheetState extends State<_SymptomSheet> {
  late final _name = TextEditingController(text: widget.initial?.tag ?? '');
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  late double _severity = widget.initial?.value ?? 4;
  late DateTime _at = widget.initial?.at ?? DateTime.now();

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (time == null) return;
    setState(
      () =>
          _at = DateTime(_at.year, _at.month, _at.day, time.hour, time.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final names = symptomNames(
      context,
      Measurements.of(MeasureType.symptom),
    ).take(10);
    final color = severityColor(_severity);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.initial == null ? l.symptom_add : l.symptom_edit,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final n in names)
                ChoiceChip(
                  label: Text(n),
                  selected: _name.text == n,
                  onSelected: (_) => setState(() => _name.text = n),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l.symptom_name,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          Row(
            children: [
              Text(
                l.symptom_severity,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Text(
                '${_severity.round()} / 10',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          Slider(
            value: _severity,
            max: 10,
            divisions: 10,
            activeColor: color,
            onChanged: (v) => setState(() => _severity = v),
          ),
          Row(
            children: [
              Text(
                l.symptom_mild,
                style: TextStyle(fontSize: 12, color: context.tokens.muted),
              ),
              const Spacer(),
              Text(
                l.symptom_severe,
                style: TextStyle(fontSize: 12, color: context.tokens.muted),
              ),
            ],
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.clock),
            title: Text(l.symptom_when),
            trailing: Text(
              formatTime(context, _at),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: _pickTime,
          ),
          TextField(
            controller: _note,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: l.bp_note,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: widget.color,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _name.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    Measurement(
                      id: widget.initial?.id ?? Measurement.newId(),
                      at: _at,
                      value: _severity.roundToDouble(),
                      tag: _name.text.trim(),
                      note: _note.text.trim(),
                    ),
                  ),
            child: Text(l.save),
          ),
        ],
      ),
    );
  }
}

class _SymptomChip extends StatelessWidget {
  const _SymptomChip({required this.m});

  final Measurement m;

  @override
  Widget build(BuildContext context) {
    final color = severityColor(m.value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '${m.tag} ${m.value.round()}',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: Color.lerp(
            color,
            Theme.of(context).colorScheme.onSurface,
            0.3,
          ),
        ),
      ),
    );
  }
}

class SymptomsCard extends StatelessWidget {
  const SymptomsCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final all = Measurements.of(MeasureType.symptom);
        final today = AppClock.today();
        final todays = all.where((m) => m.at.atMidnight == today).toList();
        final week = all
            .where((m) => today.difference(m.at.atMidnight).inDays < 7)
            .toList();
        final days = {for (final m in week) m.at.atMidnight}.length;
        final muted = context.tokens.muted;
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.stethoscope,
          title: habit.name,
          subtitle: todays.isEmpty
              ? l.symptom_none_today
              : l.symptom_today(todays.length),
          onOpen: () => AppNavigator.push(SymptomsPage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (todays.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final m in todays) _SymptomChip(m: m)],
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      week.isEmpty ? l.symptom_hint : l.symptom_week(days),
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => logSymptom(context, habit),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: Text(l.bp_add_short),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class SymptomsPage extends StatefulWidget {
  const SymptomsPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<SymptomsPage> createState() => _SymptomsPageState();
}

class _SymptomsPageState extends State<SymptomsPage> {
  TrackerRange _range = TrackerRange.month;
  String? _filter;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>();
    final habit = habits.byId(widget.habitId);
    if (habit == null) return const Scaffold();
    final color = habit.color;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final all = Measurements.of(MeasureType.symptom);
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final inRange = all
            .where((m) => !m.at.atMidnight.isBefore(first))
            .toList();
        final shown = _filter == null
            ? inRange
            : inRange.where((m) => m.tag == _filter).toList();
        final daily = List<double?>.filled(_range.days, null);
        for (final m in shown) {
          final i = m.at.atMidnight.difference(first).inDays;
          if (i >= 0 && i < daily.length) {
            daily[i] = math.max(daily[i] ?? 0, m.value);
          }
        }
        final byName = <String, List<Measurement>>{};
        for (final m in inRange) {
          (byName[m.tag] ??= []).add(m);
        }
        final names = byName.keys.toList()
          ..sort((a, b) => byName[b]!.length.compareTo(byName[a]!.length));
        final muted = context.tokens.muted;
        final locale = Localizations.localeOf(context).toString();
        final days = {for (final m in shown) m.at.atMidnight}.length;
        return Scaffold(
          appBar: AppBar(
            title: Text(habit.name),
            actions: [
              IconButton(
                tooltip: l.tracker_habit_details,
                icon: const Icon(LucideIcons.calendarDays),
                onPressed: () =>
                    AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: color,
            foregroundColor: Colors.white,
            onPressed: () => logSymptom(context, habit),
            icon: const Icon(LucideIcons.plus),
            label: Text(l.bp_add_short),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(
                    value: '$days',
                    label: l.symptom_days,
                    color: color,
                    strong: true,
                  ),
                  TrackerStat(
                    value: '${shown.length}',
                    label: l.symptom_entries,
                    color: color,
                  ),
                  TrackerStat(
                    value: shown.isEmpty
                        ? '–'
                        : (shown.map((m) => m.value).reduce((a, b) => a + b) /
                                  shown.length)
                              .toStringAsFixed(1),
                    label: l.symptom_avg_severity,
                    color: color,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: TrackerRangePicker(
                  value: _range,
                  onChanged: (r) => setState(() => _range = r),
                ),
              ),
              const SizedBox(height: 12),
              if (names.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(l.symptom_all),
                        selected: _filter == null,
                        onSelected: (_) => setState(() => _filter = null),
                      ),
                      for (final n in names)
                        ChoiceChip(
                          label: Text(n),
                          selected: _filter == n,
                          onSelected: (_) => setState(() => _filter = n),
                        ),
                    ],
                  ),
                ),
              TrackerSection(
                title: l.symptom_chart,
                subtitle: l.symptom_chart_sub,
                child: shown.isEmpty
                    ? SizedBox(
                        height: 80,
                        child: Center(
                          child: Text(
                            l.symptom_hint,
                            style: TextStyle(color: muted),
                          ),
                        ),
                      )
                    : GoalBarChart(
                        values: daily,
                        firstDay: first,
                        color: color,
                        goal: 0,
                        height: 150,
                      ),
              ),
              if (names.isNotEmpty)
                TrackerSection(
                  title: l.symptom_most,
                  child: Column(
                    children: [
                      for (final n in names)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  n,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                l.symptom_times(byName[n]!.length),
                                style: TextStyle(fontSize: 12.5, color: muted),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Ø ${(byName[n]!.map((m) => m.value).reduce((a, b) => a + b) / byName[n]!.length).toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: severityColor(
                                    byName[n]!
                                            .map((m) => m.value)
                                            .reduce((a, b) => a + b) /
                                        byName[n]!.length,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              if (shown.isNotEmpty)
                TrackerSection(
                  title: l.symptom_entries,
                  child: Column(
                    children: [
                      for (final m in shown.reversed.take(60))
                        _EntryRow(
                          color: severityColor(m.value),
                          title: '${m.tag} · ${m.value.round()}/10',
                          sub: [
                            '${DateFormat.MMMEd(locale).format(m.at)}, ${formatTime(context, m.at)}',
                            if (m.note.isNotEmpty) m.note,
                          ].join(' · '),
                          onTap: () => logSymptom(context, habit, initial: m),
                          onDelete: () async {
                            await Measurements.remove(
                              MeasureType.symptom,
                              m.id,
                            );
                            await _syncSymptomDay(habits, habit, m.at);
                          },
                        ),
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

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.color,
    required this.title,
    required this.sub,
    required this.onDelete,
    this.onTap,
  });

  final Color color;
  final String title;
  final String sub;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.l10n.delete,
              visualDensity: VisualDensity.compact,
              icon: Icon(LucideIcons.trash2, size: 18, color: muted),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ drinks

/// A day's caffeine above this is more than health agencies advise (mg).
const caffeineLimit = 400.0;

/// Caffeine after this hour tends to cost sleep.
const caffeineCutoffHour = 14;

String drinkLabel(BuildContext context, DrinkKind k) {
  final l = context.l10n;
  return switch (k) {
    DrinkKind.coffee => l.drink_coffee,
    DrinkKind.espresso => l.drink_espresso,
    DrinkKind.tea => l.drink_tea,
    DrinkKind.energy => l.drink_energy,
    DrinkKind.cola => l.drink_cola,
    DrinkKind.beer => l.drink_beer,
    DrinkKind.wine => l.drink_wine,
    DrinkKind.spirits => l.drink_spirits,
    DrinkKind.cocktail => l.drink_cocktail,
  };
}

IconData drinkIcon(DrinkKind k) => switch (k) {
  DrinkKind.coffee || DrinkKind.espresso => LucideIcons.coffee,
  DrinkKind.tea => LucideIcons.leaf,
  DrinkKind.energy => LucideIcons.zap,
  DrinkKind.cola => LucideIcons.cupSoda,
  DrinkKind.beer => LucideIcons.beer,
  DrinkKind.wine => LucideIcons.wine,
  _ => LucideIcons.martini,
};

String drinkAmount(BuildContext context, Measurement m) {
  final k = DrinkKind.byName(m.tag);
  if (k == null) return '';
  return k.caffeine
      ? '${m.value.round()} mg'
      : context.l10n.drink_units(m.value.toStringAsFixed(1));
}

Future<void> _syncDrinkDay(
  HabitsController habits,
  Habit habit,
  DateTime at,
) async {
  final day = at.atMidnight;
  // The calendar shows the number of drinks of the day.
  final count = Measurements.of(
    MeasureType.drink,
  ).where((m) => m.at.atMidnight == day).length;
  await habits.setProgress(habit.id, day, count.toDouble());
}

Future<void> addDrink(BuildContext context, Habit habit, DrinkKind kind) async {
  final habits = context.read<HabitsController>();
  final m = Measurement(
    id: Measurement.newId(),
    at: DateTime.now(),
    value: kind.amount,
    tag: kind.name,
  );
  await Measurements.save(MeasureType.drink, m);
  await _syncDrinkDay(habits, habit, m.at);
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(context.l10n.drink_added(drinkLabel(context, kind))),
      action: SnackBarAction(
        label: context.l10n.undo,
        onPressed: () async {
          await Measurements.remove(MeasureType.drink, m.id);
          await _syncDrinkDay(habits, habit, m.at);
        },
      ),
    ),
  );
}

class _DrinkButtons extends StatelessWidget {
  const _DrinkButtons({required this.habit, required this.kinds});

  final Habit habit;
  final List<DrinkKind> kinds;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final k in kinds)
        ActionChip(
          avatar: Icon(drinkIcon(k), size: 16, color: habit.color),
          label: Text(drinkLabel(context, k)),
          onPressed: () => addDrink(context, habit, k),
        ),
    ],
  );
}

class DrinksCard extends StatelessWidget {
  const DrinksCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final all = Measurements.of(MeasureType.drink);
        final today = AppClock.today();
        final d = drinksOn(all, today);
        final muted = context.tokens.muted;
        final late =
            d.lastCaffeine != null &&
            d.lastCaffeine!.hour >= caffeineCutoffHour;
        final color = habit.color;
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.coffee,
          title: habit.name,
          subtitle: d.caffeine == 0 && d.alcohol == 0
              ? l.drink_none_today
              : d.alcohol == 0
              ? l.drink_today_caffeine(d.caffeine.round())
              : l.drink_today(d.caffeine.round(), d.alcohol.toStringAsFixed(1)),
          progress: (d.caffeine / caffeineLimit).clamp(0, 1).toDouble(),
          onOpen: () => AppNavigator.push(DrinksPage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.coffee, size: 15, color: color),
                  const SizedBox(width: 6),
                  Text(
                    l.drink_caffeine_of(
                      '${d.caffeine.round()}',
                      '${caffeineLimit.round()}',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  if (d.lastCaffeine != null)
                    Text(
                      l.drink_last_caffeine(
                        formatTime(context, d.lastCaffeine!),
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: late ? const Color(0xFFFF9500) : muted,
                        fontWeight: late ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                ],
              ),
              if (d.alcohol > 0) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(LucideIcons.wine, size: 15, color: color),
                    const SizedBox(width: 6),
                    Text(
                      l.drink_units(d.alcohol.toStringAsFixed(1)),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              _DrinkButtons(
                habit: habit,
                kinds: const [
                  DrinkKind.coffee,
                  DrinkKind.espresso,
                  DrinkKind.tea,
                  DrinkKind.beer,
                  DrinkKind.wine,
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class DrinksPage extends StatefulWidget {
  const DrinksPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<DrinksPage> createState() => _DrinksPageState();
}

class _DrinksPageState extends State<DrinksPage> {
  TrackerRange _range = TrackerRange.month;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>();
    final habit = habits.byId(widget.habitId);
    if (habit == null) return const Scaffold();
    final color = habit.color;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final all = Measurements.of(MeasureType.drink);
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final days = [
          for (var i = 0; i < _range.days; i++) drinksOn(all, first.addDays(i)),
        ];
        final caffeine = [
          for (final d in days) d.caffeine > 0 ? d.caffeine : null,
        ];
        final alcohol = [
          for (final d in days) d.alcohol > 0 ? d.alcohol : null,
        ];
        final coffeeDays = caffeine.whereType<double>().toList();
        final avg = coffeeDays.isEmpty
            ? 0.0
            : coffeeDays.reduce((a, b) => a + b) / _range.days;
        final lateDays = days
            .where(
              (d) =>
                  d.lastCaffeine != null &&
                  d.lastCaffeine!.hour >= caffeineCutoffHour,
            )
            .length;
        final soberDays = days.where((d) => d.alcohol == 0).length;
        final weekAlcohol = days
            .skip(math.max(0, days.length - 7))
            .fold(0.0, (a, d) => a + d.alcohol);
        final muted = context.tokens.muted;
        final locale = Localizations.localeOf(context).toString();
        final shown = all
            .where((m) => !m.at.atMidnight.isBefore(first))
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(habit.name),
            actions: [
              IconButton(
                tooltip: l.tracker_habit_details,
                icon: const Icon(LucideIcons.calendarDays),
                onPressed: () =>
                    AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(
                    value: '${avg.round()}',
                    label: l.drink_avg_caffeine,
                    color: color,
                    strong: true,
                  ),
                  TrackerStat(
                    value: '$lateDays',
                    label: l.drink_late_days,
                    color: color,
                  ),
                  TrackerStat(
                    value: weekAlcohol.toStringAsFixed(1),
                    label: l.drink_week_alcohol,
                    color: color,
                  ),
                  TrackerStat(
                    value: '$soberDays',
                    label: l.drink_sober_days,
                    color: color,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.drink_quick_add,
                child: _DrinkButtons(habit: habit, kinds: DrinkKind.values),
              ),
              Center(
                child: TrackerRangePicker(
                  value: _range,
                  onChanged: (r) => setState(() => _range = r),
                ),
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.drink_caffeine_chart,
                subtitle: l.drink_caffeine_chart_sub(
                  caffeineLimit.round(),
                  caffeineCutoffHour,
                ),
                child: coffeeDays.isEmpty
                    ? SizedBox(
                        height: 80,
                        child: Center(
                          child: Text(
                            l.drink_none_today,
                            style: TextStyle(color: muted),
                          ),
                        ),
                      )
                    : GoalBarChart(
                        values: caffeine,
                        firstDay: first,
                        color: color,
                        goal: caffeineLimit,
                        goalLabel: '${caffeineLimit.round()} mg',
                        height: 150,
                        overIsBad: true,
                      ),
              ),
              if (alcohol.any((v) => v != null))
                TrackerSection(
                  title: l.drink_alcohol_chart,
                  subtitle: l.drink_alcohol_chart_sub,
                  child: GoalBarChart(
                    values: alcohol,
                    firstDay: first,
                    color: const Color(0xFFBF5AF2),
                    goal: 0,
                    height: 130,
                  ),
                ),
              if (shown.isNotEmpty)
                TrackerSection(
                  title: l.drink_list,
                  child: Column(
                    children: [
                      for (final m in shown.reversed.take(60))
                        if (DrinkKind.byName(m.tag) case final k?)
                          _EntryRow(
                            color: k.caffeine ? color : const Color(0xFFBF5AF2),
                            title:
                                '${drinkLabel(context, k)} · ${drinkAmount(context, m)}',
                            sub:
                                '${DateFormat.MMMEd(locale).format(m.at)}, ${formatTime(context, m.at)}',
                            onDelete: () async {
                              await Measurements.remove(
                                MeasureType.drink,
                                m.id,
                              );
                              await _syncDrinkDay(habits, habit, m.at);
                            },
                          ),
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
