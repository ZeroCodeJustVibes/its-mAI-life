// its mAI life: the Wearables tab. Everything the body's sensors measure in
// one place: the paired strap or band with all-day heart rate, the course
// of a day's heart rate, the night's sleep, steps, vitals and body readings,
// and the week's trends. Data comes from the app's own Bluetooth
// monitoring and from Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/sensor_widgets.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/features/wearables/widgets/data_sources.dart';
import 'package:its_mai_life/services/health_sync.dart';

const heartColor = Color(0xFFFF375F);
const sleepColor = Color(0xFF5E5CE6);
const stepsColor = Color(0xFF30D158);
const hrvColor = Color(0xFF7E57C2);

/// Starts the monitoring service again if it is wanted and the system or
/// an update stopped it.
Future<void> resumeMonitoring(BuildContext context) async {
  if (!WearableSync.monitoring) return;
  final l = context.l10n;
  final address = context.read<WorkoutsController>().prefs.sensorAddress;
  // A band measures by itself and is read when the app opens.
  if (address.isEmpty || BandSync.isBand(address) || await HrSensor.monitorActive()) return;
  await HrSensor.monitorStart(
    address,
    title: l.wear_monitor_title,
    waiting: l.sensor_connecting,
  );
}

class WearablesPage extends StatefulWidget {
  const WearablesPage({super.key});

  @override
  State<WearablesPage> createState() => _WearablesPageState();
}

class _WearablesPageState extends State<WearablesPage> {
  DateTime _day = AppClock.today();
  Timer? _poll;
  SensorState? _live;
  final _cursor = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await resumeMonitoring(context);
      await _load();
      if (mounted) await _refresh();
    });
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _pollLive());
    _pollLive();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _cursor.dispose();
    super.dispose();
  }

  Future<void> _pollLive() async {
    if (!WearableSync.monitoring && !_recording) {
      if (_live != null && mounted) setState(() => _live = null);
      return;
    }
    final s = await HrSensor.state();
    if (mounted) setState(() => _live = s);
  }

  bool get _recording => context.read<WorkoutRecorder>().isRecording;

  Future<void> _refresh() async {
    await WearableSync.refresh(
      context.read<HabitsController>(),
      workouts: context.read<WorkoutsController>(),
    );
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    await HrMinutes.load(_day);
    if (mounted) setState(() {});
  }

  void _moveDay(int by) {
    final next = _day.addDays(by);
    if (next.isAfter(AppClock.today())) return;
    setState(() => _day = next);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.wear_title),
        actions: [
          ValueListenableBuilder(
            valueListenable: WearableSync.busy,
            builder: (context, busy, _) => busy
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: l.wear_sync,
                    onPressed: _refresh,
                    icon: const Icon(LucideIcons.refreshCw),
                  ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          HrMinutes.revision,
          Measurements.revision,
          SleepNights.revision,
        ]),
        builder: (context, _) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
            children: [
              DataSourcesCard(
                onChanged: () {
                  unawaited(_pollLive());
                  unawaited(_refresh());
                },
              ),
              if (_live case final live? when live.connected || WearableSync.monitoring)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: LiveHeart(sensor: live),
                ),
              _DayPicker(day: _day, onMove: _moveDay),
              const SizedBox(height: 8),
              _HeartDay(day: _day, cursor: _cursor),
              _SleepNight(day: _day),
              _StrapScores(day: _day),
              _DayTiles(day: _day),
              const _Metrics(),
              _Week(day: _day),
              const _Storage(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  l.wear_help,
                  style: TextStyle(fontSize: 12, color: context.tokens.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayPicker extends StatelessWidget {
  const _DayPicker({required this.day, required this.onMove});

  final DateTime day;
  final void Function(int) onMove;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final label = day == today ? l.today : DateFormat.MMMEd(Localizations.localeOf(context).toString()).format(day);
    return Row(
      children: [
        IconButton(
          tooltip: l.wear_prev_day,
          onPressed: () => onMove(-1),
          icon: const Icon(LucideIcons.chevronLeft),
        ),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ),
        IconButton(
          tooltip: l.wear_next_day,
          onPressed: day == today ? null : () => onMove(1),
          icon: const Icon(LucideIcons.chevronRight),
        ),
      ],
    );
  }
}

String _hm(BuildContext context, double seconds) {
  final s = seconds.round().clamp(0, 86400);
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  return '$h:${m.toString().padLeft(2, '0')}';
}

String? _heartHabit(BuildContext context, String special) =>
    context.read<HabitsController>().habits.where((h) => h.special == special && !h.isArchived).firstOrNull?.id;

class _HeartDay extends StatelessWidget {
  const _HeartDay({required this.day, required this.cursor});

