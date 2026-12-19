// its mAI life: what the training does: goals, trends, intensity mix.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/training_analysis.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/data/training_profile.dart';
import 'package:its_mai_life/features/special/widgets/hr_zones_table.dart';
import 'package:its_mai_life/features/special/widgets/radar_chart.dart';
import 'package:its_mai_life/features/special/widgets/training_goal_names.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

const _good = Color(0xFF30D158);
const _bad = Color(0xFFFF453A);

String metricName(BuildContext context, Metric m) {
  final l = context.l10n;
  return switch (m) {
    Metric.efficiency => l.ta_efficiency,
    Metric.z2Pace => l.ta_z2_pace,
    Metric.weeklyLoad => l.ta_weekly_load,
    Metric.bestPace => l.ta_best_pace,
    Metric.climbRate => l.ta_climb_rate,
    Metric.weeklyMinutes => l.ta_weekly,
    Metric.longest => l.ta_longest,
    Metric.restingHr => l.ta_resting,
    Metric.hrv => 'HRV',
    Metric.vo2max => 'VO₂max',
  };
}

String metricAbout(BuildContext context, Metric m) {
  final l = context.l10n;
  return switch (m) {
    Metric.efficiency => l.ta_efficiency_sub,
    Metric.z2Pace => l.ta_z2_pace_sub,
    Metric.weeklyLoad => l.ta_weekly_load_sub,
    Metric.bestPace => l.ta_best_pace_sub,
    Metric.climbRate => l.ta_climb_rate_sub,
    Metric.weeklyMinutes => l.ta_weekly_sub,
    Metric.longest => l.ta_longest_sub,
    Metric.restingHr => l.ta_resting_sub,
    Metric.hrv => l.ta_hrv_sub,
    Metric.vo2max => l.ta_vo2max_sub,
  };
}

String metricValue(Metric m, double v) => switch (m) {
  Metric.efficiency => '${v.toStringAsFixed(2)} m/beat',
  Metric.bestPace || Metric.z2Pace => formatPace(v),
  Metric.weeklyLoad => '${v.round()}',
  Metric.climbRate => '${v.round()} m/h',
  Metric.weeklyMinutes || Metric.longest => '${v.round()} min',
  Metric.restingHr => '${v.round()} bpm',
  Metric.hrv => '${v.round()} ms',
  Metric.vo2max => v.toStringAsFixed(1),
};

class TrainingAnalysisPage extends StatefulWidget {
  const TrainingAnalysisPage({super.key});

  @override
  State<TrainingAnalysisPage> createState() => _TrainingAnalysisPageState();
}

