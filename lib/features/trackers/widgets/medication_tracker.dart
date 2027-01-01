// its mAI life: the medication tracker: a tap logs an intake of one of your
// medications; the card shows today's against what is planned.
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
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/medications.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_day.dart';
import 'package:its_mai_life/features/trackers/widgets/day_time.dart';

/// The tracker's day count: how many intakes the day has.
Future<void> syncMedicationDay(HabitsController habits, Habit habit, DateTime at) async {
  final day = at.atMidnight;
  await habits.setProgress(habit.id, day, intakesOn(day).fold(0.0, (a, m) => a + m.value));
}

/// Logs one intake of [med] now.
Future<void> takeMedication(BuildContext context, Habit habit, Medication med) async {
  final habits = context.read<HabitsController>();
  final now = DateTime.now();
  await Measurements.save(
    MeasureType.medication,
    Measurement(id: Measurement.newId(), at: now, value: 1, tag: med.name, note: med.dose),
  );
  await syncMedicationDay(habits, habit, now);
}

/// Logs or edits an intake with a sheet: which, how much, when, a note.
Future<void> logMedication(BuildContext context, Habit habit, {Measurement? initial, DateTime? day}) async {
  final habits = context.read<HabitsController>();
  final m = await showModalBottomSheet<Measurement>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _IntakeSheet(color: habit.color, initial: initial, day: day),
  );
  if (m == null) return;
  await Measurements.save(MeasureType.medication, m);
  await syncMedicationDay(habits, habit, m.at);
  if (initial != null && initial.at.atMidnight != m.at.atMidnight) {
    await syncMedicationDay(habits, habit, initial.at);
  }
}

class _IntakeSheet extends StatefulWidget {
  const _IntakeSheet({required this.color, this.initial, this.day});

  final Color color;
  final Measurement? initial;
  final DateTime? day;

  @override
  State<_IntakeSheet> createState() => _IntakeSheetState();
}