  final DateTime day;
  final ValueNotifier<double?> cursor;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final course = HrMinutes.course(day);
    final stats = statsOfMinutes(course, own: HrMinutes.own(day).length);
    final summary = HeartDays.on(day);
    final habit = _heartHabit(context, 'heart');
    String bpm(int? v) => v == null ? '–' : '$v';
    final min = stats?.min ?? summary?.min;
    final max = stats?.max ?? summary?.max;
    final resting = summary?.resting ?? stats?.resting;
    final hrv = summary?.hrv ?? stats?.hrv;
    return TrackerSection(
      title: l.wear_hr_day,
      subtitle: stats == null ? null : l.wear_coverage(stats.minutes, stats.ownMinutes),
      trailing: habit == null
          ? null
          : IconButton(
              tooltip: l.wear_open_tracker,
              onPressed: () => AppNavigator.push(HeartTrackerPage(habitId: habit)),
              icon: const Icon(LucideIcons.chevronRight),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: bpm(resting),
                label: l.heart_resting,
                color: heartColor,
                strong: true,
                onTap: () => _open(HealthMetric.resting),
              ),
              TrackerStat(
                value: bpm(min),
                label: l.heart_lowest,
                color: heartColor,
                onTap: () => _open(HealthMetric.heartAvg),
              ),
              TrackerStat(
                value: bpm(stats?.avg ?? summary?.avg),
                label: l.heart_mean,
                color: heartColor,
                onTap: () => _open(HealthMetric.heartAvg),
              ),
              TrackerStat(
                value: bpm(max),
                label: l.heart_highest,
                color: heartColor,
                onTap: () => _open(HealthMetric.maxHr),
              ),
              TrackerStat(
                value: hrv == null ? '–' : '${hrv.round()}',
                label: l.heart_hrv,
                color: const Color(0xFF7E57C2),
                onTap: () => _open(HealthMetric.hrv),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (course.length < 2)
            Text(
              l.wear_hr_none,
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            )
          else
            CourseChart(
              points: [for (final m in course) (m.minute * 60.0, m.avg)],
              length: 86400,
              color: heartColor,
              cursor: cursor,
              format: (v) => '${v.round()} bpm',
              timeLabel: (s) => _hm(context, s),
              gap: 20 * 60,
              height: 170,
              guides: [
                if (resting != null)
                  (value: resting.toDouble(), label: l.heart_resting, color: const Color(0xFF30D158)),
              ],
            ),
        ],
      ),
    );
  }
}

void _open(HealthMetric metric) => AppNavigator.push(MetricPage(metric: metric));

String _duration(int minutes) => '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';

