// its mAI life: smart cards fed by Health Connect: steps and heart rate.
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
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Steps from Health Connect, with distance and a sync button.
class StepsCard extends StatefulWidget {
  const StepsCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<StepsCard> createState() => _StepsCardState();
}

class _StepsCardState extends State<StepsCard> {
  bool _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await HealthSteps.sync(context.read<HabitsController>());
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habit;
    final today = AppClock.today();
    final steps = habit.amountOn(today) ?? 0;
    final goal = habit.goalOn(today);
    final km = steps * 0.75 / 1000;
    final week = [
      for (var i = 1; i <= 7; i++) habit.amountOn(today.addDays(-i)) ?? 0,
    ];
    final avg = week.reduce((a, b) => a + b) / week.length;
    final activity = activityDays.on(today);
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.footprints,
      title: habit.name,
      subtitle: l.steps_card_today(
        habit.amountText(steps),
        habit.amountText(goal),
      ),
      progress: goal <= 0 ? null : (steps / goal).clamp(0, 1).toDouble(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (activity != null && !activity.isEmpty) ...[
            Row(
              children: [
                if (activity.kcal != null)
                  _HeartStat(
                    label: l.activity_active_kcal,
                    unit: 'kcal',
                    value: activity.kcal!.round(),
                    color: habit.color,
                    strong: true,
                  ),
                if (activity.meters != null) ...[
                  const SizedBox(width: 8),
                  _ActivityStat(
                    label: l.activity_distance,
                    value: (activity.meters! / 1000).toStringAsFixed(1),
                    unit: 'km',
                    color: habit.color,
                  ),
                ],
                if (activity.floors != null) ...[
                  const SizedBox(width: 8),
                  _HeartStat(
                    label: l.activity_floors,
                    unit: '',
                    value: activity.floors!.round(),
                    color: habit.color,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  l.steps_card_detail(
                    (activity?.meters != null ? activity!.meters! / 1000 : km)
                        .toStringAsFixed(1),
                    habit.amountText(avg.roundToDouble()),
                  ),
                  style: TextStyle(fontSize: 13, color: context.tokens.muted),
                ),
              ),
              TextButton.icon(
                onPressed: _syncing || !habit.healthSteps ? null : _sync,
                icon: _syncing
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 16),
                label: Text(l.steps_card_sync),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActivityStat extends StatelessWidget {
  const _ActivityStat({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$label · $unit',
              maxLines: 1,
              style: TextStyle(fontSize: 11, color: context.tokens.muted),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Resting heart rate from Health Connect: today, the last two weeks and a
/// sync button.
class HeartCard extends StatefulWidget {
  const HeartCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<HeartCard> createState() => _HeartCardState();
}

class _HeartCardState extends State<HeartCard> {
  bool _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await HealthSync.sync(context.read<HabitsController>());
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habit;
    final today = AppClock.today();
    final resting = [
      for (var i = 13; i >= 0; i--) habit.amountOn(today.addDays(-i)) ?? 0,
    ];
    final stored = HeartDays.all();
    final ranges = [
      for (var i = 13; i >= 0; i--) stored[today.addDays(-i).dayKey],
    ];
    final now = resting.last;
    final week = resting.sublist(7).where((v) => v > 0).toList();
    final avg = week.isEmpty ? 0.0 : week.reduce((a, b) => a + b) / week.length;
    final known = resting.where((v) => v > 0).toList();
    final lo = known.isEmpty ? 0.0 : known.reduce((a, b) => a < b ? a : b);
    final hi = known.isEmpty ? 0.0 : known.reduce((a, b) => a > b ? a : b);
    // The newest day with a min, mean and max, today if there is one.
    var shown = -1;
    for (var i = ranges.length - 1; i >= 0; i--) {
      if (ranges[i]?.avg != null) {
        shown = i;
        break;
      }
    }
    final day = shown < 0 ? null : ranges[shown];
    final muted = context.tokens.muted;
    final locale = Localizations.localeOf(context).toString();
    final dayLabel = shown == ranges.length - 1
        ? l.heart_today
        : shown < 0
        ? ''
        : DateFormat.MMMd(locale).format(today.addDays(shown - 13));
    return SpecialCard(
      habit: habit,
      icon: LucideIcons.heartPulse,
      title: habit.name,
      subtitle: now > 0 ? l.heart_card_today(now.round()) : l.heart_card_none,
      onOpen: () => AppNavigator.push(HeartTrackerPage(habitId: habit.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (day != null) ...[
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 4, bottom: 10),
              child: Row(
                children: [
                  _HeartStat(
                    label: l.heart_min,
                    value: day.min,
                    color: habit.color,
                  ),
                  const SizedBox(width: 8),
                  _HeartStat(
                    label: l.heart_mean,
                    value: day.avg,
                    color: habit.color,
                    strong: true,
                  ),
                  const SizedBox(width: 8),
                  _HeartStat(
                    label: l.heart_max,
                    value: day.max,
                    color: habit.color,
                  ),
                  if (day.hrv != null) ...[
                    const SizedBox(width: 8),
                    _HeartStat(
                      label: l.heart_hrv,
                      unit: 'ms',
                      value: day.hrv!.round(),
                      color: habit.color,
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Text(
                    l.heart_range_title,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const Spacer(),
                  Text(
                    dayLabel,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                height: 64,
                child: CustomPaint(
                  painter: _HeartRangePainter(
                    days: ranges,
                    color: habit.color,
                    track: muted.withValues(alpha: 0.25),
                    highlight: shown,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  week.isEmpty
                      ? l.heart_card_hint
                      : l.heart_card_week(avg.round(), lo.round(), hi.round()),
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ),
              TextButton.icon(
                onPressed: _syncing ? null : _sync,
                icon: _syncing
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 16),
                label: Text(l.steps_card_sync),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeartStat extends StatelessWidget {
  const _HeartStat({
    required this.label,
    required this.value,
    required this.color,
    this.strong = false,
    this.unit = 'bpm',
  });

  final String label;
  final String unit;
  final int? value;
  final Color color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: strong ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value == null ? '–' : '$value',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: strong ? color : null,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              unit.isEmpty ? label : '$label · $unit',
              maxLines: 1,
              style: TextStyle(fontSize: 11, color: context.tokens.muted),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Fourteen days of heart rate: a bar from the day's lowest to highest
/// beat with a dot at the mean.
class _HeartRangePainter extends CustomPainter {
  _HeartRangePainter({
    required this.days,
    required this.color,
    required this.track,
    required this.highlight,
  });

  final List<HeartDay?> days;
  final Color color;
  final Color track;
  final int highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      for (final d in days)
        if (d != null) ...[?d.min, ?d.max, ?d.avg],
    ];
    if (values.isEmpty) return;
    final lo = values.reduce((a, b) => a < b ? a : b).toDouble();
    final hi = values.reduce((a, b) => a > b ? a : b).toDouble();
    final span = (hi - lo) == 0 ? 1.0 : hi - lo;
    double y(int v) => size.height - 4 - (v - lo) / span * (size.height - 8);
    final step = size.width / days.length;
    for (var i = 0; i < days.length; i++) {
      final d = days[i];
      final x = step * i + step / 2;
      final min = d?.min;
      final max = d?.max;
      final mean = d?.avg;
      if (min == null || max == null) {
        canvas.drawCircle(
          Offset(x, size.height - 4),
          2,
          Paint()..color = track,
        );
        continue;
      }
      final strong = i == highlight;
      canvas.drawLine(
        Offset(x, y(min)),
        Offset(x, y(max)),
        Paint()
          ..color = color.withValues(alpha: strong ? 0.9 : 0.45)
          ..strokeWidth = step * 0.42
          ..strokeCap = StrokeCap.round,
      );
      if (mean != null) {
        canvas.drawCircle(
          Offset(x, y(mean)),
          step * 0.17,
          Paint()..color = strong ? Colors.white : color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeartRangePainter old) =>
      old.days != days || old.color != color || old.highlight != highlight;
}