class _IntakeSheetState extends State<_IntakeSheet> {
  late final _name = TextEditingController(text: widget.initial?.tag ?? '');
  late final _dose = TextEditingController(text: widget.initial?.note ?? '');
  late double _count = widget.initial?.value ?? 1;
  late DateTime _at = widget.initial?.at ?? atOnDay(widget.day);

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final meds = MedicationList.all();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.initial == null ? l.med_add : l.med_edit,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (meds.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in meds)
                  ChoiceChip(
                    label: Text(m.name),
                    selected: _name.text == m.name,
                    onSelected: (_) => setState(() {
                      _name.text = m.name;
                      _dose.text = m.dose;
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('med-name'),
            controller: _name,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l.med_name,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          TextField(
            controller: _dose,
            maxLength: 30,
            decoration: InputDecoration(
              labelText: l.med_dose,
              hintText: l.med_dose_hint,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          Row(
            children: [
              Text(l.med_count, style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              IconButton(
                onPressed: _count <= 0.5 ? null : () => setState(() => _count -= 0.5),
                icon: const Icon(LucideIcons.minus),
              ),
              Text(_countText(_count), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              IconButton(onPressed: () => setState(() => _count += 0.5), icon: const Icon(LucideIcons.plus)),
            ],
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
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey('med-save'),
            style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(48)),
            onPressed: _name.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    Measurement(
                      id: widget.initial?.id ?? Measurement.newId(),
                      at: _at,
                      value: _count,
                      tag: _name.text.trim(),
                      note: _dose.text.trim(),
                    ),
                  ),
            child: Text(l.save),
          ),
        ],
      ),
    );
  }
}

String _countText(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

/// "Ibuprofen 400 mg ×2 · 08:10".
String intakeText(BuildContext context, Measurement m) => [
  [m.tag, if (m.note.isNotEmpty) m.note, if (m.value != 1) '×${_countText(m.value)}'].join(' '),
  formatTime(context, m.at),
].join(' · ');

class MedicationCard extends StatelessWidget {
  const MedicationCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final today = AppClock.today();
        final todays = intakesOn(today);
        final meds = MedicationList.all();
        final planned = plannedPerDay(meds);
        final taken = todays.fold(0.0, (a, m) => a + m.value);
        final muted = context.tokens.muted;
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.pill,
          title: habit.name,
          subtitle: planned > 0
              ? l.med_today_planned(_countText(taken), planned)
              : todays.isEmpty
              ? l.med_none_today
              : l.med_today(_countText(taken)),
          progress: planned > 0 ? (taken / planned).clamp(0, 1).toDouble() : null,
          onOpen: () => AppNavigator.push(MedicationPage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (todays.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in todays)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: habit.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          intakeText(context, m),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (meds.isEmpty) Text(l.med_hint, style: TextStyle(fontSize: 13, color: muted)),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final m in meds)
                    ActionChip(
                      key: ValueKey('med-take-${m.name}'),
                      avatar: Icon(LucideIcons.plus, size: 14, color: habit.color),
                      label: Text(
                        m.perDay > 0 ? '${m.name} ${todays.where((t) => t.tag == m.name).length}/${m.perDay}' : m.name,
                      ),
                      onPressed: () => takeMedication(context, habit, m),
                    ),
                  ActionChip(
                    avatar: const Icon(LucideIcons.pencil, size: 14),
                    label: Text(l.bp_add_short),
                    onPressed: () => logMedication(context, habit),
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

class MedicationPage extends StatefulWidget {
  const MedicationPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<MedicationPage> createState() => _MedicationPageState();
}

class _MedicationPageState extends State<MedicationPage> {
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
        final meds = MedicationList.all();
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final shown = Measurements.of(MeasureType.medication).where((m) => !m.at.atMidnight.isBefore(first)).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
        final daily = List<double?>.filled(_range.days, null);
        for (final m in shown) {
          final i = m.at.atMidnight.difference(first).inDays;
          if (i >= 0 && i < daily.length) daily[i] = (daily[i] ?? 0) + m.value;
        }
        final planned = plannedPerDay(meds);
        final days = {for (final m in shown) m.at.atMidnight}.length;
        // Days that reached the plan, of the days since the first intake.
        final kept = planned <= 0 ? null : daily.where((v) => (v ?? 0) >= planned).length;
        final muted = context.tokens.muted;
        final locale = Localizations.localeOf(context).toString();
        final byDay = <DateTime, List<Measurement>>{};
        for (final m in shown) {
          (byDay[m.at.atMidnight] ??= []).add(m);
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(habit.name),
            actions: [
              IconButton(
                key: const ValueKey('med-settings'),
                tooltip: l.med_settings,
                icon: const Icon(LucideIcons.settings2),
                onPressed: () => AppNavigator.push(const MedicationSettingsPage()),
              ),
              IconButton(
                key: const ValueKey('log-late'),
                tooltip: l.log_late,
                icon: const Icon(LucideIcons.calendarPlus),
                onPressed: () => logLate(context, habit),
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
            onPressed: () => logMedication(context, habit),
            icon: const Icon(LucideIcons.plus),
            label: Text(l.bp_add_short),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(value: '$days', label: l.med_days, color: color, strong: true),
                  TrackerStat(
                    value: _countText(shown.fold(0.0, (a, m) => a + m.value)),
                    label: l.med_intakes,
                    color: color,
                  ),
                  if (kept != null) TrackerStat(value: '$kept', label: l.med_days_on_plan, color: color),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: TrackerRangePicker(value: _range, onChanged: (r) => setState(() => _range = r)),
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.med_per_day,
                child: GoalBarChart(
                  values: daily,
                  firstDay: first,
                  color: color,
                  goal: planned > 0 ? planned.toDouble() : 0,
                  goalLabel: planned > 0 ? '$planned' : '',
                  height: 150,
                ),
              ),
              TrackerSection(
                title: l.med_history,
                child: byDay.isEmpty
                    ? Text(l.med_none_today, style: TextStyle(fontSize: 13, color: muted))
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
                            for (final m in e.value)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(intakeText(context, m)),
                                onTap: () => logMedication(context, habit, initial: m),
                                trailing: IconButton(
                                  icon: const Icon(LucideIcons.trash2, size: 16),
                                  onPressed: () async {
                                    await Measurements.remove(MeasureType.medication, m.id);
                                    if (context.mounted) await syncMedicationDay(habits, habit, m.at);
                                  },
                                ),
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

class _MedDialog extends StatefulWidget {
  const _MedDialog({this.initial});

  final Medication? initial;

  @override
  State<_MedDialog> createState() => _MedDialogState();
}

class _MedDialogState extends State<_MedDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _dose = TextEditingController(text: widget.initial?.dose ?? '');
  late int _perDay = widget.initial?.perDay ?? 0;

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(widget.initial == null ? l.med_new : widget.initial!.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('med-dialog-name'),
            controller: _name,
            autofocus: widget.initial == null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.med_name),
          ),
          TextField(
            controller: _dose,
            decoration: InputDecoration(labelText: l.med_dose, hintText: l.med_dose_hint),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text(l.med_planned)),
              IconButton(
                onPressed: _perDay <= 0 ? null : () => setState(() => _perDay--),
                icon: const Icon(LucideIcons.minus),
              ),
              Text(_perDay == 0 ? l.med_as_needed : '$_perDay×', style: const TextStyle(fontWeight: FontWeight.w800)),
              IconButton(
                onPressed: _perDay >= 8 ? null : () => setState(() => _perDay++),
                icon: const Icon(LucideIcons.plus),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          key: const ValueKey('med-dialog-save'),
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, Medication(_name.text.trim(), dose: _dose.text.trim(), perDay: _perDay)),
          child: Text(l.save),
        ),
      ],
    );
  }
}

/// Your medications, set up once: each then logs a dose with one tap on
/// the card, as drinks do.
class MedicationSettingsPage extends StatelessWidget {
  const MedicationSettingsPage({super.key});

  Future<void> _edit(BuildContext context, Medication? med) async {
    final list = MedicationList.all();
    final next = await showDialog<Medication>(
      context: context,
      builder: (_) => _MedDialog(initial: med),
    );
    if (next == null) return;
    final i = med == null ? -1 : list.indexWhere((m) => m.name == med.name);
    if (i >= 0) {
      list[i] = next;
    } else {
      list.add(next);
    }
    await MedicationList.save(list);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.med_settings)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('med-new'),
        onPressed: () => _edit(context, null),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.med_new),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: Measurements.revision,
        builder: (context, _, _) {
          final meds = MedicationList.all();
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(l.med_settings_help, style: TextStyle(fontSize: 13, color: muted)),
              ),
              TrackerSection(
                title: l.med_list,
                child: meds.isEmpty
                    ? Text(l.med_hint, style: TextStyle(fontSize: 13, color: muted))
                    : Column(
                        children: [
                          for (final m in meds)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(LucideIcons.pill),
                              title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                [
                                  if (m.dose.isNotEmpty) m.dose,
                                  m.perDay > 0 ? l.med_per_day_n(m.perDay) : l.med_as_needed,
                                ].join(' · '),
                              ),
                              onTap: () => _edit(context, m),
                              trailing: IconButton(
                                tooltip: l.delete,
                                icon: const Icon(LucideIcons.trash2, size: 18),
                                onPressed: () => MedicationList.save([...meds.where((x) => x.name != m.name)]),
                              ),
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
}