class _SleepNight extends StatelessWidget {
  const _SleepNight({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final night = SleepNights.on(day);
    final habit = _heartHabit(context, 'sleep');
    final vitals = vitalsNights.on(day);
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String time(DateTime t) => use24 ? DateFormat.Hm().format(t) : DateFormat.jm().format(t);
    return TrackerSection(
      title: l.wear_sleep,
      subtitle: night == null ? null : '${_duration(night.asleepMinutes)} · ${time(night.start)}–${time(night.end)}',
      trailing: habit == null
          ? null
          : IconButton(
              tooltip: l.wear_open_tracker,
              onPressed: () => AppNavigator.push(SleepTrackerPage(habitId: habit)),
              icon: const Icon(LucideIcons.chevronRight),
            ),
      child: night == null
          ? Text(
              l.wear_sleep_none,
              style: TextStyle(fontSize: 13, color: context.tokens.muted),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (night.hasStages) ...[
                  Hypnogram(night: night, color: sleepColor),
                  const SizedBox(height: 10),
                ],
                TrackerStats(
                  children: [
                    if (night.hasStages) ...[
                      TrackerStat(
                        value: _duration(night.deepMinutes),
                        label: l.sleep_stage_deep,
                        color: sleepColor,
                        onTap: () => _open(HealthMetric.sleep),
                      ),
                      TrackerStat(
                        value: _duration(night.remMinutes),
                        label: l.sleep_stage_rem,
                        color: sleepColor,
                        onTap: () => _open(HealthMetric.sleep),
                      ),
                    ],
                    TrackerStat(
                      value: '${(night.efficiency * 100).round()} %',
                      label: l.wear_efficiency,
                      color: sleepColor,
                      onTap: () => _open(HealthMetric.sleep),
                    ),
                    if (vitals?.spo2 != null)
                      TrackerStat(
                        value: '${vitals!.spo2!.round()} %',
                        label: 'SpO₂',
                        color: const Color(0xFF64D2FF),
                        onTap: () => _open(HealthMetric.spo2),
                      ),
                    if (vitals?.breathing != null)
                      TrackerStat(
                        value: vitals!.breathing!.toStringAsFixed(1),
                        label: l.wear_breathing,
                        color: const Color(0xFF64D2FF),
                        onTap: () => _open(HealthMetric.breathing),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// What the Helio Strap works out for the day: readiness, sleep score,
/// stress, PAI, skin temperature and the day's highest heart rate.
class _StrapScores extends StatelessWidget {
  const _StrapScores({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = strapDays.on(day);
    final vitals = vitalsNights.on(day);
    if (d == null) return const SizedBox.shrink();
    const calm = Color(0xFF64D2FF);
    const load = Color(0xFFFF9F0A);
    final tiles = <(IconData, String, String, Color, HealthMetric?)>[
      if (d.readiness case final r?)
        (LucideIcons.batteryCharging, '$r', l.helio_readiness, const Color(0xFF30D158), HealthMetric.readiness),
      if (d.sleepScore case final s?)
        (LucideIcons.moon, '$s', l.helio_sleep_score, sleepColor, HealthMetric.sleepScore),
      if (d.stress case final s?) (LucideIcons.activity, '$s', l.helio_stress_avg, load, HealthMetric.stress),
      if (d.stressMax case final s?) (LucideIcons.zap, '$s', l.wear_stress_peak, load, HealthMetric.stress),
      if (d.pai case final p?) (LucideIcons.heartPulse, '${p.round()}', 'PAI', heartColor, HealthMetric.pai),
      if (d.paiTotal case final p?)
        (LucideIcons.calendarDays, '${p.round()}', l.wear_pai_week, heartColor, HealthMetric.pai),
      if (d.skin case final t?)
        (LucideIcons.thermometer, '${t.toStringAsFixed(1)} °C', l.helio_skin, calm, HealthMetric.skin),
      if (d.maxHr case final m?) (LucideIcons.trendingUp, '$m', l.wear_max_hr, heartColor, HealthMetric.maxHr),
      if (vitals?.spo2Min case final m?)
        (LucideIcons.droplet, '${m.round()} %', l.wear_spo2_low, calm, HealthMetric.spo2),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return TrackerSection(
      title: l.wear_strap,
      child: _TileGrid(tiles: tiles),
    );
  }
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles});

  final List<(IconData, String, String, Color, HealthMetric?)> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - 16) / 3;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (icon, value, label, color, metric) in tiles)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: metric == null ? null : () => _open(metric),
              child: Container(
                width: w,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Icon(icon, size: 18, color: color),
                    const SizedBox(height: 4),
                    FittedBox(
                      child: Text(
                        value,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: context.tokens.muted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _DayTiles extends StatelessWidget {
  const _DayTiles({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final steps = stepDays.on(day);
    final activity = activityDays.on(day);
    final weight = Measurements.latest(MeasureType.weight);
    final vo2 = Measurements.latest(MeasureType.vo2max);
    final recovery = recoveryOn(context, day);
    final tiles = <(IconData, String, String, Color, HealthMetric?)>[
      (
        LucideIcons.footprints,
        steps == null ? '–' : NumberFormat.decimalPattern().format(steps),
        l.wear_steps,
        stepsColor,
        HealthMetric.steps,
      ),
      if (activity?.meters != null)
        (LucideIcons.route, '${(activity!.meters! / 1000).toStringAsFixed(1)} km', l.wear_distance, stepsColor, null),
      if (activity?.kcal != null)
        (LucideIcons.flame, '${activity!.kcal!.round()} kcal', l.wear_energy, const Color(0xFFFF9F0A), null),
      if (activity?.floors != null)
        (LucideIcons.trendingUp, '${activity!.floors!.round()}', l.wear_floors, stepsColor, null),
      if (recovery != null)
        (LucideIcons.batteryCharging, '${recovery.score}', l.recovery_title, recoveryColor(recovery.level), null),
      if (weight != null)
        (
          LucideIcons.scale,
          '${weight.value.toStringAsFixed(1)} kg',
          l.wear_weight,
          const Color(0xFF0A84FF),
          HealthMetric.weight,
        ),
      if (vo2 != null)
        (LucideIcons.wind, vo2.value.toStringAsFixed(1), 'VO₂max', const Color(0xFF0A84FF), HealthMetric.vo2max),
    ];
    return TrackerSection(
      title: l.wear_body,
      child: _TileGrid(tiles: tiles),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final profile = context.watch<ProfileController>().profile;
    final first = day.addDays(-6);
    final days = [for (var i = 0; i < 7; i++) first.addDays(i)];
    final steps = stepDays.all();
    final nights = SleepNights.all();
    final heart = HeartDays.all();
    final strap = strapDays.all();
    final restingValues = [for (final d in days) heart[d.dayKey]?.resting?.toDouble()];
    final hrvValues = [for (final d in days) heart[d.dayKey]?.hrv];
    final readiness = [for (final d in days) strap[d.dayKey]?.readiness?.toDouble()];
    final stress = [for (final d in days) strap[d.dayKey]?.stress?.toDouble()];
    final stepValues = [for (final d in days) steps[d.dayKey]?.toDouble()];
    final sleepValues = [
      for (final d in days)
        if (nights[d.dayKey] case final n?) n.asleepMinutes / 60 else null,
    ];
    final ranges = <RangePoint?>[
      for (final d in days)
        if (heart[d.dayKey] case final h? when h.hasRange)
          (low: h.min!.toDouble(), high: h.max!.toDouble(), mid: (h.resting ?? h.avg)?.toDouble())
        else
          null,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stepValues.any((v) => v != null))
          TrackerSection(
            title: l.wear_week_steps,
            child: GoalBarChart(
              values: stepValues,
              firstDay: first,
              color: stepsColor,
              goal: profile.stepGoal.toDouble(),
              goalLabel: NumberFormat.compact().format(profile.stepGoal),
              height: 140,
            ),
          ),
        if (sleepValues.any((v) => v != null))
          TrackerSection(
            title: l.wear_week_sleep,
            child: GoalBarChart(
              values: sleepValues,
              firstDay: first,
              color: sleepColor,
              goal: profile.sleepGoalMinutes / 60,
              goalLabel: _duration(profile.sleepGoalMinutes),
              label: (v) => v.toStringAsFixed(v < 10 ? 1 : 0),
              height: 140,
            ),
          ),
        if (ranges.any((r) => r != null))
          TrackerSection(
            title: l.wear_week_heart,
            subtitle: l.heart_range_chart_sub,
            child: RangeBarChart(points: ranges, firstDay: first, color: heartColor, height: 160),
          ),
        if (restingValues.any((v) => v != null) || hrvValues.any((v) => v != null))
          TrackerSection(
            title: l.wear_week_vitals,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (restingValues.any((v) => v != null)) ...[
                  _ChartLabel(text: '${l.heart_resting} · bpm', color: heartColor),
                  LineSeriesChart(values: restingValues, firstDay: first, color: heartColor, height: 110, bridge: true),
                ],
                if (hrvValues.any((v) => v != null)) ...[
                  const SizedBox(height: 8),
                  _ChartLabel(text: '${l.heart_hrv} · ms', color: hrvColor),
                  LineSeriesChart(values: hrvValues, firstDay: first, color: hrvColor, height: 110, bridge: true),
                ],
              ],
            ),
          ),
        if (readiness.any((v) => v != null) || stress.any((v) => v != null))
          TrackerSection(
            title: l.wear_week_strap,
            subtitle: '${l.helio_readiness} · ${l.helio_stress_avg}',
            child: LineSeriesChart(
              values: readiness,
              secondary: stress,
              firstDay: first,
              color: const Color(0xFF30D158),
              height: 130,
              bridge: true,
            ),
          ),
      ],
    );
  }
}

/// Every health value with data, each opening its page over time.
class _Metrics extends StatelessWidget {
  const _Metrics();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final rows = [
      for (final m in HealthMetric.values)
        if (m.latest() case final v?) (m, v.$2),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return TrackerSection(
      title: l.metric_all,
      subtitle: l.metric_all_sub,
      child: Column(
        children: [
          for (final (m, v) in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: m.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(m.icon, size: 18, color: m.color),
              ),
              title: Text(m.title(context), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(m.format(v), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 4),
                  Icon(LucideIcons.chevronRight, size: 18, color: context.tokens.muted),
                ],
              ),
              onTap: () => _open(m),
            ),
        ],
      ),
    );
  }
}

class _ChartLabel extends StatelessWidget {
  const _ChartLabel({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
    ),
  );
}

/// How much the health database keeps.
class _Storage extends StatelessWidget {
  const _Storage();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: HealthDb.revision,
    builder: (context, _, _) => FutureBuilder(
      future: HealthDb.size(),
      builder: (context, snap) {
        final s = snap.data;
        if (s == null || s.days + s.records == 0) return const SizedBox.shrink();
        final kb = s.bytes / 1024;
        final size = kb < 1024 ? '${kb.toStringAsFixed(0)} KB' : '${(kb / 1024).toStringAsFixed(1)} MB';
        return Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: Row(
            children: [
              Icon(LucideIcons.database, size: 14, color: context.tokens.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.l10n.wear_storage(s.days, s.records, size),
                  style: TextStyle(fontSize: 12, color: context.tokens.muted),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
