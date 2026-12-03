// its mAI life: a weekly chart for yes/no and quit habits.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';

/// One week of a yes/no or quit habit.
typedef WeekBar = ({DateTime start, int value, int target});

/// The last [weeks] weeks, oldest first: days done against the days that
/// were due, or slips against the allowance for a quit habit.
List<WeekBar> binaryWeeks(Habit habit, {int weeks = 12}) {
  final today = AppClock.today();
  final thisWeek = today.startOfWeek(Habit.weekStart);
  final negative = habit.kind == HabitKind.negative;
  return [
    for (var w = weeks - 1; w >= 0; w--)
      () {
        final start = thisWeek.addDays(-7 * w);
        var value = 0;
        var due = 0;
        for (var d = 0; d < 7; d++) {
          final day = start.addDays(d);
          if (day.isAfter(today) || day.isBefore(habit.startedAt)) continue;
          if (negative) {
            if (habit.completions.containsKey(day.dayKey)) value++;
            continue;
          }
          if (habit.isCompletedOn(day)) value++;
          if (habit.isScheduledOn(day)) due++;
        }
        final target = negative
            ? (habit.goalPeriod == GoalPeriod.week ? habit.allowance : 0)
            : switch (habit.interval) {
                HabitInterval.weekly => habit.targetFrequency,
                _ => due,
              };
        return (start: start, value: value, target: target);
      }(),
  ];
}

class BinaryWeekChart extends StatelessWidget {
  const BinaryWeekChart({super.key, required this.habit});

  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final negative = habit.kind == HabitKind.negative;
    final bars = binaryWeeks(habit);
    final top = bars
        .map((b) => b.value > b.target ? b.value : b.target)
        .fold<int>(1, (a, b) => a > b ? a : b);
    final color = habit.color;
    final danger = context.tokens.danger;
    final muted = context.tokens.muted;
    final locale = Localizations.localeOf(context).toString();
    final counted = bars.where((b) => negative || b.target > 0).toList();
    final met = counted.where(
      (b) => negative ? b.value <= b.target : b.value >= b.target,
    );
    final rate = counted.isEmpty ? 0 : met.length * 100 ~/ counted.length;
    final total = bars.fold<int>(0, (a, b) => a + b.value);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              negative
                  ? l.binary_chart_slips(total, rate)
                  : l.binary_chart_done(total, rate),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 120,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final b in bars)
                    Expanded(
                      child: Tooltip(
                        message: '${DateFormat.MMMd(locale).format(b.start)}: '
                            '${b.value}${b.target > 0 ? ' / ${b.target}' : ''}',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final h = box.maxHeight;
                              final good = negative
                                  ? b.value <= b.target
                                  : b.target > 0 && b.value >= b.target;
                              final fill = negative
                                  ? (good ? context.tokens.warning : danger)
                                  : good
                                  ? color
                                  : color.withValues(alpha: 0.45);
                              return Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  if (b.target > 0)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: h * b.target / top - 1,
                                      child: Container(
                                        height: 2,
                                        color: muted.withValues(alpha: 0.6),
                                      ),
                                    ),
                                  Container(
                                    height: b.value == 0
                                        ? 3
                                        : h * b.value / top,
                                    decoration: BoxDecoration(
                                      color: b.value == 0
                                          ? muted.withValues(alpha: 0.25)
                                          : fill,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    DateFormat.MMMd(locale).format(bars.first.start),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l.this_week_short,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
              ],
            ),
            Text(
              l.binary_chart_legend,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
