// its mAI life: one health value over time. Resting heart rate, HRV,
// sleep, steps, blood oxygen, stress and the rest each get a page of their
// own: the course over two weeks to half a year, average and spread, the
// trend, the pattern over the week and every day's value.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/pages/workout_hub_page.dart';
import 'package:its_mai_life/features/trackers/data/heart_health.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/pages/strap_day_page.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

/// The health values that have a page of their own.
enum HealthMetric {
  resting,
  hrv,
  heartAvg,
  maxHr,
  sleep,
  steps,
  spo2,
  breathing,
  readiness,
  sleepScore,
  stress,
  pai,
  skin,
  vo2max,
  weight,
  kcal,
  distance;

  /// Whether readings through a day can be shown for it.
  bool get hasDayCourse => switch (this) {
    resting || heartAvg || maxHr || hrv || steps || spo2 || breathing || stress || skin || kcal || distance => true,
    _ => false,
  };

  /// Whether a higher value is the better one; null where neither is.
  bool? get higherIsBetter => switch (this) {
    resting || stress => false,
    hrv || sleep || steps || spo2 || readiness || sleepScore || pai || vo2max => true,
    _ => null,
  };

  Color get color => switch (this) {
    resting || heartAvg || maxHr || pai => const Color(0xFFFF375F),
    hrv => const Color(0xFF7E57C2),
    sleep || sleepScore => const Color(0xFF5E5CE6),
    steps || readiness || distance => const Color(0xFF30D158),
    spo2 || breathing || skin => const Color(0xFF64D2FF),
    stress || kcal => const Color(0xFFFF9F0A),
    vo2max || weight => const Color(0xFF0A84FF),
  };

  IconData get icon => switch (this) {
    resting => LucideIcons.heartPulse,
    hrv => LucideIcons.activity,
    heartAvg => LucideIcons.heart,
    maxHr => LucideIcons.trendingUp,
    sleep => LucideIcons.moon,
    steps => LucideIcons.footprints,
    spo2 => LucideIcons.droplet,
    breathing => LucideIcons.wind,
    readiness => LucideIcons.batteryCharging,
    sleepScore => LucideIcons.bedDouble,
    stress => LucideIcons.zap,
    pai => LucideIcons.flame,
    skin => LucideIcons.thermometer,
    vo2max => LucideIcons.gauge,
    weight => LucideIcons.scale,
    kcal => LucideIcons.flame,
    distance => LucideIcons.route,
  };

  String title(BuildContext context) {
    final l = context.l10n;
    return switch (this) {
      resting => l.heart_resting_chart,
      hrv => l.heart_hrv_chart,
      heartAvg => l.metric_heart_avg,
      maxHr => l.wear_max_hr,
      sleep => l.wear_sleep,
      steps => l.wear_steps,
      spo2 => l.metric_spo2,
      breathing => l.metric_breathing,
      readiness => l.helio_readiness,
      sleepScore => l.helio_sleep_score,
      stress => l.helio_stress_avg,
      pai => 'PAI',
      skin => l.helio_skin,
      vo2max => 'VO₂max',
      weight => l.wear_weight,
      kcal => l.wear_energy,
      distance => l.wear_distance,
    };
  }

  String about(BuildContext context) {
    final l = context.l10n;
    return switch (this) {
      resting => l.metric_about_resting,
      hrv => l.metric_about_hrv,
      heartAvg => l.metric_about_heart_avg,
      maxHr => l.metric_about_max_hr,
      sleep => l.metric_about_sleep,
      steps => l.metric_about_steps,
      spo2 => l.metric_about_spo2,
      breathing => l.metric_about_breathing,
      readiness => l.metric_about_readiness,
      sleepScore => l.metric_about_sleep_score,
      stress => l.metric_about_stress,
      pai => l.metric_about_pai,
      skin => l.metric_about_skin,
      vo2max => l.metric_about_vo2max,
      weight => l.metric_about_weight,
      kcal => l.metric_about_kcal,
      distance => l.metric_about_distance,
    };
  }

