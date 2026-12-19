// its mAI life: one workout in full: the numbers, heart rate zones and
// training load, the course of heart rate, pace, cadence, power and blood
// oxygen, and the splits per kilometre.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/run_analysis.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/pages/workout_form_page.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/hr_zones_table.dart';
import 'package:its_mai_life/features/special/widgets/route_map.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/services/health_connect.dart';

const workoutColor = Color(0xFFFF6D00);
const hrColor = Color(0xFFFF3B30);
const _paceColor = Color(0xFF0A84FF);
const _cadenceColor = Color(0xFFAF52DE);
const _powerColor = Color(0xFFFF9500);
const _spo2Color = Color(0xFF32ADE6);
const _climbColor = Color(0xFF34C759);

const zoneColors = [
  Color(0xFF8E8E93),
  Color(0xFF0A84FF),
  Color(0xFF30D158),
  Color(0xFFFF9500),
  Color(0xFFFF3B30),
];

/// Colours of the heart rate zones Z0 to Z5, as [zoneOf] counts them.
const hrZoneColors = [Color(0xFF636366), ...zoneColors];

/// The name of heart rate zone [zone], 0 to 5.
String zoneName(BuildContext context, int zone) {
  final l = context.l10n;
  return [l.wd_zone_0, l.wd_zone_1, l.wd_zone_2, l.wd_zone_3, l.wd_zone_4, l.wd_zone_5][zone];
}

String loadName(BuildContext context, LoadLevel level) {
  final l = context.l10n;
  return switch (level) {
    LoadLevel.light => l.wd_load_light,
    LoadLevel.moderate => l.wd_load_moderate,
    LoadLevel.hard => l.wd_load_hard,
    LoadLevel.veryHard => l.wd_load_very_hard,
  };
}

Color loadColor(LoadLevel level) => switch (level) {
  LoadLevel.light => zoneColors[1],
  LoadLevel.moderate => zoneColors[2],
  LoadLevel.hard => zoneColors[3],
  LoadLevel.veryHard => zoneColors[4],
};

String sourceLabel(BuildContext context, Workout w) {
  final l = context.l10n;
  return switch (w.source) {
    WorkoutSource.recorded => l.wd_source_phone,
    WorkoutSource.manual => l.workout_source_manual,
    WorkoutSource.health => switch (workoutAppName(w.app)) {
      '' => l.workout_source_health,
      final app => l.workout_source_app(app),
    },
  };
}

class WorkoutDetailPage extends StatefulWidget {
  const WorkoutDetailPage({super.key, required this.workoutId});

  final String workoutId;

  @override
  State<WorkoutDetailPage> createState() => _WorkoutDetailPageState();
}

class _WorkoutDetailPageState extends State<WorkoutDetailPage> {
  WorkoutSeries? _series;
  GpsTrack? _track;
  bool _loading = false;
  bool _routing = false;
  final _cursor = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    _series = WorkoutSeriesStore.of(widget.workoutId);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  Workout? get _workout =>
      context.read<WorkoutsController>().workouts.where((w) => w.id == widget.workoutId).firstOrNull;

