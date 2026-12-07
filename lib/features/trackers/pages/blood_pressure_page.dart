// its mAI life: the blood pressure tracker's page: systolic and diastolic
// per day, the pulse, averages, the categories and every reading.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

class BloodPressurePage extends StatefulWidget {
  const BloodPressurePage({super.key, required this.habitId});

  final String habitId;

  @override
  State<BloodPressurePage> createState() => _BloodPressurePageState();
}

class _BloodPressurePageState extends State<BloodPressurePage> {
  TrackerRange _range = TrackerRange.month;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>();
    final habit = habits.byId(widget.habitId);
    if (habit == null) return const Scaffold();
    final color = habit.color;
    return ValueListenableBuilder<int>(
      valueListenable: BloodPressure.revision,
      builder: (context, _, _) {
        final all = BloodPressure.all();
        final today = AppClock.today();
        final first = today.addDays(-(_range.days - 1));
        final byDay = List.generate(_range.days, (_) => <BpReading>[]);
        for (final r in all) {
          final i = r.at.atMidnight.difference(first).inDays;
          if (i >= 0 && i < _range.days) byDay[i].add(r);
        }
        final days = [for (final list in byDay) BpSummary.of(list)];
        final selected = _selected != null && _selected! < days.length
            ? _selected
            : null;
        final focus = selected == null ? null : days[selected];
        final week = BpSummary.of(
          all.where((r) => today.difference(r.at.atMidnight).inDays < 7),
        );
        final month = BpSummary.of(
          all.where((r) => today.difference(r.at.atMidnight).inDays < 30),
        );
        final locale = Localizations.localeOf(context).toString();
        final dayFormat = DateFormat.MMMEd(locale);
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
            onPressed: () async {
              final r = await showBpEntrySheet(context, color: color);
              if (r != null) await saveBpReading(habits, habit, r);
            },
            icon: const Icon(LucideIcons.plus),
            label: Text(l.bp_add_short),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              TrackerStats(
                children: [
                  TrackerStat(
                    value: all.isEmpty
                        ? '–'
                        : '${all.last.systolic}/${all.last.diastolic}',
                    label: l.bp_latest,
                    color: color,
                    strong: true,
                  ),
                  TrackerStat(
                    value: week == null
                        ? '–'
                        : '${week.systolic}/${week.diastolic}',
                    label: l.bp_avg_7,
                    color: color,
                  ),
                  TrackerStat(
                    value: month == null
                        ? '–'
                        : '${month.systolic}/${month.diastolic}',
                    label: l.bp_avg_30,
                    color: color,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: TrackerRangePicker(
                  value: _range,
                  onChanged: (r) => setState(() {
                    _range = r;
                    _selected = null;
                  }),
                ),
              ),
              const SizedBox(height: 12),
              TrackerSection(
                title: l.bp_chart_title,
                subtitle: focus == null
                    ? l.bp_chart_sub
                    : '${dayFormat.format(first.addDays(selected!))}: '
                          '${focus.systolic}/${focus.diastolic} mmHg'
                          '${focus.pulse == null ? '' : ' · ${focus.pulse} bpm'}',
                child: days.every((d) => d == null)
                    ? _Empty(text: l.bp_none)
                    : RangeBarChart(
                        points: [
                          for (final d in days)
                            d == null
                                ? null
                                : (
                                    low: d.diastolic.toDouble(),
                                    high: d.systolic.toDouble(),
                                    mid: null,
                                  ),
                        ],
                        firstDay: first,
                        color: color,
                        lowColor: Color.lerp(color, Colors.white, 0.45),
                        selected: selected,
                        onSelect: (i) => setState(
                          () => _selected = i == _selected ? null : i,
                        ),
                        guides: [
                          (
                            value: 140,
                            label: '140',
                            color: bpCategoryColor(BpCategory.grade1),
                          ),
                          (
                            value: 90,
                            label: '90',
                            color: bpCategoryColor(BpCategory.grade1),
                          ),
                        ],
                      ),
              ),
              if (days.any((d) => d?.pulse != null))
                TrackerSection(
                  title: l.bp_pulse_title,
                  child: LineSeriesChart(
                    values: [for (final d in days) d?.pulse?.toDouble()],
                    firstDay: first,
                    color: color,
                    selected: selected,
                    onSelect: (i) =>
                        setState(() => _selected = i == _selected ? null : i),
                    height: 130,
                  ),
                ),
              TrackerSection(
                title: l.bp_categories,
                subtitle: l.bp_categories_sub,
                child: Column(
                  children: [
                    for (final c in BpCategory.values)
                      _CategoryRow(category: c, readings: all),
                  ],
                ),
              ),
              if (all.isNotEmpty)
                TrackerSection(
                  title: l.bp_readings,
                  child: Column(
                    children: [
                      for (final r in all.reversed.take(60))
                        _ReadingTile(
                          reading: r,
                          onEdit: () async {
                            final edited = await showBpEntrySheet(
                              context,
                              color: color,
                              initial: r,
                            );
                            if (edited == null) return;
                            await saveBpReading(habits, habit, edited);
                            if (edited.at.atMidnight != r.at.atMidnight) {
                              await syncBpDay(habits, habit, r.at);
                            }
                          },
                          onDelete: () async {
                            await BloodPressure.remove(r.id);
                            await syncBpDay(habits, habit, r.at);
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

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 80,
    child: Center(
      child: Text(text, style: TextStyle(color: context.tokens.muted)),
    ),
  );
}

String _range(BpCategory c) => switch (c) {
  BpCategory.optimal => '< 120 / < 80',
  BpCategory.normal => '120–129 / 80–84',
  BpCategory.highNormal => '130–139 / 85–89',
  BpCategory.grade1 => '140–159 / 90–99',
  BpCategory.grade2 => '160–179 / 100–109',
  BpCategory.grade3 => '≥ 180 / ≥ 110',
};

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.readings});

  final BpCategory category;
  final List<BpReading> readings;

  @override
  Widget build(BuildContext context) {
    final count = readings.where((r) => r.category == category).length;
    final share = readings.isEmpty ? 0.0 : count / readings.length;
    final color = bpCategoryColor(category);
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Text(
              bpCategoryLabel(context, category),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 5,
            child: Text(
              _range(category),
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
          SizedBox(
            width: 54,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 6,
                color: color,
                backgroundColor: color.withValues(alpha: 0.14),
              ),
            ),
          ),
          SizedBox(
            width: 30,
            child: Text(
              '$count',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadingTile extends StatelessWidget {
  const _ReadingTile({
    required this.reading,
    required this.onEdit,
    required this.onDelete,
  });

  final BpReading reading;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final muted = context.tokens.muted;
    final r = reading;
    final when =
        '${DateFormat.MMMEd(locale).format(r.at)}, ${formatTime(context, r.at)}';
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 34,
              decoration: BoxDecoration(
                color: bpCategoryColor(r.category),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.systolic}/${r.diastolic} mmHg'
                    '${r.pulse == null ? '' : '  ·  ${r.pulse} bpm'}',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    r.note.isEmpty ? when : '$when · ${r.note}',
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
