// its mAI life: the statistics tab as an overview of what the app tracks:
// the monthly recaps, then for the last 7, 30 or 90 days against the same
// span before: the body (sleep, resting heart rate, HRV, steps, stress), the
// training, each smart tracker, and your own habits. Every row opens its page.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/extensions/inset_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_empty_state.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/motivation/pages/motivation_page.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/pages/training_analysis_page.dart';
import 'package:its_mai_life/features/special/pages/workouts_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/statistics/data/habit_stats.dart';
import 'package:its_mai_life/features/statistics/widgets/monthly_recaps.dart';
import 'package:its_mai_life/features/today/today_life.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/widgets/measure_tracker.dart' show SparkPainter;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart' show stepDays;
import 'package:its_mai_life/services/health_sync.dart';

/// Smart trackers shown with the body or training, not again on their own.
const _coveredSpecials = {'sleep', 'heart', 'steps', 'workout'};

/// The days of a span, oldest first.
List<DateTime> spanDays(DateTime last, int days) => [for (var i = days - 1; i >= 0; i--) last.addDays(-i)];

double? _mean(Iterable<double?> v) {
  final l = v.whereType<double>().toList();
  return l.isEmpty ? null : l.reduce((a, b) => a + b) / l.length;
}

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  int _days = 30;

  ({List<Habit> habits, int year})? _statsKey;
  HabitStats _stats = HabitStats.empty;

  /// The year's counts of your own habits (kept for the habits section).
  @visibleForTesting
  HabitStats get debugStats => _stats;

  HabitStats _statsFor(List<Habit> all) {
    if (!TickerMode.valuesOf(context).enabled) return _stats;
    final year = AppClock.now().year;
    final key = (habits: all, year: year);
    if (_statsKey != key) {
      _statsKey = key;
      final counted = HabitStats.counted(all);
      if (HabitStats.isLight(counted)) {
        _stats = HabitStats.compute(counted, year);
      } else {
        HabitStats.inBackground(counted, year).then((stats) {
          if (mounted && _statsKey == key) setState(() => _stats = stats);
        });
      }
    }
    return _stats;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(l.statistics)),
      body: ListenableBuilder(
        listenable: Listenable.merge([Measurements.revision, SleepNights.revision]),
        builder: (context, _) => Consumer<HabitsController>(
          builder: (context, controller, _) {
            final all = controller.habits;
            if (all.isEmpty) {
              return AppEmptyState(
                icon: LucideIcons.chartColumn,
                title: l.no_data_yet,
                message: l.stats_empty,
              );
            }
            final stats = _statsFor(all);
            final active = [
              for (final h in all)
                if (!h.isArchived) h,
            ];
            final trackers = [
              for (final h in active)
                if (h.special.isNotEmpty && !_coveredSpecials.contains(h.special) && hasSmartCard(h)) h,
            ];
            final own = [
              for (final h in active)
                if (h.special.isEmpty) h,
            ];
            final today = AppClock.today();
            return ListView(
              padding: context.pagePadding(16, 8 + MediaQuery.paddingOf(context).top, 16, 104),
              children: [
                const MotivationBanner(),
                MonthlyRecaps(habits: all),
                const SizedBox(height: 16),
                Center(
                  child: SegmentedButton<int>(
                    key: const ValueKey('stats-span'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 7, label: Text(l.stats_span_week)),
                      ButtonSegment(value: 30, label: Text(l.stats_span_month)),
                      ButtonSegment(value: 90, label: Text(l.stats_span_quarter)),
                    ],
                    selected: {_days},
                    onSelectionChanged: (v) => setState(() => _days = v.first),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Text(l.stats_vs_before, style: TextStyle(fontSize: 12, color: context.tokens.muted)),
                ),
                const SizedBox(height: 8),
                _BodySection(today: today, days: _days),
                _TrainingSection(today: today, days: _days),
                if (trackers.isNotEmpty) _TrackersSection(trackers: trackers, today: today, days: _days),
                if (own.isNotEmpty) _HabitsSection(habits: own, today: today, days: _days, yearTotal: stats.total),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One row: icon, name, the span's value, the change against the span before
/// (green when better, where better is known), and a small line of the days.
class StatRow extends StatelessWidget {
  const StatRow({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.detail,
    this.change,
    this.higherIsBetter,
    this.values,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? detail;

  /// Relative change against the span before, e.g. 0.12 for +12 %.
  final double? change;
  final bool? higherIsBetter;
  final List<double?>? values;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    final c = change;
    final better = c == null || higherIsBetter == null || c.abs() < 0.02 ? null : (c > 0) == higherIsBetter!;
    final changeColor = better == null
        ? muted
        : better
        ? context.tokens.success
        : context.tokens.warning;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                  if (detail != null)
                    Text(
                      detail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                ],
              ),
            ),
            if (values != null && values!.whereType<double>().length >= 2)
              SizedBox(
                width: 56,
                height: 22,
                child: CustomPaint(
                  painter: SparkPainter(values: values!, color: color),
                ),
              ),
            const SizedBox(width: 10),
            SizedBox(
              width: 92,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  if (c != null)
                    Text(
                      '${c >= 0 ? '▲' : '▼'} ${(c.abs() * 100).round()} %',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: changeColor),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double? _change(double? now, double? before) =>
    now == null || before == null || before.abs() < 1e-9 ? null : (now - before) / before.abs();

/// Sleep, resting heart rate, HRV, steps and stress.
class _BodySection extends StatelessWidget {
  const _BodySection({required this.today, required this.days});

  final DateTime today;
  final int days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final now = spanDays(today, days);
    final before = spanDays(today.addDays(-days), days);
    final sleep = SleepNights.all();
    final heart = HeartDays.all();
    final hrv = DayFigures.hrvByDay();
    final steps = stepDays.all();
    final stress = DayFigures.stressByDay();
    final rows = <Widget>[];
    void add({
      required HealthMetric metric,
      required IconData icon,
      required double? Function(DateTime d) pick,
      required String Function(double v) show,
      required bool higherIsBetter,
    }) {
      final values = [for (final d in now) pick(d)];
      final avg = _mean(values);
      if (avg == null) return;
      final prev = _mean([for (final d in before) pick(d)]);
      rows.add(
        StatRow(
          icon: icon,
          color: metric.color,
          label: metric.title(context),
          value: show(avg),
          detail: l.stats_days_measured(values.whereType<double>().length, days),
          change: _change(avg, prev),
          higherIsBetter: higherIsBetter,
          values: values,
          onTap: () => AppNavigator.push(MetricPage(metric: metric)),
        ),
      );
    }

    add(
      metric: HealthMetric.sleep,
      icon: LucideIcons.moon,
      pick: (d) => switch (sleep[d.dayKey]?.asleepMinutes) {
        final m? when m > 0 => m / 60,
        _ => null,
      },
      show: (v) => HealthMetric.sleep.format(v),
      higherIsBetter: true,
    );
    add(
      metric: HealthMetric.resting,
      icon: LucideIcons.heartPulse,
      pick: (d) => heart[d.dayKey]?.resting?.toDouble(),
      show: (v) => HealthMetric.resting.format(v),
      higherIsBetter: false,
    );
    add(
      metric: HealthMetric.hrv,
      icon: LucideIcons.activity,
      pick: (d) => hrv[d.dayKey],
      show: (v) => HealthMetric.hrv.format(v),
      higherIsBetter: true,
    );
    add(
      metric: HealthMetric.steps,
      icon: LucideIcons.footprints,
      pick: (d) => switch (steps[d.dayKey]) {
        final s? when s > 0 => s.toDouble(),
        _ => null,
      },
      show: (v) => HealthMetric.steps.format(v),
      higherIsBetter: true,
    );
    add(
      metric: HealthMetric.stress,
      icon: LucideIcons.zap,
      pick: (d) => stress[d.dayKey],
      show: (v) => HealthMetric.stress.format(v),
      higherIsBetter: false,
    );
    if (rows.isEmpty) return const SizedBox.shrink();
    return TrackerSection(
      title: l.stats_body,
      child: Column(children: rows),
    );
  }
}

/// Workouts: how many, how long, on how many days, and the sports.
class _TrainingSection extends StatelessWidget {
  const _TrainingSection({required this.today, required this.days});

  final DateTime today;
  final int days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    List<Workout> all;
    try {
      all = context.watch<WorkoutsController>().workouts;
    } on ProviderNotFoundException {
      all = const [];
    }
    final from = today.addDays(-(days - 1));
    final fromBefore = from.addDays(-days);
    final now = [
      for (final w in all)
        if (!w.start.atMidnight.isBefore(from)) w,
    ];
    final before = [
      for (final w in all)
        if (!w.start.atMidnight.isBefore(fromBefore) && w.start.atMidnight.isBefore(from)) w,
    ];
    if (now.isEmpty && before.isEmpty) return const SizedBox.shrink();
    double minutes(List<Workout> l) => l.fold(0.0, (a, w) => a + w.duration.inMinutes);
    final perDay = [
      for (final d in spanDays(today, days))
        now.where((w) => w.start.atMidnight == d).fold(0.0, (a, w) => a + w.duration.inMinutes),
    ];
    final activeDays = perDay.where((m) => m > 0).length;
    final activeBefore = {for (final w in before) w.start.atMidnight}.length;
    final sports = <Sport, int>{};
    for (final w in now) {
      sports[w.sport] = (sports[w.sport] ?? 0) + 1;
    }
    final top = sports.entries.toList()..sort((a, b) => b.value - a.value);
    String hm(double m) => '${m ~/ 60}:${(m % 60).round().toString().padLeft(2, '0')} h';
    const color = Color(0xFFFF9F0A);
    return TrackerSection(
      title: l.stats_training,
      trailing: TextButton(
        onPressed: () => AppNavigator.push(const TrainingAnalysisPage()),
        child: Text(l.stats_analysis),
      ),
      child: Column(
        children: [
          StatRow(
            icon: LucideIcons.dumbbell,
            color: color,
            label: l.stats_workouts,
            value: '${now.length}',
            detail: l.stats_active_days(activeDays),
            change: _change(now.length.toDouble(), before.length.toDouble()),
            higherIsBetter: true,
            values: [for (final m in perDay) m > 0 ? m : null],
            onTap: () => AppNavigator.push(const WorkoutsPage()),
          ),
          StatRow(
            icon: LucideIcons.timer,
            color: color,
            label: l.stats_training_time,
            value: hm(minutes(now)),
            detail: activeDays == 0 ? null : l.stats_per_active_day(hm(minutes(now) / activeDays)),
            change: _change(minutes(now), minutes(before)),
            higherIsBetter: true,
            onTap: () => AppNavigator.push(const WorkoutsPage()),
          ),
          StatRow(
            icon: LucideIcons.calendarCheck,
            color: color,
            label: l.stats_active_days_label,
            value: '$activeDays',
            detail: l.stats_of_days(days),
            change: _change(activeDays.toDouble(), activeBefore.toDouble()),
            higherIsBetter: true,
          ),
          if (top.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in top.take(6))
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${sportLabel(context, e.key)} ${e.value}×'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Each smart tracker: its mean per day (or per logged day for scales) and
/// how many days it has.
class _TrackersSection extends StatelessWidget {
  const _TrackersSection({required this.trackers, required this.today, required this.days});

  final List<Habit> trackers;
  final DateTime today;
  final int days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final now = spanDays(today, days);
    final before = spanDays(today.addDays(-days), days);
    String number(double v) => v >= 100 || v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    return TrackerSection(
      title: l.stats_trackers,
      child: Column(
        children: [
          for (final h in trackers)
            () {
              final values = [
                for (final d in now)
                  if (h.amountOn(d) case final v? when v > 0) v else null,
              ];
              final logged = values.whereType<double>().length;
              final scale = h.quantKind == QuantKind.scale;
              double? avg(List<double?> v) => scale
                  ? _mean(v)
                  : (v.whereType<double>().isEmpty
                        ? null
                        : v.whereType<double>().fold(0.0, (a, b) => a + b) / v.length);
              final value = avg(values);
              final prev = avg([
                for (final d in before)
                  if (h.amountOn(d) case final v? when v > 0) v else null,
              ]);
              final unit = h.unitLabel.trim();
              return StatRow(
                key: ValueKey('stats-tracker-${h.id}'),
                icon: smartIcon(h),
                color: h.color,
                label: h.name,
                value: value == null ? '–' : '${number(value)}${unit.isEmpty ? '' : ' $unit'}',
                detail: [
                  scale ? l.stats_mean : l.stats_per_day,
                  l.stats_days_logged(logged),
                ].join(' · '),
                change: _change(value, prev),
                values: values,
                onTap: () => AppNavigator.push(TrackerHostPage(habitId: h.id)),
              );
            }(),
        ],
      ),
    );
  }
}

/// A smart tracker's card on a page of its own: the card opens its page.
class TrackerHostPage extends StatelessWidget {
  const TrackerHostPage({super.key, required this.habitId});

  final String habitId;

  @override
  Widget build(BuildContext context) {
    final habit = context.watch<HabitsController>().byId(habitId);
    if (habit == null) return const Scaffold();
    return Scaffold(
      appBar: AppBar(title: Text(habit.name)),
      body: ListView(padding: const EdgeInsets.all(12), children: [smartCard(habit)]),
    );
  }
}

/// Your own habits: how often kept in the span, the streak, the last two
/// weeks as dots.
class _HabitsSection extends StatelessWidget {
  const _HabitsSection({required this.habits, required this.today, required this.days, required this.yearTotal});

  final List<Habit> habits;
  final DateTime today;
  final int days;
  final int yearTotal;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    double? rate(Habit h, List<DateTime> span) {
      final expected = span.where((d) => !d.isBefore(h.startedAt) && h.isExpectedOn(d)).toList();
      if (expected.isEmpty) return null;
      return expected.where(h.isSatisfiedOn).length / expected.length;
    }

    final now = spanDays(today, days);
    final before = spanDays(today.addDays(-days), days);
    final recent = spanDays(today, 14);
    return TrackerSection(
      title: l.stats_habits,
      subtitle: l.stats_year_done(yearTotal),
      child: Column(
        children: [
          for (final h in habits)
            () {
              final r = rate(h, now);
              return KeyedSubtree(
                key: ValueKey('stats-habit-${h.id}'),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StatRow(
                        icon: LucideIcons.circleCheck,
                        color: h.color,
                        label: h.name,
                        value: r == null ? '–' : '${(r * 100).round()} %',
                        detail: l.stats_streak(h.currentStreak),
                        change: _change(r, rate(h, before)),
                        higherIsBetter: true,
                        onTap: () => AppNavigator.push(HabitDetailsPage(habitId: h.id)),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 32),
                        child: Row(
                          children: [
                            for (final d in recent)
                              Expanded(
                                child: Container(
                                  height: 8,
                                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    color: h.isSatisfiedOn(d)
                                        ? h.color
                                        : h.isExpectedOn(d) && !d.isBefore(h.startedAt)
                                        ? muted.withValues(alpha: 0.25)
                                        : Colors.transparent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l.stats_habits_note(math.min(14, days)),
              style: TextStyle(fontSize: 11.5, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}
