// its mAI life: the allergy tracker: reactions as allergen and symptom
// together, each with how bad it was. A tap on a recent combination logs it
// again now; the pencil picks an allergen and one or more symptoms, the
// severity, day and time. The page shows the days with reactions, what sets
// them off most and which symptoms come with what.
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
import 'package:its_mai_life/features/trackers/data/allergies.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/day_time.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart' show severityColor;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_day.dart';

bool _german(BuildContext context) => Localizations.localeOf(context).languageCode == 'de';

/// The tracker's day value: the worst reaction of the day.
Future<void> syncAllergyDay(HabitsController habits, Habit habit, DateTime at) async {
  final day = at.atMidnight;
  final same = reactionsOn(day);
  await habits.setProgress(habit.id, day, same.isEmpty ? 0 : same.map((m) => m.value).reduce(math.max));
}

/// Logs [allergen] with [symptom] now, as bad as last time.
Future<void> quickReaction(BuildContext context, Habit habit, String allergen, String symptom, double severity) async {
  final habits = context.read<HabitsController>();
  final m = newReaction(allergen, symptom, severity, DateTime.now());
  await Measurements.save(MeasureType.allergy, m);
  await syncAllergyDay(habits, habit, m.at);
}

/// Logs reactions (one per symptom picked), or changes or removes [initial].
Future<void> logReaction(BuildContext context, Habit habit, {Measurement? initial, DateTime? day}) async {
  final habits = context.read<HabitsController>();
  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReactionSheet(color: habit.color, initial: initial, day: day),
  );
  if (result == null) return;
  if (result == _delete && initial != null) {
    await Measurements.remove(MeasureType.allergy, initial.id);
    await syncAllergyDay(habits, habit, initial.at);
    return;
  }
  if (result is! List<Measurement>) return;
  for (final m in result) {
    await Measurements.save(MeasureType.allergy, m);
  }
  if (result.isNotEmpty) await syncAllergyDay(habits, habit, result.first.at);
  if (initial != null && result.isNotEmpty && initial.at.atMidnight != result.first.at.atMidnight) {
    await syncAllergyDay(habits, habit, initial.at);
  }
}

const _delete = 'delete';

class _ReactionSheet extends StatefulWidget {
  const _ReactionSheet({required this.color, this.initial, this.day});

  final Color color;
  final Measurement? initial;
  final DateTime? day;

  @override
  State<_ReactionSheet> createState() => _ReactionSheetState();
}