  String get unit => switch (this) {
    resting || heartAvg || maxHr => 'bpm',
    hrv => 'ms',
    sleep => 'h',
    spo2 => '%',
    breathing => '/min',
    skin => '°C',
    weight => 'kg',
    kcal => 'kcal',
    distance => 'km',
    _ => '',
  };

  /// The value as shown, with its unit where it needs one.
  String format(double v, {bool unit = true}) {
    final text = switch (this) {
      sleep => '${v.floor()}:${((v - v.floor()) * 60).round().clamp(0, 59).toString().padLeft(2, '0')}',
      steps => NumberFormat.decimalPattern().format(v.round()),
      breathing || skin || vo2max || weight || distance => v.toStringAsFixed(1),
      _ => '${v.round()}',
    };
    return unit && this.unit.isNotEmpty ? '$text ${this.unit}' : text;
  }

  /// Every day's value, by day key. VO2max with a [profile] is the app's
  /// own estimate week by week; the device's readings without one.
  Map<String, double> byDay([UserProfile? profile]) {
    switch (this) {
      case kcal:
        // The strap's per minute sums, else the day totals (Health Connect).
        return {
          for (final k in {...HealthDb.days(StrapActivity.key).keys, ...activityDays.all().keys})
            if (activityOn(parseDayKey(k))?.kcal case final v? when v > 0) k: v,
        };
      case distance:
        return {
          for (final k in {...HealthDb.days(StrapActivity.key).keys, ...activityDays.all().keys})
            if (activityOn(parseDayKey(k))?.meters case final v? when v > 0) k: v / 1000,
        };
      case hrv:
        return DayFigures.hrvByDay();
      case stress:
        return DayFigures.stressByDay();
      case spo2 || breathing:
        return {
          for (final e in DayFigures.vitalsByDay().entries)
            if (this == spo2 ? e.value.spo2 : e.value.breathing case final v? when v > 0) e.key: v,
        };
      case resting || heartAvg:
        return {
          for (final e in HeartDays.all().entries)
            if (switch (this) {
                  resting => e.value.resting?.toDouble(),
                  _ => e.value.avg?.toDouble(),
                }
                case final v? when v > 0)
              e.key: v,
        };
      case maxHr:
        final strap = strapDays.all();
        return {
          for (final e in HeartDays.all().entries)
            if (e.value.max case final v? when v > 0) e.key: v.toDouble(),
          for (final e in strap.entries)
            if (e.value.maxHr case final v? when v > 0) e.key: v.toDouble(),
        };
      case sleep:
        return {
          for (final e in SleepNights.all().entries)
            if (e.value.asleepMinutes > 0) e.key: e.value.asleepMinutes / 60,
        };
      case steps:
        return {
          for (final e in stepDays.all().entries)
            if (e.value > 0) e.key: e.value.toDouble(),
        };
      case readiness || sleepScore || pai || skin:
        return {
          for (final e in strapDays.all().entries)
            if (switch (this) {
                  readiness => e.value.readiness?.toDouble(),
                  sleepScore => e.value.sleepScore?.toDouble(),
                  pai => e.value.pai,
                  _ => e.value.skin,
                }
                case final v? when v > 0)
              e.key: v,
        };
      case vo2max when profile != null:
        final history = HeartHealth.vo2maxHistory(profile);
        if (history.isNotEmpty) return history;
        return vo2max.byDay();
      case vo2max || weight:
        // The day's last reading.
        final list = [...Measurements.of(this == vo2max ? MeasureType.vo2max : MeasureType.weight)]
          ..sort((a, b) => a.at.compareTo(b.at));
        return {for (final m in list) m.at.atMidnight.dayKey: m.value};
    }
  }

  /// The latest day with a value: (day key, value).
  (String, double)? latest([UserProfile? profile]) {
    String? best;
    double? value;
    for (final e in byDay(profile).entries) {
      if (best == null || dayKeyEpoch(e.key) > dayKeyEpoch(best)) {
        best = e.key;
        value = e.value;
      }
    }
    return best == null ? null : (best, value!);
  }
}

/// Mean of the values that are there.
double? _mean(Iterable<double?> values) {
  final list = values.whereType<double>().toList();
  return list.isEmpty ? null : list.reduce((a, b) => a + b) / list.length;
}

