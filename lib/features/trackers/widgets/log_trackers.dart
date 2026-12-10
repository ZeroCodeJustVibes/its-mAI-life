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
import 'package:its_mai_life/features/trackers/data/drinks.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/symptom_list.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart'
    show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

// ---------------------------------------------------------------- symptoms

/// A built-in symptom's name.
String builtInSymptom(BuildContext context, String id) {
  final l = context.l10n;
  return switch (id) {
    'headache' => l.symptom_headache,
    'back' => l.symptom_back,
    'stomach' => l.symptom_stomach,
    'fatigue' => l.symptom_fatigue,
    'cold' => l.symptom_cold,
    'joints' => l.symptom_joints,
    _ => l.symptom_allergy,
  };
}

/// The built-in symptoms you did not hide.
List<String> defaultSymptoms(BuildContext context) {
  final hidden = SymptomList.hidden;
  return [
    for (final id in SymptomList.builtIn)
      if (!hidden.contains(id)) builtInSymptom(context, id),
  ];
}

/// The names you used, most frequent first, then your own symptoms and
/// the built-in ones. Hidden built-in ones stay out unless you used them.
List<String> symptomNames(BuildContext context, List<Measurement> all) {
  final counts = <String, int>{};
  for (final m in all) {
    counts[m.tag] = (counts[m.tag] ?? 0) + 1;
  }
  final hidden = {for (final id in SymptomList.hidden) builtInSymptom(context, id)};
  final used = counts.keys.where((n) => !hidden.contains(n)).toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [
    ...used,
    for (final d in [...SymptomList.own, ...defaultSymptoms(context)])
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
                tooltip: l.symptom_settings,
                icon: const Icon(LucideIcons.settings2),
                onPressed: () => AppNavigator.push(const SymptomSettingsPage()),
              ),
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

/// Your own symptoms and which built-in ones the tracker offers.
class SymptomSettingsPage extends StatelessWidget {
  const SymptomSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.symptom_settings)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.symptom_add_own),
      ),
      body: ValueListenableBuilder(
        valueListenable: SymptomList.revision,
        builder: (context, _, _) {
          final own = SymptomList.own;
          final hidden = SymptomList.hidden;
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(l.symptom_settings_help, style: TextStyle(fontSize: 13, color: muted)),
              ),
              TrackerSection(
                title: l.symptom_own,
                child: own.isEmpty
                    ? Text(l.symptom_own_none, style: TextStyle(fontSize: 13, color: muted))
                    : Column(
                        children: [
                          for (final n in own)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(LucideIcons.stethoscope),
                              title: Text(n),
                              onTap: () => _edit(context, n),
                              trailing: IconButton(
                                tooltip: l.delete,
                                icon: const Icon(LucideIcons.trash2),
                                onPressed: () => SymptomList.remove(n),
                              ),
                            ),
                        ],
                      ),
              ),
              TrackerSection(
                title: l.symptom_built_in,
                child: Column(
                  children: [
                    for (final id in SymptomList.builtIn)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(builtInSymptom(context, id)),
                        value: !hidden.contains(id),
                        onChanged: (on) => SymptomList.setShown(id, on == true),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, String? name) async {
    final l = context.l10n;
    final controller = TextEditingController(text: name ?? '');
    final out = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name == null ? l.symptom_add_own : l.symptom_rename),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: l.symptom_name),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(l.save)),
        ],
      ),
    );
    // Left to the garbage collector: the dialog still shows it while it closes.
    if (out == null || out.trim().isEmpty) return;
    if (name == null) {
      await SymptomList.add(out);
    } else {
      await SymptomList.rename(name, out);
    }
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

String _kindLabel(BuildContext context, DrinkKind k) {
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
    DrinkKind.mate => l.drink_mate,
  };
}

String drinkLabel(BuildContext context, DrinkChoice d) =>
    d.custom?.name ?? (d.kind == null ? context.l10n.drink_own : _kindLabel(context, d.kind!));

/// The name of a logged drink; your own drinks keep a plain name once
/// they are deleted.
String drinkLabelOfTag(BuildContext context, String tag) => switch (DrinkSettings.byTag(tag)) {
  final d? => drinkLabel(context, d),
  _ => context.l10n.drink_own,
};