class _TrainingAnalysisPageState extends State<TrainingAnalysisPage> {
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final since = AppClock.today().addDays(-2 * window);
      final ids = [
        for (final w in context.read<WorkoutsController>().workouts)
          if (!w.start.isBefore(since)) w.id,
      ];
      await WorkoutSeriesStore.preload(ids);
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final controller = context.watch<WorkoutsController>();
    final profile = context.watch<ProfileController>().profile;
    final today = AppClock.today();
    final hp = heartProfileOf(profile, controller.workouts, today);
    final a = analyzeTraining(
      workouts: controller.workouts,
      series: WorkoutSeriesStore.of,
      today: today,
      maxHr: hp.maxHr,
      restHr: zoneRestHrFor(profile),
      goals: controller.prefs.goals,
      vo2max: [for (final m in Measurements.of(MeasureType.vo2max)) (m.at, m.value)],
      load: (w) => workoutLoad(w, WorkoutSeriesStore.of(w.id), hp.maxHr, restHr: restingHrFor(profile)),
    );
    final locale = Localizations.localeOf(context).toString();
    final profileOf = trainingProfile(
      workouts: controller.workouts,
      today: today,
      series: WorkoutSeriesStore.of,
      goals: controller.prefs.goals,
      maxHr: hp.maxHr,
      restHr: zoneRestHrFor(profile),
    );
    final shown = [
      for (final t in a.trends.values)
        if (t.recent != null) t,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.ta_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(l.ta_intro, style: TextStyle(fontSize: 12.5, height: 1.4, color: muted)),
          ),
          if (!_loaded) const LinearProgressIndicator(),
          if (a.highlights.isNotEmpty || (a.mix?.middle ?? 0) > 0.3)
            TrackerSection(
              key: const ValueKey('ta-summary'),
              title: l.ta_summary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final t in a.highlights)
                    _Bullet(
                      color: _verdictColor(t.verdict) ?? muted,
                      text: t.verdict == 1
                          ? l.ta_better(metricName(context, t.metric), (t.change!.abs() * 100).round())
                          : l.ta_worse(metricName(context, t.metric), (t.change!.abs() * 100).round()),
                    ),
                  if ((a.mix?.middle ?? 0) > 0.3) _Bullet(color: const Color(0xFFFF9F0A), text: l.ta_mix_grey),
                ],
              ),
            ),
          TrackerSection(
            title: l.zones_title,
            child: HrZonesTable(maxHr: hp.maxHr, restHr: zoneRestHrFor(profile)),
          ),
          TrackerSection(
            title: l.ta_goals,
            child: a.goals.isEmpty
                ? Text(l.ta_no_goals, style: TextStyle(color: muted))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final g in a.goals) _GoalRow(dose: g, analysis: a)],
                  ),
          ),
          if (a.mix case final m?)
            TrackerSection(
              title: l.ta_mix,
              subtitle: l.ta_mix_sub,
              child: _MixBar(mix: m),
            ),
          if (profileOf.minutes > 0)
            TrackerSection(
              key: const ValueKey('ta-radar'),
              title: l.ta_radar,
              subtitle: profileOf.wanted.isEmpty ? l.ta_radar_sub : l.ta_radar_sub_goals,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RadarChart(
                    labels: [for (final x in TrainAxis.values) axisName(context, x)],
                    values: [for (final x in TrainAxis.values) profileOf.done[x] ?? 0],
                    compare: profileOf.wanted.isEmpty
                        ? null
                        : [for (final x in TrainAxis.values) profileOf.wanted[x] ?? 0],
                    color: const Color(0xFF0A84FF),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      for (final x in TrainAxis.values)
                        if ((profileOf.done[x] ?? 0) > 0)
                          Text(
                            '${axisName(context, x)} ${((profileOf.done[x] ?? 0) * 100).round()} %',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          if (profileOf.recommendations.isNotEmpty)
            TrackerSection(
              key: const ValueKey('ta-recs'),
              title: l.ta_recs,
              subtitle: l.ta_recs_sub,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final r in profileOf.recommendations)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(goalIcon(r.goal), size: 20, color: const Color(0xFFFF9F0A)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l.ta_rec_more(axisName(context, r.axis)),
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  l.ta_rec_detail(
                                    ((r.done) * 100).round(),
                                    ((r.wanted) * 100).round(),
                                    goalName(context, r.goal),
                                  ),
                                  style: TextStyle(fontSize: 12.5, color: muted),
                                ),
                                Text(
                                  l.ta_rec_session(
                                    sessionName(context, r.session.kind),
                                    r.session.minutes.$1,
                                    r.session.minutes.$2,
                                  ),
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (a.records.isNotEmpty)
            TrackerSection(
              title: l.ta_records,
              subtitle: l.ta_records_sub,
              child: Column(
                children: [
                  for (final r in a.records)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(_recordIcon(r.kind), size: 18, color: const Color(0xFFFFD60A)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_recordName(context, r.kind))),
                          Text(
                            _recordValue(r),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            DateFormat.MMMd(locale).format(r.at),
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (a.sports.isNotEmpty)
            TrackerSection(
              title: l.ta_sports,
              subtitle: l.ta_sports_sub,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in a.sports.entries)
                    Chip(
                      avatar: Icon(e.key.icon, size: 16),
                      label: Text('${sportLabel(context, e.key)} ${e.value}×'),
                    ),
                ],
              ),
            ),
          TrackerSection(
            title: l.ta_trends,
            subtitle: l.ta_trends_sub,
            child: shown.isEmpty
                ? Text(l.ta_no_data, style: TextStyle(color: muted))
                : Column(children: [for (final t in shown) _TrendRow(trend: t)]),
          ),
        ],
      ),
    );
  }
}

Color? _verdictColor(int? v) => switch (v) {
  1 => _good,
  -1 => _bad,
  _ => null,
};

class _GoalRow extends StatelessWidget {
  const _GoalRow({required this.dose, required this.analysis});