  Future<void> _load() async {
    final w = _workout;
    if (w == null || !mounted) return;
    setState(() => _loading = true);
    final track = await WorkoutSeriesStore.track(w.id);
    if (mounted && track != null) setState(() => _track = track);
    if (!mounted) return;
    final series = await context.read<WorkoutsController>().loadSeries(w);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _series = series ?? _series;
    });
  }

  /// Looks in the stored history (strap and Health Connect) for the
  /// workout's heart rate and steps, and says what it found.
  Future<void> _lookUp() async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    await _load();
    final w = _workout;
    if (!mounted || w == null) return;
    final hr = _series?.hr ?? const <Pt>[];
    final covered = hr.length < 2 ? 0 : ((hr.last.t - hr.first.t) / 60).round();
    final profile = context.read<ProfileController>().profile;
    final all = context.read<WorkoutsController>().workouts;
    final load = workoutLoad(
      w,
      _series,
      maxHrFor(profile, all, w.start),
      restHr: restingHrFor(profile),
    );
    final found = hr.isEmpty ? l.wd_history_none : l.wd_history_found(covered.clamp(1, 1 << 20), w.duration.inMinutes);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text('$found ${l.wd_load_now(load.round())}')));
  }

  /// Asks Health Connect for the route of an imported workout.
  Future<void> _loadRoute(Workout w) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _routing = true);
    final flat = await HealthConnect.route(w.healthId);
    final track = flat == null ? null : GpsTrack.fromHealth(flat, w.start);
    if (track != null && !track.isEmpty) await WorkoutSeriesStore.saveTrack(w.id, track);
    if (!mounted) return;
    setState(() {
      _routing = false;
      if (track != null && !track.isEmpty) _track = track;
    });
    if (track == null || track.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.wd_route_none)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<WorkoutsController>();
    final w = controller.workouts.where((w) => w.id == widget.workoutId).firstOrNull;
    if (w == null) return const Scaffold();
    final profile = context.watch<ProfileController>().profile;
    final maxHr = maxHrFor(profile, controller.workouts, w.start);
    final s = _series ?? const WorkoutSeries();
    final length = w.duration.inSeconds.toDouble();
    final restHr = zoneRestHrFor(profile);
    final load = workoutLoad(w, s, maxHr, restHr: restingHrFor(profile));
    final level = loadLevelOf(load);

    final hrStats = statsOf(s.hr);
    final pace = s.paceCourse;
    final speed = s.speedCourse;
    final cadence = s.cadenceCourse;
    final power = statsOf(s.power);
    final spo2 = statsOf(s.spo2);
    final meters = w.meters ?? s.totalMeters;
    final avgHr = w.avgHr?.toDouble() ?? hrStats.avg;
    final maxHrSeen = w.maxHr?.toDouble() ?? hrStats.max;
    final foot = showsPace(w.sport);
    final speedStats = statsOf(speed);
    final avgPace = meters != null && meters > 0 ? length / 60 / (meters / 1000) : null;
    // The fastest kilometre; without a distance course the fast end of
    // the pace course, never slower than the average.
    final paceSorted = [for (final p in pace) p.v]..sort();
    final fromCourse = paceSorted.isEmpty ? null : paceSorted[(paceSorted.length * 0.05).floor()];
    final bestPace =
        s.bestPace ?? (fromCourse != null && (avgPace == null || fromCourse <= avgPace) ? fromCourse : null);
    final cad = statsOf(cadence);
    final steps = w.steps ?? s.steps.lastOrNull?.v.round();
    final climb = w.elevation ?? s.elevation.lastOrNull?.v;

    final tiles = <(String, String)>[
      if (meters != null && meters > 0) (l.workout_distance, formatKm(meters)),
      (l.wd_time, formatClock(w.duration)),
      if (foot && avgPace != null) (l.wd_avg_pace, formatPace(avgPace)),
      if (!foot && meters != null && meters > 0)
        (
          l.wd_avg_speed,
          '${(meters / 1000 / (length / 3600)).toStringAsFixed(1)} km/h',
        ),
      if (foot && bestPace != null) (l.wd_best_pace, formatPace(bestPace)),
      if (!foot && speedStats.max != null) (l.wd_max_speed, '${(speedStats.max! * 3.6).toStringAsFixed(1)} km/h'),
      if (climb != null && climb > 0) (l.workout_elevation, '${climb.round()} m'),
      if (steps != null && steps > 0) (l.workout_steps, '$steps'),
      if (cad.avg != null) (l.wd_cadence, '${cad.avg!.round()} spm'),
      if (avgHr != null) (l.wd_avg_hr, '${avgHr.round()} bpm'),
      if (maxHrSeen != null) (l.wd_max_hr, '${maxHrSeen.round()} bpm'),
      if (w.kcal != null) (l.workout_kcal, '${w.kcal!.round()} kcal'),
      if (power.avg != null) (l.wd_power, '${power.avg!.round()} W'),
      if (spo2.avg != null) (l.wd_spo2, '${spo2.avg!.round()} %'),
      if (s.rmssd != null) (l.wd_hrv, '${s.rmssd!.round()} ms'),
    ];

    List<(double, double)> pts(List<Pt> l) => [for (final p in l) (p.t, p.v)];
    final splits = w.sport.has(SportMetric.distance) ? s.splits() : const <KmSplit>[];
    final hasCourse =
        s.hr.isNotEmpty ||
        s.rr.isNotEmpty ||
        pace.isNotEmpty ||
        cadence.isNotEmpty ||
        s.power.isNotEmpty ||
        s.spo2.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(w.title.isNotEmpty ? w.title : sportLabel(context, w.sport)),
        actions: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: l.wd_history_load,
              onPressed: _lookUp,
              icon: const Icon(LucideIcons.refreshCw),
            ),
          IconButton(
            tooltip: l.edit,
            onPressed: () => AppNavigator.push(WorkoutFormPage(workout: w)),
            icon: const Icon(LucideIcons.pencil),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          _Header(workout: w),
          const SizedBox(height: 12),
          _StatGrid(tiles: tiles),
          const SizedBox(height: 12),
          if (_track case final track?)
            TrackerSection(
              title: l.wd_map,
              child: RouteMapCard(
                track: track,
                start: w.start,
                title: w.title.isNotEmpty ? w.title : sportLabel(context, w.sport),
              ),
            )
          else if (w.healthId.isNotEmpty && w.sport.gps && !_loading)
            TrackerSection(
              title: l.wd_map,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _routing
                    ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(LucideIcons.map),
                title: Text(l.wd_route_load),
                subtitle: Text(l.wd_route_load_sub),
                onTap: _routing ? null : () => _loadRoute(w),
              ),
            ),
          TrackerSection(
            title: l.wd_load,
            subtitle: l.wd_load_sub,
            trailing: _LoadBadge(load: load, level: level),
            child: s.hr.length >= 5
                ? _Zones(
                    zones: s.zones(maxHr, restHr: restHr),
                    maxHr: maxHr,
                    restHr: restHr,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        w.avgHr != null ? l.wd_zones_none : l.wd_load_estimated,
                        style: TextStyle(fontSize: 12.5, color: context.tokens.muted),
                      ),
                      if (!w.end.isAfter(DateTime.now()) && !_loading) ...[
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          key: const ValueKey('wd-history'),
                          onPressed: () => _lookUp(),
                          icon: const Icon(LucideIcons.history, size: 16),
                          label: Text(l.wd_history_load),
                        ),
                      ],
                    ],
                  ),
          ),
          if (w.sport == Sport.running && hasCourse)
            _RunTrained(
              analysis: analyzeRun(w, s, maxHr, restingHrFor(profile)),
              color: workoutColor,
            ),
          if (!hasCourse)
            TrackerSection(
              title: l.wd_no_course,
              child: Text(
                l.wd_no_course_sub,
                style: TextStyle(fontSize: 13, color: context.tokens.muted),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.moveHorizontal, size: 14, color: context.tokens.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l.wd_hint_drag,
                      style: TextStyle(fontSize: 12, color: context.tokens.muted),
                    ),
                  ),
                ],
              ),
            ),
          if (s.hr.isNotEmpty)
            TrackerSection(
              title: l.wd_hr_chart,
              subtitle: hrStats.avg == null ? null : 'Ø ${hrStats.avg!.round()} · max ${hrStats.max!.round()} bpm',
              child: CourseChart(
                points: pts(s.hr),
                length: length,
                color: hrColor,
                cursor: _cursor,
                format: (v) => '${v.round()}',
                bands: [
                  for (var i = 0; i < 5; i++)
                    (
                      zoneBpm(0.5 + i * 0.1, maxHr, restHr: restHr),
                      i == 4 ? maxHr * 1.1 : zoneBpm(0.6 + i * 0.1, maxHr, restHr: restHr),
                      hrZoneColors[i + 1],
                    ),
                ],
              ),
            ),
          if (s.hrvCourse() case final hrv when hrv.length >= 3)
            TrackerSection(
              title: l.wd_hrv_chart,
              subtitle: l.wd_hrv_sub(s.rmssd?.round() ?? 0),
              child: CourseChart(
                points: pts(hrv),
                length: length,
                color: const Color(0xFFBF5AF2),
                cursor: _cursor,
                zero: true,
                format: (v) => '${v.round()}',
              ),
            ),
          if (foot && pace.isNotEmpty)
            TrackerSection(
              title: l.wd_pace_chart,
              subtitle: avgPace == null ? null : 'Ø ${formatPace(avgPace)}',
              child: CourseChart(
                points: pts(pace),
                length: length,
                color: _paceColor,
                cursor: _cursor,
                invert: true,
                format: (v) => formatPace(v).replaceAll(' /km', ''),
              ),
            ),
          if (!foot && speed.isNotEmpty)
            TrackerSection(
              title: l.wd_speed_chart,
              subtitle: speedStats.avg == null ? null : 'Ø ${(speedStats.avg! * 3.6).toStringAsFixed(1)} km/h',
              child: CourseChart(
                points: [for (final p in speed) (p.t, p.v * 3.6)],
                length: length,
                color: _paceColor,
                cursor: _cursor,
                zero: true,
                format: (v) => v.toStringAsFixed(v < 10 ? 1 : 0),
              ),
            ),
          if (cadence.isNotEmpty)
            TrackerSection(
              title: l.wd_cadence_chart,
              subtitle: l.wd_cadence_sub(cad.avg!.round()),
              child: CourseChart(
                points: pts(cadence),
                length: length,
                color: _cadenceColor,
                cursor: _cursor,
                format: (v) => '${v.round()}',
              ),
            ),
          if (s.bikeCadence.isNotEmpty)
            TrackerSection(
              title: l.wd_bike_cadence,
              subtitle: 'Ø ${statsOf(s.bikeCadence).avg!.round()} rpm',
              child: CourseChart(
                points: pts(s.bikeCadence),
                length: length,
                color: _cadenceColor,
                cursor: _cursor,
                format: (v) => '${v.round()}',
              ),
            ),
          if (s.power.isNotEmpty)
            TrackerSection(
              title: l.wd_power,
              subtitle: 'Ø ${power.avg!.round()} · max ${power.max!.round()} W',
              child: CourseChart(
                points: pts(smooth(s.power, 10)),
                length: length,
                color: _powerColor,
                cursor: _cursor,
                zero: true,
                format: (v) => '${v.round()}',
              ),
            ),
          if (s.spo2.isNotEmpty)
            TrackerSection(
              title: l.wd_spo2,
              subtitle: 'Ø ${spo2.avg!.round()} · min ${spo2.min!.round()} %',
              child: CourseChart(
                points: pts(s.spo2),
                length: length,
                color: _spo2Color,
                cursor: _cursor,
                format: (v) => '${v.round()}',
                guides: [
                  (value: 90, label: '90', color: zoneColors[3]),
                ],
              ),
            ),
          if (s.altitude.length > 2)
            TrackerSection(
              title: l.wd_altitude_chart,
              subtitle: [
                '${statsOf(s.altitude).min!.round()}–${statsOf(s.altitude).max!.round()} m',
                if (climb != null && climb > 0) '↑ ${climb.round()} m',
              ].join(' · '),
              child: CourseChart(
                points: pts(s.altitude),
                length: length,
                color: _climbColor,
                cursor: _cursor,
                format: (v) => '${v.round()}',
              ),
            )
          else if (s.elevation.length > 2 && s.elevation.last.v > 0)
            TrackerSection(
              title: l.wd_climb_chart,
              subtitle: '${s.elevation.last.v.round()} m',
              child: CourseChart(
                points: pts(s.elevation),
                length: length,
                color: _climbColor,
                cursor: _cursor,
                zero: true,
                format: (v) => '${v.round()}',
              ),
            ),
          if (splits.length >= 2)
            TrackerSection(
              title: l.wd_splits,
              child: _Splits(splits: splits, foot: foot),
            ),
          if (w.notes.isNotEmpty) TrackerSection(title: l.workout_notes, child: Text(w.notes)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final locale = Localizations.localeOf(context).toString();
    final day = DateFormat.yMMMMEEEEd(locale).format(w.start);
    final from = DateFormat.Hm(locale).format(w.start);
    final to = DateFormat.Hm(locale).format(w.end);
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: workoutColor.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(w.sport.icon, color: workoutColor, size: 26),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sportLabel(context, w.sport),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              Text(
                '$day · $from–$to',
                style: TextStyle(fontSize: 12.5, color: context.tokens.muted),
              ),
              Text(
                sourceLabel(context, w),
                style: TextStyle(fontSize: 12, color: context.tokens.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.tiles});

  final List<(String, String)> tiles;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth / 3;
          return Wrap(
            runSpacing: 14,
            children: [
              for (final (label, value) in tiles)
                SizedBox(
                  width: width,
                  child: Column(
                    children: [
                      FittedBox(
                        child: Text(
                          value,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _LoadBadge extends StatelessWidget {
  const _LoadBadge({required this.load, required this.level});

  final double load;
  final LoadLevel level;

  @override
  Widget build(BuildContext context) {
    final color = loadColor(level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '${load.round()} · ${loadName(context, level)}',
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13),
      ),
    );
  }
}

class _Zones extends StatelessWidget {
  const _Zones({required this.zones, required this.maxHr, required this.restHr});

  final List<double> zones;
  final int maxHr;
  final int restHr;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final total = zones.fold(0.0, (a, b) => a + b);
    final most = zones.reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 5; i >= 0; i--)
          if (i > 0 || zones[0] > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Z$i ${zoneName(context, i)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        // The zone's bpm, as worked out from the profile.
                        Text(
                          switch (i) {
                            0 => '< ${zoneRange(1, maxHr, restHr).$1}',
                            5 => '≥ ${zoneRange(5, maxHr, restHr).$1}',
                            _ => '${zoneRange(i, maxHr, restHr).$1}–${zoneRange(i, maxHr, restHr).$2}',
                          },
                          style: TextStyle(fontSize: 10.5, color: context.tokens.muted),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 14,
                          width: most <= 0 ? 0 : math.max(3, box.maxWidth * zones[i] / most),
                          decoration: BoxDecoration(
                            color: hrZoneColors[i],
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 78,
                    child: Text(
                      '${(zones[i] / 60).round()} min · ${total <= 0 ? 0 : (zones[i] / total * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 6),
        Text(
          restHr > 0 && maxHr > restHr + 20 ? l.wd_zones_sub_reserve(maxHr, restHr) : l.wd_zones_sub(maxHr),
          style: TextStyle(fontSize: 11.5, color: context.tokens.muted),
        ),
      ],
    );
  }
}

class _Splits extends StatelessWidget {
  const _Splits({required this.splits, required this.foot});

  final List<KmSplit> splits;
  final bool foot;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final full = [
      for (final s in splits)
        if (s.meters >= 999) s,
    ];
    final fastest = full.isEmpty ? null : full.map((s) => s.paceMinPerKm).reduce((a, b) => math.min(a, b));
    final slowest = full.isEmpty ? null : full.map((s) => s.paceMinPerKm).reduce((a, b) => math.max(a, b));
    final head = TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w600);
    return Column(
      children: [
        Row(
          children: [
            SizedBox(width: 44, child: Text(l.wd_split_km, style: head)),
            SizedBox(
              width: 70,
              child: Text(foot ? l.workout_pace : l.workout_speed, style: head),
            ),
            const Expanded(child: SizedBox()),
            SizedBox(
              width: 48,
              child: Text(l.wd_split_hr, textAlign: TextAlign.right, style: head),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final s in splits)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    s.meters >= 999 ? '${s.index}' : (s.meters / 1000).toStringAsFixed(2),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 70,
                  child: Text(
                    foot ? formatPace(s.paceMinPerKm).replaceAll(' /km', '') : s.speedKmh.toStringAsFixed(1),
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      // Faster splits get longer bars.
                      final f = fastest == null || slowest == null || slowest == fastest
                          ? 0.8
                          : 0.35 + 0.65 * (slowest - s.paceMinPerKm) / (slowest - fastest);
                      final best = s.meters >= 999 && s.paceMinPerKm == fastest;
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 12,
                          width: box.maxWidth * f.clamp(0.1, 1.0),
                          decoration: BoxDecoration(
                            color: _paceColor.withValues(alpha: best ? 1 : 0.55),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    s.avgHr == null ? '–' : '${s.avgHr!.round()}',
                    textAlign: TextAlign.right,
                    style: TextStyle(color: muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

void openWorkout(Workout w) => unawaited(AppNavigator.push(WorkoutDetailPage(workoutId: w.id)));

/// Formats a whole number of minutes as "1 h 05" or "45 min".
String minutesLabel(BuildContext context, double minutes) => formatDuration(
  Duration(minutes: minutes.round()),
);

/// What a run trained, with the reasons: the time in each intensity, the
/// repeats, the halves and how steady the heart stayed.
class _RunTrained extends StatelessWidget {
  const _RunTrained({required this.analysis, required this.color});

  final RunAnalysis analysis;
  final Color color;

  static const _bandColors = [Color(0xFF34C07A), Color(0xFFF2C14B), Color(0xFFF2803A), Color(0xFFE5484D)];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = analysis;
    final muted = context.tokens.muted;
    final (name, about) = switch (a.type) {
      RunType.recovery => (l.run_recovery, l.run_recovery_sub),
      RunType.easy => (l.run_easy, l.run_easy_sub),
      RunType.long => (l.run_long, l.run_long_sub),
      RunType.steady => (l.run_steady, l.run_steady_sub),
      RunType.tempo => (l.run_tempo, l.run_tempo_sub),
      RunType.threshold => (l.run_threshold, l.run_threshold_sub),
      RunType.intervals => (l.run_intervals, l.run_intervals_sub),
      RunType.progression => (l.run_progression, l.run_progression_sub),
    };
    final bands = [l.run_band_easy, l.run_band_tempo, l.run_band_threshold, l.run_band_max];
    String pct(double v) => '${(v.abs() * 100).round()} %';
    final lines = <(IconData, String)>[
      if (a.reps case final r?)
        (
          LucideIcons.repeat,
          l.run_reps(
            r.count,
            formatClock(Duration(seconds: r.seconds.round())),
            r.pace == null ? '' : ' · ${formatPace(r.pace!)}',
            r.restPace == null ? '' : l.run_reps_rest(formatPace(r.restPace!)),
          ),
        ),
      if (a.halfChange case final h?)
        (
          h < 0 ? LucideIcons.trendingUp : LucideIcons.trendingDown,
          h.abs() < 0.02
              ? l.run_half_even
              : h < 0
              ? l.run_half_faster(pct(h))
              : l.run_half_slower(pct(h)),
        ),
      if (a.decoupling case final d?)
        (
          LucideIcons.heartPulse,
          d < 0.05
              ? l.run_drift_good(pct(d))
              : d < 0.1
              ? l.run_drift_ok(pct(d))
              : l.run_drift_high(pct(d)),
        ),
    ];
    return TrackerSection(
      title: l.run_trained,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color),
          ),
          const SizedBox(height: 4),
          Text(about, style: TextStyle(fontSize: 13, color: muted)),
          if (a.shares case final sh?) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < 4; i++)
                      if (sh[i] > 0.005)
                        Expanded(
                          flex: (sh[i] * 1000).round(),
                          child: ColoredBox(color: _bandColors[i]),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (var i = 0; i < 4; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: _bandColors[i], shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 4),
                      Text('${bands[i]} ${pct(sh[i])}', style: TextStyle(fontSize: 12, color: muted)),
                    ],
                  ),
              ],
            ),
          ],
          for (final (icon, text) in lines) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