class MetricPage extends StatefulWidget {
  const MetricPage({super.key, required this.metric, this.day});

  final HealthMetric metric;

  /// The day whose course shows first; today when null.
  final DateTime? day;

  @override
  State<MetricPage> createState() => _MetricPageState();
}

class _MetricPageState extends State<MetricPage> {
  TrackerRange _range = TrackerRange.month;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    // Sleep has one page: the sleep tracker, with stages, rating, naps and debt.
    if (widget.metric == HealthMetric.sleep) {
      final habit = context
          .watch<HabitsController>()
          .habits
          .where((h) => h.special == 'sleep' && !h.isArchived)
          .firstOrNull;
      if (habit != null) return SleepTrackerPage(habitId: habit.id);
    }
    // The heart rate has one page too: the heart tracker, with range,
    // highest and resting heart rate and the day's course. HRV keeps its own.
    if (const {
      HealthMetric.resting,
      HealthMetric.heartAvg,
      HealthMetric.maxHr,
    }.contains(widget.metric)) {
      final habit = context
          .watch<HabitsController>()
          .habits
          .where((h) => h.special == 'heart' && !h.isArchived)
          .firstOrNull;
      return HeartTrackerPage(habitId: habit?.id);
    }
    final l = context.l10n;
    final metric = widget.metric;
    final color = metric.color;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(metric.title(context))),
      body: ListenableBuilder(
        listenable: Listenable.merge([Measurements.revision, SleepNights.revision, HealthDb.revision]),
        builder: (context, _) {
          final all = metric.byDay(context.read<ProfileController>().profile);
          final today = AppClock.today();
          final first = today.addDays(-(_range.days - 1));
          final days = [for (var i = 0; i < _range.days; i++) first.addDays(i)];
          final values = [for (final d in days) all[d.dayKey]];
          final known = values.whereType<double>().toList();
          final avg = _mean(known);
          final week = _mean(values.skip(math.max(0, values.length - 7)));
          final rolling = [
            for (var i = 0; i < values.length; i++) _mean(values.sublist(math.max(0, i - 6), i + 1)),
          ];
          final latest = metric.latest(context.read<ProfileController>().profile);
          final selected = _selected != null && _selected! < values.length ? _selected : null;
          final profile = context.watch<ProfileController>().profile;
          final bars =
              (metric == HealthMetric.sleep || metric == HealthMetric.steps) && _range.days <= TrackerRange.month.days;
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: [
              _Headline(metric: metric, latest: latest, week: week, avg: avg),
              const SizedBox(height: 12),
              TrackerRangePicker(
                value: _range,
                onChanged: (r) => setState(() {
                  _range = r;
                  _selected = null;
                }),
              ),
              const SizedBox(height: 12),
              if (known.isEmpty)
                TrackerSection(
                  title: metric.title(context),
                  child: Text(l.metric_none, style: TextStyle(fontSize: 13, color: muted)),
                )
              else ...[
                TrackerStats(
                  children: [
                    TrackerStat(
                      value: metric.format(avg!, unit: false),
                      label: l.metric_avg,
                      color: color,
                      strong: true,
                    ),
                    TrackerStat(
                      value: metric.format(known.reduce(math.min), unit: false),
                      label: l.heart_lowest,
                      color: color,
                    ),
                    TrackerStat(
                      value: metric.format(known.reduce(math.max), unit: false),
                      label: l.heart_highest,
                      color: color,
                    ),
                    TrackerStat(value: '${known.length}', label: l.metric_days, color: color),
                  ],
                ),
                const SizedBox(height: 12),
                TrackerSection(
                  title: l.metric_course,
                  subtitle: selected != null
                      ? '${DateFormat.MMMEd().format(days[selected])} · '
                            '${values[selected] == null ? '–' : metric.format(values[selected]!)}'
                      : l.metric_course_sub,
                  child: bars
                      ? GoalBarChart(
                          values: values,
                          firstDay: first,
                          color: color,
                          goal: metric == HealthMetric.sleep
                              ? profile.sleepGoalMinutes / 60
                              : profile.stepGoal.toDouble(),
                          goalLabel: metric == HealthMetric.sleep
                              ? metric.format(profile.sleepGoalMinutes / 60, unit: false)
                              : NumberFormat.compact().format(profile.stepGoal),
                          label: metric == HealthMetric.sleep ? (v) => v.toStringAsFixed(v < 10 ? 1 : 0) : null,
                          selected: selected,
                          onSelect: _select,
                          height: 170,
                        )
                      : LineSeriesChart(
                          values: values,
                          secondary: rolling,
                          firstDay: first,
                          color: color,
                          selected: selected,
                          onSelect: _select,
                          bridge: true,
                          height: 170,
                          guides: [(value: avg, label: 'Ø', color: muted)],
                        ),
                ),
                if (metric == HealthMetric.sleep) _SleepDetails(days: days),
                if (metric == HealthMetric.sleep)
                  if ([
                        for (final d in days) ...StrapSeriesStore.napsOn(d),
                      ]
                      case final naps when naps.isNotEmpty)
                    NapsSection(naps: naps.reversed.toList(), showDay: true),
                if (metric.hasDayCourse)
                  MetricDayCourse(
                    key: ValueKey('day-course-${selected ?? -1}'),
                    metric: metric,
                    day: selected != null ? days[selected] : (widget.day ?? today),
                  ),
                if (metric == HealthMetric.vo2max)
                  TrackerSection(
                    title: l.vo2_train_title,
                    trailing: TextButton(
                      onPressed: () => AppNavigator.push(const WorkoutHubPage()),
                      child: Text(l.vo2_train_open),
                    ),
                    child: Text(l.vo2_train_text, style: TextStyle(fontSize: 13, color: muted, height: 1.35)),
                  ),
                _Weekdays(metric: metric, all: all, days: days),
                _History(metric: metric, all: all, days: days),
              ],
              TrackerSection(
                title: l.metric_about,
                child: Text(metric.about(context), style: TextStyle(fontSize: 13, color: muted, height: 1.35)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _select(int i) => setState(() => _selected = i == _selected ? null : i);
}

/// The latest value, large, and how the last week compares.
class _Headline extends StatelessWidget {
  const _Headline({required this.metric, required this.latest, required this.week, required this.avg});

  final HealthMetric metric;
  final (String, double)? latest;
  final double? week;
  final double? avg;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final color = metric.color;
    String? trend;
    Color? trendColor;
    if (week != null && avg != null && avg! > 0) {
      final delta = week! - avg!;
      final share = delta.abs() / avg!;
      if (share < 0.02) {
        trend = l.metric_trend_even;
      } else {
        final amount = metric.format(delta.abs());
        trend = delta > 0 ? l.metric_trend_up(amount) : l.metric_trend_down(amount);
        if (metric.higherIsBetter case final better?) {
          trendColor = (delta > 0) == better ? const Color(0xFF30D158) : const Color(0xFFFF9F0A);
        }
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(metric.icon, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    latest == null ? '–' : metric.format(latest!.$2),
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    latest == null
                        ? l.metric_none
                        : l.metric_latest(DateFormat.MMMEd().format(epochDayDate(dayKeyEpoch(latest!.$1)))),
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                  if (trend != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      trend,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: trendColor ?? muted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stages, efficiency and the usual bed and wake times of the range.
class _SleepDetails extends StatelessWidget {
  const _SleepDetails({required this.days});

  final List<DateTime> days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final all = SleepNights.all();
    final nights = [
      for (final d in days)
        if (all[d.dayKey] case final n?) n,
    ];
    if (nights.isEmpty) return const SizedBox.shrink();
    final staged = nights.where((n) => n.hasStages).toList();
    String hm(double? minutes) =>
        minutes == null ? '–' : '${minutes ~/ 60}:${(minutes.round() % 60).toString().padLeft(2, '0')}';
    String clock(double? minute) {
      if (minute == null) return '–';
      final m = ((minute.round() % 1440) + 1440) % 1440;
      return MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay(hour: m ~/ 60, minute: m % 60),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
    }

    const color = Color(0xFF5E5CE6);
    return TrackerSection(
      title: l.metric_nights,
      child: Column(
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: clock(_mean(nights.map((n) => n.bedMinute.toDouble()))),
                label: l.sleep_goal_bed_short,
                color: color,
              ),
              TrackerStat(
                value: clock(_mean(nights.map((n) => n.wakeMinute.toDouble()))),
                label: l.sleep_goal_wake_short,
                color: color,
              ),
              TrackerStat(
                value: '${((_mean(nights.map((n) => n.efficiency)) ?? 0) * 100).round()} %',
                label: l.wear_efficiency,
                color: color,
              ),
            ],
          ),
          if (staged.isNotEmpty) ...[
            const SizedBox(height: 8),
            TrackerStats(
              children: [
                TrackerStat(
                  value: hm(_mean(staged.map((n) => n.deepMinutes.toDouble()))),
                  label: l.sleep_stage_deep,
                  color: color,
                ),
                TrackerStat(
                  value: hm(_mean(staged.map((n) => n.remMinutes.toDouble()))),
                  label: l.sleep_stage_rem,
                  color: color,
                ),
                TrackerStat(
                  value: hm(_mean(staged.map((n) => n.lightMinutes.toDouble()))),
                  label: l.sleep_stage_light,
                  color: color,
                ),
                TrackerStat(
                  value: hm(_mean(staged.map((n) => n.awakeMinutes.toDouble()))),
                  label: l.sleep_stage_awake,
                  color: color,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The average on each weekday, Monday first.
class _Weekdays extends StatelessWidget {
  const _Weekdays({required this.metric, required this.all, required this.days});

  final HealthMetric metric;
  final Map<String, double> all;
  final List<DateTime> days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final by = List.generate(7, (_) => <double>[]);
    for (final d in days) {
      if (all[d.dayKey] case final v?) by[d.weekday - 1].add(v);
    }
    final means = [for (final list in by) _mean(list)];
    final known = means.whereType<double>().toList();
    if (known.length < 2) return const SizedBox.shrink();
    final lo = known.reduce(math.min);
    final hi = known.reduce(math.max);
    final names = DateFormat.E().dateSymbols.STANDALONENARROWWEEKDAYS;
    final color = metric.color;
    return TrackerSection(
      title: l.metric_weekdays,
      child: SizedBox(
        height: 110,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FittedBox(
                      child: Text(
                        means[i] == null ? '' : metric.format(means[i]!, unit: false),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: means[i] == null ? 2 : 14 + 46 * (hi == lo ? 1 : (means[i]! - lo) / (hi - lo)),
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: means[i] == null ? 0.15 : 0.7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // DateFormat's weekdays start on Sunday.
                    Text(names[(i + 1) % 7], style: TextStyle(fontSize: 11, color: context.tokens.muted)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Every day of the range with a value, newest first.
class _History extends StatelessWidget {
  const _History({required this.metric, required this.all, required this.days});

  final HealthMetric metric;
  final Map<String, double> all;
  final List<DateTime> days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final avg = _mean(days.map((d) => all[d.dayKey]));
    final rows = [
      for (final d in days.reversed)
        if (all[d.dayKey] case final v?) (d, v),
    ];
    return TrackerSection(
      title: l.metric_history,
      child: Column(
        children: [
          for (final (day, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(child: Text(DateFormat.MMMEd().format(day), style: const TextStyle(fontSize: 13.5))),
                  if (avg != null && avg > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        '${v >= avg ? '+' : '−'}${metric.format((v - avg).abs(), unit: false)}',
                        style: TextStyle(fontSize: 12, color: context.tokens.muted),
                      ),
                    ),
                  Text(metric.format(v), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One day of the metric through the day, with a day of its own to pick.
class MetricDayCourse extends StatefulWidget {
  const MetricDayCourse({super.key, required this.metric, required this.day});

  final HealthMetric metric;
  final DateTime day;

  @override
  State<MetricDayCourse> createState() => _MetricDayCourseState();
}

class _MetricDayCourseState extends State<MetricDayCourse> {
  late DateTime _day = widget.day.atMidnight;
  final _cursor = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  Future<void> _load({bool fallBack = true}) async {
    await HrMinutes.load(_day);
    // A day without readings yet (the strap fills stress in late): show the
    // last day before it that has some.
    if (fallBack && _points().length < 2) {
      for (var i = 1; i <= 7; i++) {
        final d = widget.day.atMidnight.addDays(-i);
        await HrMinutes.load(d);
        if (_pointsOn(d).length >= 2) {
          _day = d;
          break;
        }
      }
    }
    if (mounted) setState(() {});
  }

  void _move(int days) {
    final next = _day.addDays(days);
    if (next.isAfter(AppClock.today())) return;
    setState(() => _day = next);
    _load(fallBack: false);
  }

  List<(double, double)> _points() => _pointsOn(_day);

  /// The day's points as seconds since midnight and value.
  List<(double, double)> _pointsOn(DateTime day) {
    final s = StrapSeriesStore.on(day) ?? const StrapSeries();
    List<(double, double)> of(List<DayPoint> p) => [for (final x in p) (x.minute * 60.0, x.value)];
    return switch (widget.metric) {
      HealthMetric.resting || HealthMetric.heartAvg || HealthMetric.maxHr => [
        for (final m in HrMinutes.course(day)) (m.minute * 60.0, m.avg),
      ],
      HealthMetric.hrv => of(s.hrv),
      HealthMetric.stress => of(s.stress),
      HealthMetric.spo2 => [for (final p in s.oxygen) (p.minute * 60.0, p.value)],
      HealthMetric.breathing => of(s.breath),
      HealthMetric.skin => of(s.skin),
      // Distance so far through the day, km.
      HealthMetric.distance => () {
        var sum = 0.0;
        return [
          for (final e in (StrapActivity.minutes(day.dayKey).entries.toList()..sort((a, b) => a.key - b.key)))
            if (e.value[StrapActivity.cm] > 0) (e.key * 60.0, sum += e.value[StrapActivity.cm] / 100000),
        ];
      }(),
      // Active energy so far through the day.
      HealthMetric.kcal => () {
        var sum = 0.0;
        return [
          for (final e in (StrapActivity.minutes(day.dayKey).entries.toList()..sort((a, b) => a.key - b.key)))
            if (e.value[StrapActivity.kcal] > 0) (e.key * 60.0, sum += e.value[StrapActivity.kcal]),
        ];
      }(),
      // Steps so far through the day.
      HealthMetric.steps => () {
        var sum = 0.0;
        return [
          for (final e in (StrapActivity.minutes(day.dayKey).entries.toList()..sort((a, b) => a.key - b.key)))
            if (e.value[StrapActivity.steps] > 0) (e.key * 60.0, sum += e.value[StrapActivity.steps]),
        ];
      }(),
      _ => const [],
    };
  }

  String _clock(double seconds) {
    final m = (seconds / 60).round().clamp(0, 1439);
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: m ~/ 60, minute: m % 60),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final metric = widget.metric;
    final points = _points();
    final today = AppClock.today();
    return TrackerSection(
      title: l.metric_day_course,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('day-course-back'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(LucideIcons.chevronLeft, size: 18),
            onPressed: () => _move(-1),
          ),
          Text(
            _day == today ? l.today : DateFormat.MMMEd().format(_day),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(LucideIcons.chevronRight, size: 18),
            onPressed: _day == today ? null : () => _move(1),
          ),
        ],
      ),
      child: points.length < 2
          ? Text(l.metric_day_none, style: TextStyle(fontSize: 13, color: muted))
          : CourseChart(
              points: points,
              length: 86400,
              color: metric.color,
              cursor: _cursor,
              format: (v) =>
                  metric == HealthMetric.steps ? NumberFormat.decimalPattern().format(v.round()) : metric.format(v),
              timeLabel: _clock,
              gap: 3600,
              // Stress with the strap's bands behind it, as on the day in detail.
              bands: metric == HealthMetric.stress ? stressBands : const [],
              zero: metric == HealthMetric.stress,
            ),
    );
  }
}