class _ReactionSheetState extends State<_ReactionSheet> {
  late String? _allergen = widget.initial == null ? null : reactionOf(widget.initial!).allergen;
  late final Set<String> _symptoms = {if (widget.initial != null) reactionOf(widget.initial!).symptom};
  late double _severity = widget.initial?.value ?? 4;
  late DateTime _at = widget.initial?.at ?? atOnDay(widget.day);
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  final _newAllergen = TextEditingController();
  final _newSymptom = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    _newAllergen.dispose();
    _newSymptom.dispose();
    super.dispose();
  }

  Future<void> _addTo({required bool allergen}) async {
    final c = allergen ? _newAllergen : _newSymptom;
    final name = AllergyLists.clean(c.text);
    if (name.isEmpty) return;
    final german = _german(context);
    final list = allergen ? AllergyLists.allergens(german: german) : AllergyLists.symptoms(german: german);
    if (!list.contains(name)) {
      await AllergyLists.save(
        allergens: allergen ? [...list, name] : null,
        symptoms: allergen ? null : [...list, name],
        german: german,
      );
    }
    setState(() {
      if (allergen) {
        _allergen = name;
      } else {
        _symptoms.add(name);
      }
      c.clear();
    });
  }

  Widget _newField(TextEditingController c, String label, {required bool allergen}) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: c,
          maxLength: 30,
          onSubmitted: (_) => _addTo(allergen: allergen),
          decoration: InputDecoration(
            isDense: true,
            labelText: label,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      IconButton(
        onPressed: () => _addTo(allergen: allergen),
        icon: const Icon(LucideIcons.plus),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final german = _german(context);
    final editing = widget.initial != null;
    final allergens = {...AllergyLists.allergens(german: german), ?_allergen}.toList();
    final symptoms = {...AllergyLists.symptoms(german: german), ..._symptoms}.toList();
    final color = severityColor(_severity);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              editing ? l.allergy_edit : l.allergy_add,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(l.allergy_allergen, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final a in allergens)
                  ChoiceChip(
                    key: ValueKey('allergen-$a'),
                    label: Text(a),
                    selected: _allergen == a,
                    onSelected: (_) => setState(() => _allergen = a),
                  ),
              ],
            ),
            _newField(_newAllergen, l.allergy_new_allergen, allergen: true),
            Text(editing ? l.allergy_symptom : l.allergy_symptoms, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final s in symptoms)
                  FilterChip(
                    key: ValueKey('allergy-symptom-$s'),
                    label: Text(s),
                    selected: _symptoms.contains(s),
                    onSelected: (on) => setState(() {
                      // Changing one reaction keeps one symptom.
                      if (editing) _symptoms.clear();
                      on ? _symptoms.add(s) : _symptoms.remove(s);
                    }),
                  ),
              ],
            ),
            _newField(_newSymptom, l.allergy_new_symptom, allergen: false),
            Row(
              children: [
                Text(l.allergy_severity, style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(
                  '${_severity.round()}/10',
                  style: TextStyle(fontWeight: FontWeight.w800, color: color),
                ),
              ],
            ),
            Slider(
              value: _severity,
              min: 1,
              max: 10,
              divisions: 9,
              activeColor: color,
              onChanged: (v) => setState(() => _severity = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.clock),
              title: Text(l.symptom_when),
              trailing: Text(whenText(context, _at), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () async {
                final at = await pickDayTime(context, _at);
                if (at != null) setState(() => _at = at);
              },
            ),
            TextField(
              controller: _note,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: l.meal_note,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            FilledButton(
              key: const ValueKey('allergy-save'),
              style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(48)),
              onPressed: _allergen == null || _symptoms.isEmpty
                  ? null
                  : () => Navigator.pop(context, [
                      for (final (i, s) in _symptoms.indexed)
                        newReaction(
                          _allergen!,
                          s,
                          _severity,
                          _at,
                          id: i == 0 ? widget.initial?.id : null,
                          note: _note.text.trim(),
                        ),
                    ]),
              child: Text(l.save),
            ),
            if (editing)
              TextButton.icon(
                onPressed: () => Navigator.pop(context, _delete),
                icon: const Icon(LucideIcons.trash2, size: 16),
                label: Text(l.delete),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Birch · Itchy eyes 6/10 · 09:40".
String reactionText(BuildContext context, Measurement m) {
  final r = reactionOf(m);
  return '${r.allergen} · ${r.symptom} ${m.value.round()}/10 · ${formatTime(context, m.at)}';
}

class AllergyCard extends StatelessWidget {
  const AllergyCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final today = AppClock.today();
        final todays = reactionsOn(today);
        final all = Measurements.of(MeasureType.allergy);
        final week = {
          for (final m in all)
            if (today.difference(m.at.atMidnight).inDays < 7) m.at.atMidnight,
        }.length;
        final combos = recentCombos();
        final muted = context.tokens.muted;
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.flower,
          title: habit.name,
          subtitle: todays.isEmpty ? l.allergy_none_today : l.allergy_today(todays.length),
          onOpen: () => AppNavigator.push(AllergyPage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (todays.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in todays)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => logReaction(context, habit, initial: m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: severityColor(m.value).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            reactionText(context, m),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              // One tap logs a combination again, as bad as last time.
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in combos)
                    ActionChip(
                      key: ValueKey('allergy-quick-${c.allergen}-${c.symptom}'),
                      avatar: Icon(LucideIcons.plus, size: 14, color: habit.color),
                      label: Text('${c.allergen} · ${c.symptom}'),
                      onPressed: () => quickReaction(context, habit, c.allergen, c.symptom, c.severity),
                    ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      week == 0 ? l.allergy_hint : l.allergy_week(week),
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('allergy-log'),
                    onPressed: () => logReaction(context, habit),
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

class AllergyPage extends StatefulWidget {
  const AllergyPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<AllergyPage> createState() => _AllergyPageState();
}

class _AllergyPageState extends State<AllergyPage> {
  TrackerRange _range = TrackerRange.month;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = context.watch<HabitsController>().byId(widget.habitId);
    if (habit == null) return const Scaffold();
    final color = habit.color;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final shown = Measurements.of(MeasureType.allergy).where((m) => !m.at.atMidnight.isBefore(first)).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
        final worst = List<double?>.filled(_range.days, null);
        for (final m in shown) {
          final i = m.at.atMidnight.difference(first).inDays;
          if (i >= 0 && i < worst.length) worst[i] = math.max(worst[i] ?? 0, m.value);
        }
        final days = worst.whereType<double>().length;
        final mean = shown.isEmpty ? null : shown.fold(0.0, (a, m) => a + m.value) / shown.length;
        final b = reactionBreakdown(shown);
        final muted = context.tokens.muted;
        final locale = Localizations.localeOf(context).toString();
        final byDay = <DateTime, List<Measurement>>{};
        for (final m in shown) {
          (byDay[m.at.atMidnight] ??= []).add(m);
        }
        Widget bars(Map<String, ({int n, double mean})> g) {
          final top = g.values.isEmpty ? 1 : g.values.map((v) => v.n).reduce(math.max);
          return Column(
            children: [
              for (final e in g.entries.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 130,
                        child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: e.value.n / top,
                            minHeight: 8,
                            color: severityColor(e.value.mean),
                            backgroundColor: muted.withValues(alpha: 0.15),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 70,
                        child: Text(
                          '${e.value.n}× · Ø ${e.value.mean.toStringAsFixed(1)}',
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(habit.name),
            actions: [
              IconButton(
                key: const ValueKey('log-late'),
                tooltip: l.log_late,
                icon: const Icon(LucideIcons.calendarPlus),
                onPressed: () => logLate(context, habit),
              ),
              IconButton(
                tooltip: l.allergy_settings,
                icon: const Icon(LucideIcons.settings2),
                onPressed: () => AppNavigator.push(const AllergySettingsPage()),
              ),
              IconButton(
                tooltip: l.tracker_habit_details,
                icon: const Icon(LucideIcons.calendarDays),
                onPressed: () => AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: color,
            foregroundColor: Colors.white,
            onPressed: () => logReaction(context, habit),
            icon: const Icon(LucideIcons.plus),
            label: Text(l.bp_add_short),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(value: '$days', label: l.allergy_days, color: color, strong: true),
                  TrackerStat(value: '${shown.length}', label: l.allergy_reactions, color: color),
                  TrackerStat(value: mean == null ? '–' : mean.toStringAsFixed(1), label: l.allergy_mean, color: color),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: TrackerRangePicker(value: _range, onChanged: (r) => setState(() => _range = r)),
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.allergy_worst_chart,
                child: GoalBarChart(values: worst, firstDay: first, color: color, goal: 0, goalLabel: '', height: 140),
              ),
              if (b.allergens.isNotEmpty) TrackerSection(title: l.allergy_by_allergen, child: bars(b.allergens)),
              if (b.symptoms.isNotEmpty) TrackerSection(title: l.allergy_by_symptom, child: bars(b.symptoms)),
              if (b.combos.isNotEmpty) TrackerSection(title: l.allergy_by_combo, child: bars(b.combos)),
              TrackerSection(
                title: l.allergy_history,
                child: byDay.isEmpty
                    ? Text(l.allergy_none_today, style: TextStyle(fontSize: 13, color: muted))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final e in byDay.entries) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 2),
                              child: Text(
                                DateFormat.MMMEd(locale).format(e.key),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: muted),
                              ),
                            ),
                            for (final m in e.value.reversed)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(LucideIcons.flower, size: 18, color: severityColor(m.value)),
                                title: Text(reactionText(context, m)),
                                subtitle: m.note.isEmpty ? null : Text(m.note),
                                onTap: () => logReaction(context, habit, initial: m),
                              ),
                          ],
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

/// The allergens and symptoms to pick from: add, rename by removing and
/// adding, remove. Built-in ones count as any other.
class AllergySettingsPage extends StatelessWidget {
  const AllergySettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final german = _german(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.allergy_settings)),
      body: ValueListenableBuilder<int>(
        valueListenable: Measurements.revision,
        builder: (context, _, _) {
          final allergens = AllergyLists.allergens(german: german);
          final symptoms = AllergyLists.symptoms(german: german);
          Widget group(String title, List<String> items, bool allergen) => TrackerSection(
            title: title,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in items)
                      InputChip(
                        label: Text(s),
                        onDeleted: () => AllergyLists.save(
                          allergens: allergen ? [...allergens.where((x) => x != s)] : null,
                          symptoms: allergen ? null : [...symptoms.where((x) => x != s)],
                          german: german,
                        ),
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey(allergen ? 'allergen-new' : 'allergy-symptom-new'),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: Text(allergen ? l.allergy_new_allergen : l.allergy_new_symptom),
                    onPressed: () async {
                      final c = TextEditingController();
                      final name = await showDialog<String>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(allergen ? l.allergy_new_allergen : l.allergy_new_symptom),
                          content: TextField(
                            key: const ValueKey('allergy-new-name'),
                            controller: c,
                            autofocus: true,
                            maxLength: 30,
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
                            FilledButton(
                              key: const ValueKey('allergy-new-save'),
                              onPressed: () => Navigator.pop(context, c.text),
                              child: Text(l.save),
                            ),
                          ],
                        ),
                      );
                      final n = AllergyLists.clean(name ?? '');
                      if (n.isEmpty || (allergen ? allergens : symptoms).contains(n)) return;
                      await AllergyLists.save(
                        allergens: allergen ? [...allergens, n] : null,
                        symptoms: allergen ? null : [...symptoms, n],
                        german: german,
                      );
                    },
                  ),
                ),
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(l.allergy_settings_help, style: TextStyle(fontSize: 13, color: muted)),
              ),
              group(l.allergy_allergens, allergens, true),
              group(l.allergy_symptoms, symptoms, false),
            ],
          );
        },
      ),
    );
  }
}
