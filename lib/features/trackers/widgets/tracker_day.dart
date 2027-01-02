// its mAI life: one day of a smart tracker made of entries (drinks, doses,
// symptoms, meals): the day's entries to change or delete, and more to add at
// a time of that day. The habit calendar and the tracker pages both open it,
// so a day logged late lands in the tracker's entries and its day count alike.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/drinks.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/allergy_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/day_time.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';
import 'package:its_mai_life/features/trackers/widgets/meal_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/medication_tracker.dart';

/// Smart trackers whose days are made of entries.
const entryTrackers = {'caffeine', 'alcohol', 'medication', 'symptoms', 'meals', 'allergy'};

bool isEntryTracker(Habit h) => entryTrackers.contains(h.special);

MeasureType _typeOf(Habit h) => switch (h.special) {
  'caffeine' || 'alcohol' => MeasureType.drink,
  'medication' => MeasureType.medication,
  'symptoms' => MeasureType.symptom,
  'allergy' => MeasureType.allergy,
  _ => MeasureType.meal,
};

/// The tracker's entries of [day], oldest first.
List<Measurement> trackerEntries(Habit h, DateTime day) {
  final caffeine = trackerIsCaffeine(h);
  return [
    for (final m in Measurements.of(_typeOf(h)))
      if (m.at.atMidnight == day.atMidnight)
        if (_typeOf(h) != MeasureType.drink || isCaffeineTag(m.tag) == caffeine) m,
  ]..sort((a, b) => a.at.compareTo(b.at));
}

/// Asks for a past day, then opens it.
Future<void> logLate(BuildContext context, Habit habit) async {
  final day = await pickLogDay(context);
  if (day != null && context.mounted) await showTrackerDay(context, habit, day);
}

/// The day's entries of [habit], to add to, change or delete.
Future<void> showTrackerDay(BuildContext context, Habit habit, DateTime day) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _TrackerDaySheet(habitId: habit.id, day: day.atMidnight),
);

class _TrackerDaySheet extends StatelessWidget {
  const _TrackerDaySheet({required this.habitId, required this.day});

  final String habitId;
  final DateTime day;

  String _text(BuildContext context, Habit h, Measurement m) => switch (h.special) {
    'caffeine' || 'alcohol' =>
      '${formatTime(context, m.at)} ${drinkLabelOfTag(context, m.tag)} · ${drinkAmountText(context, trackerIsCaffeine(h), m.value)}',
    'medication' => intakeText(context, m),
    'meals' => mealText(context, m),
    'allergy' => reactionText(context, m),
    _ => '${formatTime(context, m.at)} ${m.tag} · ${m.value.round()}/10',
  };

  Future<void> _edit(BuildContext context, Habit h, Measurement m) => switch (h.special) {
    'medication' => logMedication(context, h, initial: m),
    'meals' => logMeal(context, h, initial: m),
    'allergy' => logReaction(context, h, initial: m),
    'symptoms' => logSymptom(context, h, initial: m),
    _ => _drinkAt(context, h, drink: DrinkSettings.byTag(m.tag), initial: m),
  };

  Future<void> _add(BuildContext context, Habit h) => switch (h.special) {
    'medication' => logMedication(context, h, day: day),
    'meals' => logMeal(context, h, day: day),
    'allergy' => logReaction(context, h, day: day),
    'symptoms' => logSymptom(context, h, day: day),
    _ => Future.value(),
  };

  /// A drink at a time of the day (or [initial]'s drink at a new time).
  Future<void> _drinkAt(BuildContext context, Habit h, {DrinkChoice? drink, Measurement? initial}) async {
    final habits = context.read<HabitsController>();
    final start = initial?.at ?? atOnDay(day);
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (t == null || !context.mounted) return;
    final m = Measurement(
      id: initial?.id ?? Measurement.newId(),
      at: DateTime(day.year, day.month, day.day, t.hour, t.minute),
      value: initial?.value ?? drink?.amount ?? 1,
      tag: initial?.tag ?? drink?.tag ?? '',
      note: initial?.note ?? '',
    );
    await Measurements.save(MeasureType.drink, m);
    await syncDrinkDay(habits, day);
  }

  Future<void> _remove(BuildContext context, Habit h, Measurement m) async {
    final habits = context.read<HabitsController>();
    await Measurements.remove(_typeOf(h), m.id);
    switch (h.special) {
      case 'caffeine' || 'alcohol':
        await syncDrinkDay(habits, day);
      case 'medication':
        await syncMedicationDay(habits, h, day);
      case 'meals':
        await syncMealDay(habits, h, day);
      case 'allergy':
        await syncAllergyDay(habits, h, day);
      default:
        await syncSymptomDay(habits, h, day);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final habit = context.watch<HabitsController>().byId(habitId);
    if (habit == null) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context).toString();
    final drinks = [
      for (final d in DrinkSettings.all())
        if (d.caffeine == trackerIsCaffeine(habit)) d,
    ];
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final entries = trackerEntries(habit, day);
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${habit.name} · ${DateFormat.MMMEd(locale).format(day)}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (entries.isEmpty) Text(l.day_entries_none, style: TextStyle(fontSize: 13, color: muted)),
                for (final m in entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_text(context, habit, m)),
                    onTap: () => _edit(context, habit, m),
                    trailing: IconButton(
                      tooltip: l.delete,
                      icon: const Icon(LucideIcons.trash2, size: 16),
                      onPressed: () => _remove(context, habit, m),
                    ),
                  ),
                const SizedBox(height: 8),
                if (_typeOf(habit) == MeasureType.drink)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final d in drinks)
                        ActionChip(
                          key: ValueKey('day-drink-${d.tag}'),
                          avatar: Icon(LucideIcons.plus, size: 14, color: habit.color),
                          label: Text(drinkLabel(context, d)),
                          onPressed: () => _drinkAt(context, habit, drink: d),
                        ),
                    ],
                  )
                else
                  FilledButton.icon(
                    key: const ValueKey('day-add'),
                    style: FilledButton.styleFrom(backgroundColor: habit.color),
                    onPressed: () => _add(context, habit),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: Text(l.day_entries_add),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Once: drink days that only the calendar held (a number without entries)
/// become entries, so the tracker pages show them too.
Future<void> adoptCalendarDrinks(HabitsController habits) async {
  const flag = 'lifeDrinksAdopted';
  if (LocalStore.setting<bool>(flag, false)) return;
  final all = Measurements.of(MeasureType.drink);
  for (final h in habits.habits) {
    if (h.special != 'caffeine' && h.special != 'alcohol') continue;
    final caffeine = trackerIsCaffeine(h);
    for (final e in h.completions.entries) {
      final day = parseDayKey(e.key);
      final logged = all
          .where((m) => m.at.atMidnight == day && isCaffeineTag(m.tag) == caffeine)
          .fold(0.0, (a, m) => a + m.value);
      final gap = (h.amountOn(day) ?? 0) - logged;
      if (gap <= 0.01) continue;
      await Measurements.save(
        MeasureType.drink,
        Measurement(
          id: Measurement.newId(),
          at: day.add(const Duration(hours: 12)),
          value: gap,
          tag: caffeine ? DrinkKind.coffee.name : DrinkKind.beer.name,
        ),
      );
    }
  }
  await LocalStore.writeSetting(flag, true);
}