IconData drinkIcon(DrinkChoice d) => switch (d.kind) {
  DrinkKind.coffee || DrinkKind.espresso => LucideIcons.coffee,
  DrinkKind.tea || DrinkKind.mate => LucideIcons.leaf,
  DrinkKind.energy => LucideIcons.zap,
  DrinkKind.cola => LucideIcons.cupSoda,
  DrinkKind.beer => LucideIcons.beer,
  DrinkKind.wine => LucideIcons.wine,
  null => d.caffeine ? LucideIcons.cupSoda : LucideIcons.martini,
  _ => LucideIcons.martini,
};

String drinkAmountText(BuildContext context, bool caffeine, double value) =>
    caffeine ? '${value.round()} mg' : context.l10n.drink_units(value.toStringAsFixed(1));

String drinkAmount(BuildContext context, Measurement m) => switch (isCaffeineTag(m.tag)) {
  final c? => drinkAmountText(context, c, m.value),
  null => '',
};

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

Future<void> addDrink(BuildContext context, Habit habit, DrinkChoice kind, {double? amount}) async {
  final habits = context.read<HabitsController>();
  final m = Measurement(
    id: Measurement.newId(),
    at: DateTime.now(),
    value: amount ?? kind.amount,
    tag: kind.tag,
  );
  await Measurements.save(MeasureType.drink, m);
  await _syncDrinkDay(habits, habit, m.at);
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        context.l10n.drink_added('${drinkLabel(context, kind)} · ${drinkAmountText(context, kind.caffeine, m.value)}'),
      ),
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

/// Asks for an amount: mg caffeine or standard drinks.
Future<double?> askDrinkAmount(BuildContext context, {required bool caffeine, required double initial, String? title}) {
  final l = context.l10n;
  final controller = TextEditingController(
    text: caffeine ? '${initial.round()}' : initial.toStringAsFixed(1),
  );
  return showDialog<double>(
    context: context,
    builder: (context) {
      void done() {
        final v = double.tryParse(controller.text.replaceAll(',', '.').trim());
        if (v != null && v >= 0 && v < 2000) Navigator.of(context).pop(v);
      }

      return AlertDialog(
        title: Text(title ?? l.drink_amount),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: caffeine ? 'mg' : l.drink_unit),
          onSubmitted: (_) => done(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.cancel)),
          FilledButton(onPressed: done, child: Text(l.save)),
        ],
      );
    },
  );
}

class _DrinkButtons extends StatelessWidget {
  const _DrinkButtons({required this.habit, required this.drinks});

