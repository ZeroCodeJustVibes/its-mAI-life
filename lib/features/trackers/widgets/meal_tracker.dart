// its mAI life: the meal tracker: what you ate, roughly, and exactly when.
// A tap on a dish logs it now; the pencil builds a meal of several foods at
// a time that can be changed later. The page shows how late you ate each
// day and when the carbohydrates were.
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
import 'package:its_mai_life/features/trackers/data/meals.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_day.dart';
import 'package:its_mai_life/features/trackers/widgets/day_time.dart';

const _carbColor = Color(0xFFFFCC00);

/// The tracker's day count: how many meals the day has.
Future<void> syncMealDay(HabitsController habits, Habit habit, DateTime at) async {
  final day = at.atMidnight;
  await habits.setProgress(habit.id, day, mealsOn(day).length.toDouble());
}

/// Logs [food] (a dish) as a meal now.
Future<void> eatNow(BuildContext context, Habit habit, Food food) async {
  final habits = context.read<HabitsController>();
  final m = newMeal([food.name], DateTime.now());
  await Measurements.save(MeasureType.meal, m);
  await syncMealDay(habits, habit, m.at);
}

/// Logs a meal, or changes or removes [initial], with a sheet: its foods,
/// when (day and time), a note.
Future<void> logMeal(BuildContext context, Habit habit, {Measurement? initial, DateTime? day}) async {
  final habits = context.read<HabitsController>();
  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MealSheet(color: habit.color, initial: initial, day: day),
  );
  if (result == null) return;
  if (result == _delete && initial != null) {
    await Measurements.remove(MeasureType.meal, initial.id);
    await syncMealDay(habits, habit, initial.at);
    return;
  }
  if (result is! Measurement) return;
  await Measurements.save(MeasureType.meal, result);
  await syncMealDay(habits, habit, result.at);
  if (initial != null && initial.at.atMidnight != result.at.atMidnight) {
    await syncMealDay(habits, habit, initial.at);
  }
}

const _delete = 'delete';

class _MealSheet extends StatefulWidget {
  const _MealSheet({required this.color, this.initial, this.day});

  final Color color;
  final Measurement? initial;
  final DateTime? day;

  @override
  State<_MealSheet> createState() => _MealSheetState();
}

class _MealSheetState extends State<_MealSheet> {
  late final Set<String> _picked = {...?(widget.initial == null ? null : mealFoods(widget.initial!))};
  late DateTime _at = widget.initial?.at ?? atOnDay(widget.day);
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  final _new = TextEditingController();
  bool _newCarbs = false;