  final GoalDose dose;
  final TrainingAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final share = (dose.sessions / dose.target).clamp(0.0, 1.0);
    final enough = dose.sessions >= dose.target;
    final trends = [
      for (final m in metricsFor(dose.goal))
        if (analysis.trends[m] case final t? when t.verdict != null) t,
    ];
    final lines = [
      enough ? l.ta_dose_ok(dose.sessions) : l.ta_dose_more(dose.sessions, dose.target),
      for (final t in trends)
        switch (t.verdict) {
          1 => l.ta_better(metricName(context, t.metric), (t.change!.abs() * 100).round()),
          -1 => l.ta_worse(metricName(context, t.metric), (t.change!.abs() * 100).round()),
          _ => l.ta_same(metricName(context, t.metric)),
        },
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(goalIcon(dose.goal), size: 22, color: enough ? _good : const Color(0xFFFF9F0A)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(goalName(context, dose.goal), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 6,
                    color: enough ? _good : const Color(0xFFFF9F0A),
                    backgroundColor: muted.withValues(alpha: 0.2),
                  ),
                ),
                const SizedBox(height: 4),
                for (final t in lines) Text(t, style: TextStyle(fontSize: 12.5, color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.trend});

  final MetricTrend trend;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    final c = trend.change;
    final color = _verdictColor(trend.verdict) ?? muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(metricName(context, trend.metric), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(metricAbout(context, trend.metric), style: TextStyle(fontSize: 11.5, color: muted)),
              ],
            ),
          ),
          SizedBox(
            width: 70,
            height: 26,
            child: CustomPaint(painter: _Spark(trend.points.map((p) => p.$2).toList(), color)),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(metricValue(trend.metric, trend.recent!), style: const TextStyle(fontWeight: FontWeight.w800)),
                if (c != null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Icon(
                        c.abs() < 0.03
                            ? LucideIcons.arrowRight
                            : c > 0
                            ? LucideIcons.arrowUpRight
                            : LucideIcons.arrowDownRight,
                        size: 14,
                        color: color,
                      ),
                      Text(
                        '${c >= 0 ? '+' : '−'}${(c.abs() * 100).round()} %',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MixBar extends StatelessWidget {
  const _MixBar({required this.mix});

  final IntensityMix mix;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final parts = [
      (mix.easy, const Color(0xFF0A84FF), l.ta_mix_easy),
      (mix.middle, const Color(0xFFFF9F0A), l.ta_mix_middle),
      (mix.hard, const Color(0xFFFF453A), l.ta_mix_hard),
    ];
    final note = mix.middle > 0.3
        ? l.ta_mix_grey
        : mix.easy < 0.7
        ? l.ta_mix_too_hard
        : mix.hard < 0.05
        ? l.ta_mix_no_hard
        : l.ta_mix_good;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 14,
            child: Row(
              children: [
                for (final (share, color, _) in parts)
                  if (share > 0)
                    Expanded(
                      flex: math.max(1, (share * 1000).round()),
                      child: ColoredBox(color: color),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          children: [
            for (final (share, color, label) in parts)
              Text(
                '$label ${(share * 100).round()} %',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(note, style: TextStyle(fontSize: 12.5, color: muted)),
      ],
    );
  }
}

class _Spark extends CustomPainter {
  _Spark(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final span = hi - lo == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i] - lo) / span * size.height;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values || old.color != color;
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 8),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
      ],
    ),
  );
}

IconData _recordIcon(RecordKind k) => switch (k) {
  RecordKind.fastestKm => LucideIcons.zap,
  RecordKind.longestRun => LucideIcons.route,
  RecordKind.biggestClimb => LucideIcons.mountain,
  RecordKind.longestSession => LucideIcons.timer,
};

String _recordName(BuildContext context, RecordKind k) {
  final l = context.l10n;
  return switch (k) {
    RecordKind.fastestKm => l.ta_best_pace,
    RecordKind.longestRun => l.ta_rec_longest_run,
    RecordKind.biggestClimb => l.ta_rec_climb,
    RecordKind.longestSession => l.ta_longest,
  };
}

String _recordValue(TrainingRecord r) => switch (r.kind) {
  RecordKind.fastestKm => formatPace(r.value),
  RecordKind.longestRun => '${r.value.toStringAsFixed(1)} km',
  RecordKind.biggestClimb => '${r.value.round()} m',
  RecordKind.longestSession => '${r.value.round()} min',
};

String axisName(BuildContext context, TrainAxis a) {
  final l = context.l10n;
  return switch (a) {
    TrainAxis.endurance => l.goal_endurance,
    TrainAxis.speed => l.goal_speed,
    TrainAxis.strength => l.goal_strength,
    TrainAxis.climbing => l.goal_climbing,
    TrainAxis.uphill => l.axis_uphill,
    TrainAxis.mobility => l.goal_mobility,
  };
}