  final Habit habit;
  final List<DrinkChoice> drinks;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final d in drinks)
        GestureDetector(
          // A long press logs a different amount, e.g. a large mug.
          onLongPress: () async {
            final amount = await askDrinkAmount(context, caffeine: d.caffeine, initial: d.amount, title: drinkLabel(context, d));
            if (amount != null && context.mounted) await addDrink(context, habit, d, amount: amount);
          },
          child: ActionChip(
            avatar: Icon(drinkIcon(d), size: 16, color: habit.color),
            label: Text(drinkLabel(context, d)),
            onPressed: () => addDrink(context, habit, d),
          ),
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
              ValueListenableBuilder(
                valueListenable: DrinkSettings.revision,
                builder: (context, _, _) => _DrinkButtons(habit: habit, drinks: DrinkSettings.card()),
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
                subtitle: l.drink_long_press,
                child: ValueListenableBuilder(
                  valueListenable: DrinkSettings.revision,
                  builder: (context, _, _) => _DrinkButtons(habit: habit, drinks: DrinkSettings.all()),
                ),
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
                        if (isCaffeineTag(m.tag) case final caffeinated?)
                          _EntryRow(
                            color: caffeinated ? color : const Color(0xFFBF5AF2),
                            title:
                                '${drinkLabelOfTag(context, m.tag)} · ${drinkAmount(context, m)}',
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

/// Your drinks: how much caffeine or alcohol each holds, your own drinks
/// and which sit on the card.
class DrinkSettingsPage extends StatelessWidget {
  const DrinkSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.drink_settings)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editOwn(context, null),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.drink_add_own),
      ),
      body: ValueListenableBuilder(
        valueListenable: DrinkSettings.revision,
        builder: (context, _, _) {
          final all = DrinkSettings.all();
          final card = DrinkSettings.onCard.toSet();
          Widget row(DrinkChoice d) => ListTile(
            leading: Icon(drinkIcon(d)),
            title: Text(drinkLabel(context, d)),
            subtitle: Text(
              d.custom != null ? '${drinkAmountText(context, d.caffeine, d.amount)} · ${l.drink_own}' : drinkAmountText(context, d.caffeine, d.amount),
            ),
            onTap: () => d.custom != null ? _editOwn(context, d.custom) : _editAmount(context, d),
            trailing: Tooltip(
              message: l.drink_on_card,
              child: Checkbox(
                value: card.contains(d.tag),
                onChanged: (on) => DrinkSettings.setOnCard(d.tag, on == true),
              ),
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(l.drink_settings_help, style: TextStyle(fontSize: 13, color: muted)),
              ),
              TrackerSection(
                title: l.drink_caffeinated,
                child: Column(children: [for (final d in all.where((d) => d.caffeine)) row(d)]),
              ),
              TrackerSection(
                title: l.drink_alcoholic,
                child: Column(children: [for (final d in all.where((d) => !d.caffeine)) row(d)]),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editAmount(BuildContext context, DrinkChoice d) async {
    final amount = await askDrinkAmount(context, caffeine: d.caffeine, initial: d.amount, title: drinkLabel(context, d));
    if (amount != null && d.kind != null) await DrinkSettings.setAmount(d.kind!, amount);
  }

  Future<void> _editOwn(BuildContext context, CustomDrink? drink) async {
    final result = await showDialog<Object>(context: context, builder: (_) => _OwnDrinkDialog(drink: drink));
    if (result is CustomDrink) await DrinkSettings.saveCustom(result);
    if (result == false && drink != null) await DrinkSettings.removeCustom(drink.id);
  }
}

/// Name, caffeine or alcohol, and the amount of a drink of your own. Pops
/// the drink, or false to delete it.
class _OwnDrinkDialog extends StatefulWidget {
  const _OwnDrinkDialog({this.drink});

  final CustomDrink? drink;

  @override
  State<_OwnDrinkDialog> createState() => _OwnDrinkDialogState();
}

class _OwnDrinkDialogState extends State<_OwnDrinkDialog> {
  late final _name = TextEditingController(text: widget.drink?.name ?? '');
  late bool _caffeine = widget.drink?.caffeine ?? true;
  late final _amount = TextEditingController(
    text: widget.drink == null
        ? '80'
        : widget.drink!.caffeine
        ? '${widget.drink!.amount.round()}'
        : widget.drink!.amount.toStringAsFixed(1),
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final amount = double.tryParse(_amount.text.replaceAll(',', '.').trim());
    if (name.isEmpty || amount == null || amount < 0 || amount >= 2000) return;
    final old = widget.drink;
    Navigator.of(context).pop(
      old?.copyWith(name: name, caffeine: _caffeine, amount: amount) ??
          CustomDrink(id: Measurement.newId(), name: name, caffeine: _caffeine, amount: amount),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(widget.drink == null ? l.drink_add_own : l.drink_edit_own),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: widget.drink == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: l.drink_name, hintText: l.drink_name_hint),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(l.drink_kind_caffeine), icon: const Icon(LucideIcons.coffee)),
              ButtonSegment(value: false, label: Text(l.drink_kind_alcohol), icon: const Icon(LucideIcons.wine)),
            ],
            selected: {_caffeine},
            onSelectionChanged: (v) => setState(() {
              _caffeine = v.first;
              _amount.text = _caffeine ? '80' : '1.0';
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _caffeine ? l.drink_caffeine_per : l.drink_alcohol_per,
              suffixText: _caffeine ? 'mg' : l.drink_unit,
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        if (widget.drink != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.delete, style: const TextStyle(color: Color(0xFFFF453A))),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.cancel)),
        FilledButton(onPressed: _save, child: Text(l.save)),
      ],
    );
  }
}