  @override
  void dispose() {
    _note.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _addNew() async {
    final name = FoodList.clean(_new.text);
    if (name.isEmpty) return;
    final list = FoodList.all();
    if (!list.any((f) => f.name == name)) await FoodList.save([...list, Food(name, carbs: _newCarbs)]);
    setState(() {
      _picked.add(name);
      _new.clear();
      _newCarbs = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final foods = FoodList.all();
    // Foods of the meal no longer in the list still show, to be kept or dropped.
    final names = [...foods.map((f) => f.name), ..._picked.where((p) => !foods.any((f) => f.name == p))];
    final carbs = {for (final f in foods) f.name: f.carbs};
    final locale = Localizations.localeOf(context).toString();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.initial == null ? l.meal_add : l.meal_edit,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (names.isEmpty) Text(l.meal_no_foods, style: TextStyle(fontSize: 13, color: context.tokens.muted)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final n in names)
                  FilterChip(
                    key: ValueKey('meal-food-$n'),
                    avatar: carbs[n] == true ? const Icon(LucideIcons.wheat, size: 14, color: _carbColor) : null,
                    label: Text(n),
                    selected: _picked.contains(n),
                    onSelected: (on) => setState(() => on ? _picked.add(n) : _picked.remove(n)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('meal-new-food'),
                    controller: _new,
                    maxLength: 30,
                    onSubmitted: (_) => _addNew(),
                    decoration: InputDecoration(
                      labelText: l.meal_new_food,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('meal-new-food-add'),
                  tooltip: l.meal_new_food,
                  onPressed: _addNew,
                  icon: const Icon(LucideIcons.plus),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(l.meal_carbs_new),
              value: _newCarbs,
              onChanged: (v) => setState(() => _newCarbs = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.clock),
              title: Text(l.meal_when),
              trailing: Text(
                '${DateFormat.MMMEd(locale).format(_at)} · ${formatTime(context, _at)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _at,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (d == null || !context.mounted) return;
                final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
                if (t == null) return;
                setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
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
            const SizedBox(height: 4),
            FilledButton(
              key: const ValueKey('meal-save'),
              style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(48)),
              onPressed: _picked.isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      newMeal([..._picked], _at, id: widget.initial?.id, note: _note.text.trim()),
                    ),
              child: Text(l.save),
            ),
            if (widget.initial != null)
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

/// "12:30 Pasta, vegetables, meat".
String mealText(BuildContext context, Measurement m) =>
    '${formatTime(context, m.at)} ${mealFoods(m).join(', ')}${m.note.isEmpty ? '' : ' · ${m.note}'}';

class MealCard extends StatelessWidget {
  const MealCard({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<int>(
      valueListenable: Measurements.revision,
      builder: (context, _, _) {
        final today = AppClock.today();
        final meals = mealsOn(today);
        final dishes = FoodList.all().where((f) => f.dish).toList();
        final times = mealTimes(today);
        final muted = context.tokens.muted;
        return SpecialCard(
          habit: habit,
          icon: LucideIcons.utensils,
          title: habit.name,
          subtitle: meals.isEmpty
              ? l.meal_none_today
              : [
                  l.meal_today(meals.length, formatTime(context, times.last!)),
                  if (times.lastCarbs != null) l.meal_carbs_at(formatTime(context, times.lastCarbs!)),
                ].join(' · '),
          onOpen: () => AppNavigator.push(MealPage(habitId: habit.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (meals.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in meals)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => logMeal(context, habit, initial: m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: (mealHasCarbs(m) ? _carbColor : habit.color).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            mealText(context, m),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (dishes.isEmpty && meals.isEmpty) Text(l.meal_hint, style: TextStyle(fontSize: 13, color: muted)),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final f in dishes)
                    ActionChip(
                      key: ValueKey('meal-eat-${f.name}'),
                      avatar: Icon(LucideIcons.plus, size: 14, color: habit.color),
                      label: Text(f.name),
                      onPressed: () => eatNow(context, habit, f),
                    ),
                  ActionChip(
                    key: const ValueKey('meal-log'),
                    avatar: const Icon(LucideIcons.pencil, size: 14),
                    label: Text(l.meal_add_short),
                    onPressed: () => logMeal(context, habit),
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

class MealPage extends StatefulWidget {
  const MealPage({super.key, required this.habitId});

  final String habitId;

  @override
  State<MealPage> createState() => _MealPageState();
}

class _MealPageState extends State<MealPage> {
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
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final shown = Measurements.of(MeasureType.meal).where((m) => !m.at.atMidnight.isBefore(first)).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
        double hours(DateTime t) => t.hour + t.minute / 60;
        final last = List<double?>.filled(_range.days, null);
        final lastCarbs = List<double?>.filled(_range.days, null);
        final count = List<double?>.filled(_range.days, null);
        for (final m in shown) {
          final i = m.at.atMidnight.difference(first).inDays;
          if (i < 0 || i >= _range.days) continue;
          final h = hours(m.at);
          if (last[i] == null || h > last[i]!) last[i] = h;
          if (mealHasCarbs(m) && (lastCarbs[i] == null || h > lastCarbs[i]!)) lastCarbs[i] = h;
          count[i] = (count[i] ?? 0) + 1;
        }
        final days = count.whereType<double>().length;
        final lasts = last.whereType<double>().toList();
        final avgLast = lasts.isEmpty ? null : lasts.reduce((a, b) => a + b) / lasts.length;
        final carbShare = shown.isEmpty ? null : shown.where(mealHasCarbs).length / shown.length;
        String clock(double h) =>
            formatTime(context, DateTime(2000, 1, 1, h.floor(), ((h - h.floor()) * 60).round().clamp(0, 59)));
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
                key: const ValueKey('meal-settings'),
                tooltip: l.meal_settings,
                icon: const Icon(LucideIcons.settings2),
                onPressed: () => AppNavigator.push(const MealSettingsPage()),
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
            onPressed: () => logMeal(context, habit),
            icon: const Icon(LucideIcons.plus),
            label: Text(l.meal_add_short),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(
                    value: days == 0 ? '–' : (shown.length / days).toStringAsFixed(1),
                    label: l.meal_per_day,
                    color: color,
                    strong: true,
                  ),
                  TrackerStat(value: avgLast == null ? '–' : clock(avgLast), label: l.meal_avg_last, color: color),
                  TrackerStat(
                    value: carbShare == null ? '–' : '${(carbShare * 100).round()} %',
                    label: l.meal_carb_share,
                    color: color,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: TrackerRangePicker(value: _range, onChanged: (r) => setState(() => _range = r)),
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.meal_last_chart,
                subtitle: l.meal_last_chart_sub,
                child: lasts.isEmpty
                    ? Text(l.meal_none_today, style: TextStyle(fontSize: 13, color: muted))
                    : LineSeriesChart(
                        values: last,
                        secondary: lastCarbs,
                        firstDay: first,
                        color: color,
                        guides: [if (avgLast != null) (value: avgLast, label: clock(avgLast), color: muted)],
                        height: 150,
                      ),
              ),
              TrackerSection(
                title: l.meal_history,
                child: byDay.isEmpty
                    ? Text(l.meal_none_today, style: TextStyle(fontSize: 13, color: muted))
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
                                leading: Icon(
                                  mealHasCarbs(m) ? LucideIcons.wheat : LucideIcons.utensils,
                                  size: 18,
                                  color: mealHasCarbs(m) ? _carbColor : muted,
                                ),
                                title: Text(mealText(context, m)),
                                onTap: () => logMeal(context, habit, initial: m),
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

class _FoodDialog extends StatefulWidget {
  const _FoodDialog({this.initial});

  final Food? initial;

  @override
  State<_FoodDialog> createState() => _FoodDialogState();
}

class _FoodDialogState extends State<_FoodDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late bool _carbs = widget.initial?.carbs ?? false;
  late bool _dish = widget.initial?.dish ?? false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(widget.initial == null ? l.meal_food_new : widget.initial!.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('food-dialog-name'),
            controller: _name,
            autofocus: widget.initial == null,
            maxLength: 30,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l.meal_food_name),
          ),
          SwitchListTile(
            key: const ValueKey('food-dialog-carbs'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.meal_food_carbs),
            value: _carbs,
            onChanged: (v) => setState(() => _carbs = v),
          ),
          SwitchListTile(
            key: const ValueKey('food-dialog-dish'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.meal_food_dish),
            subtitle: Text(l.meal_food_dish_sub),
            value: _dish,
            onChanged: (v) => setState(() => _dish = v),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          key: const ValueKey('food-dialog-save'),
          onPressed: FoodList.clean(_name.text).isEmpty
              ? null
              : () => Navigator.pop(context, Food(FoodList.clean(_name.text), carbs: _carbs, dish: _dish)),
          child: Text(l.save),
        ),
      ],
    );
  }
}

/// Your dishes and ingredients, set up once: dishes then log with one tap
/// on the card, ingredients build a meal.
class MealSettingsPage extends StatelessWidget {
  const MealSettingsPage({super.key});

  Future<void> _edit(BuildContext context, Food? food) async {
    final list = FoodList.all();
    final next = await showDialog<Food>(
      context: context,
      builder: (_) => _FoodDialog(initial: food),
    );
    if (next == null) return;
    final i = food == null ? -1 : list.indexWhere((f) => f.name == food.name);
    if (i >= 0) {
      list[i] = next;
    } else if (!list.any((f) => f.name == next.name)) {
      list.add(next);
    }
    await FoodList.save(list);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.meal_settings)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('food-new'),
        onPressed: () => _edit(context, null),
        icon: const Icon(LucideIcons.plus),
        label: Text(l.meal_food_new),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: Measurements.revision,
        builder: (context, _, _) {
          final foods = FoodList.all();
          Widget group(String title, List<Food> list) => TrackerSection(
            title: title,
            child: list.isEmpty
                ? Text(l.meal_hint, style: TextStyle(fontSize: 13, color: muted))
                : Column(
                    children: [
                      for (final f in list)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            f.carbs ? LucideIcons.wheat : LucideIcons.utensils,
                            color: f.carbs ? _carbColor : null,
                          ),
                          title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: f.carbs ? Text(l.meal_food_carbs) : null,
                          onTap: () => _edit(context, f),
                          trailing: IconButton(
                            tooltip: l.delete,
                            icon: const Icon(LucideIcons.trash2, size: 18),
                            onPressed: () => FoodList.save([...foods.where((x) => x.name != f.name)]),
                          ),
                        ),
                    ],
                  ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(l.meal_settings_help, style: TextStyle(fontSize: 13, color: muted)),
              ),
              group(l.meal_dishes, [...foods.where((f) => f.dish)]),
              group(l.meal_ingredients, [...foods.where((f) => !f.dish)]),
            ],
          );
        },
      ),
    );
  }
}
