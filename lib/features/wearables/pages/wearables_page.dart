// its mAI life: the Wearables tab. Everything the body's sensors measure in
// one place: the paired strap or band with all-day heart rate, the course
// of a day's heart rate, the night's sleep, steps, vitals and body readings,
// and the week's trends. Data comes from the app's own Bluetooth
// monitoring and from Health Connect.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/resting_hr.dart';
import 'package:its_mai_life/features/special/data/workout.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/sensor_widgets.dart';
import 'package:its_mai_life/features/trackers/data/energy.dart';
import 'package:its_mai_life/features/trackers/data/heart_health.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/recovery.dart';
import 'package:its_mai_life/features/trackers/data/sleep_debt.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/heart_tracker_page.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/recovery_card.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';
import 'package:its_mai_life/features/wearables/pages/strap_day_page.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/features/wearables/widgets/data_sources.dart';
import 'package:its_mai_life/features/wearables/widgets/energy_card.dart';
import 'package:its_mai_life/features/wearables/widgets/heart_health_card.dart';
import 'package:its_mai_life/features/wearables/widgets/illness_card.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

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
          HealthDb.revision,
        ]),
        builder: (context, _) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
            children: [
              if (_live case final live? when live.connected || WearableSync.monitoring)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: LiveHeart(sensor: live),
                ),
              _Header(
                l.wear_section_day,
                trailing: _DayPicker(day: _day, onMove: _moveDay),
              ),
              _Glance(day: _day),
              IllnessCard(day: _day),
              EnergyCard(day: _day),
              _HeartDay(day: _day, cursor: _cursor),
              _SleepNight(day: _day),
              _WeekCard(day: _day),
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(LucideIcons.chartSpline),
                  title: Text(l.strap_day_title),
                  subtitle: Text(l.strap_day_open_sub),
                  trailing: const Icon(LucideIcons.chevronRight, size: 18),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => StrapDayPage(day: _day))),
                ),
              ),
              const HeartHealthCard(),
              _Header(l.wear_section_devices),
              DataSourcesCard(
                onChanged: () {
                  unawaited(_pollLive());
                  unawaited(_refresh());
                },
              ),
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
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l.wear_prev_day,
          visualDensity: VisualDensity.compact,
          onPressed: () => onMove(-1),
          icon: const Icon(LucideIcons.chevronLeft, size: 20),
        ),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        IconButton(
          tooltip: l.wear_next_day,
          visualDensity: VisualDensity.compact,
          onPressed: day == today ? null : () => onMove(1),
          icon: const Icon(LucideIcons.chevronRight, size: 20),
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

/// A quiet label above a group of cards.
class _Header extends StatelessWidget {
  const _Header(this.label, {this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 0, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: muted),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

void _open(HealthMetric metric, [DateTime? day]) => AppNavigator.push(MetricPage(metric: metric, day: day));

String _duration(int minutes) => '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h';

/// A tile: icon, value, label, color, and what a tap opens (a metric's page or a callback).
typedef _Tile = (IconData, String, String, Color, Object?);

/// The day at a glance: every value the day has, each opening its page.
class _Glance extends StatelessWidget {
  const _Glance({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final heart = HeartDays.on(day);
    final own = statsOfMinutes(HrMinutes.course(day), own: HrMinutes.own(day).length);
    final resting = heart?.resting ?? own?.resting;
    final hrv = DayFigures.hrv(day) ?? own?.hrv;
    final night = SleepNights.on(day);
    final vitals = DayFigures.vitals(day);
    final strap = strapDays.on(day);
    final stress = DayFigures.stress(day);
    final steps = stepDays.on(day);
    final activity = activityOn(day);
    final recovery = recoveryOn(context, day);
    final vo2 = HeartHealth.vo2maxOn(day, context.watch<ProfileController>().profile).value;
    const calm = Color(0xFF64D2FF);
    const load = Color(0xFFFF9F0A);
    final profile = context.watch<ProfileController>().profile;
    final sleepHabitObj = context
        .read<HabitsController>()
        .habits
        .where((h) => h.special == 'sleep' && !h.isArchived)
        .firstOrNull;
    // The strap's sleep score, else the app's own: (score, from the strap).
    final (int, bool)? sleepQuality = strap?.sleepScore != null
        ? (strap!.sleepScore!, true)
        : night == null
        ? null
        : (
            SleepQuality.of(
              night,
              sleepHabitObj == null
                  ? SleepGoals(minutes: profile.sleepGoalMinutes, bedMinute: 23 * 60, wakeMinute: 7 * 60)
                  : sleepGoalsOf(sleepHabitObj, profile),
            ).score,
            false,
          );
    final debt = SleepDebt.on(day, profile.sleepGoalMinutes)?.minutes;
    final heartHabit = _heartHabit(context, 'heart');
    final sleepHabit = _heartHabit(context, 'sleep');
    final pulse = (
      resting: resting,
      avg: heart?.avg ?? own?.avg,
      max: heart?.max ?? own?.max ?? strap?.maxHr,
    );
    String or(Object? v, String Function(Object v) f) => v == null ? '–' : f(v);
    // Always the same tiles in the same places; a value the day lacks shows a dash.
    final tiles = <_Tile>[
      (
        LucideIcons.wind,
        or(vitals?.breathing, (v) => (v as double).toStringAsFixed(1)),
        l.wear_breathing,
        calm,
        HealthMetric.breathing,
      ),
      (LucideIcons.droplet, or(vitals?.spo2, (v) => '${(v as double).round()} %'), 'SpO₂', calm, HealthMetric.spo2),
      (
        LucideIcons.thermometer,
        or(strap?.skin, (t) => '${(t as double).toStringAsFixed(1)} °C'),
        l.helio_skin,
        calm,
        HealthMetric.skin,
      ),
      (
        LucideIcons.footprints,
        or(steps, (v) => NumberFormat.decimalPattern().format(v)),
        l.wear_steps,
        stepsColor,
        HealthMetric.steps,
      ),
      (
        LucideIcons.route,
        or(activity?.meters, (m) => '${((m as double) / 1000).toStringAsFixed(1)} km'),
        l.wear_distance,
        stepsColor,
        null,
      ),
      (LucideIcons.flame, or(activity?.kcal, (k) => '${(k as double).round()} kcal'), l.wear_energy, load, null),
      (
        LucideIcons.gauge,
        or(vo2, (v) => (v as double).toStringAsFixed(1)),
        'VO₂max',
        const Color(0xFF0A84FF),
        HealthMetric.vo2max,
      ),
      (
        LucideIcons.flame,
        or(strap?.pai, (p) => '${(p as double).round()} · ${strap?.paiTotal?.round() ?? '–'}'),
        'PAI',
        heartColor,
        HealthMetric.pai,
      ),
      (LucideIcons.zap, or(stress, (s) => '$s'), l.helio_stress_avg, load, HealthMetric.stress),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _WideTile(
              key: const ValueKey('pulse-tile'),
              icon: LucideIcons.heartPulse,
              color: heartColor,
              parts: [
                (or(pulse.resting, (v) => '$v'), l.heart_resting, null),
                (or(pulse.avg, (v) => '$v'), HealthMetric.heartAvg.title(context), null),
                (or(pulse.max, (v) => '$v'), HealthMetric.maxHr.title(context), null),
                (or(hrv, (v) => '${(v as double).round()} ms'), l.heart_hrv, null),
              ],
              onTap: () => heartHabit == null
                  ? _open(HealthMetric.heartAvg, day)
                  : AppNavigator.push(HeartTrackerPage(habitId: heartHabit)),
            ),
            const SizedBox(height: 8),
            _WideTile(
              key: const ValueKey('sleep-tile'),
              icon: LucideIcons.moon,
              color: sleepColor,
              parts: [
                (or(night, (n) => _duration((n as SleepNight).asleepMinutes)), l.wear_sleep, null),
                (
                  or(sleepQuality?.$1, (v) => '$v'),
                  l.helio_sleep_score,
                  sleepQuality == null ? null : (sleepQuality.$2 ? l.wear_src_strap : l.wear_src_app),
                ),
                (
                  or(debt, (d) => (d as double) <= SleepDebt.free ? '0:00 h' : _duration(d.round())),
                  l.debt_title,
                  l.wear_src_app,
                ),
              ],
              onTap: sleepHabit == null
                  ? () => _open(HealthMetric.sleep, day)
                  : () => AppNavigator.push(SleepTrackerPage(habitId: sleepHabit)),
            ),
            const SizedBox(height: 8),
            _ScoresTile(day: day, recovery: recovery, readiness: strap?.readiness),
            const SizedBox(height: 8),
            _TileGrid(tiles: tiles, day: day),
          ],
        ),
      ),
    );
  }
}

/// Several values of one kind in one wide tile: value, label and, where it
/// helps, where it comes from.
class _WideTile extends StatelessWidget {
  const _WideTile({
    super.key,
    required this.icon,
    required this.color,
    required this.parts,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final List<(String, String, String?)> parts;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 8),
            for (final (value, label, source) in parts)
              Expanded(
                child: Column(
                  children: [
                    FittedBox(
                      child: Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    if (source != null)
                      Text(
                        source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: muted),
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

/// Recovery, the strap's readiness and energy in one tile, each saying
/// where it comes from: worked out here or read from the strap, for the
/// morning or for now.
class _ScoresTile extends StatefulWidget {
  const _ScoresTile({required this.day, required this.recovery, required this.readiness});

  final DateTime day;
  final Recovery? recovery;
  final int? readiness;

  @override
  State<_ScoresTile> createState() => _ScoresTileState();
}

class _ScoresTileState extends State<_ScoresTile> {
  Future<EnergyDay?>? _energy;
  DateTime? _for;
  int _revision = -1;

  Future<EnergyDay?> _load() {
    final profile = context.read<ProfileController>().profile;
    List<Workout> workouts;
    try {
      workouts = context.read<WorkoutsController>().workouts;
    } on ProviderNotFoundException {
      workouts = const [];
    }
    return energyOf(
      widget.day,
      maxHr: maxHrFor(profile, workouts, widget.day),
      needMinutes: profile.sleepGoalMinutes,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_for != widget.day || _revision != HrMinutes.revision.value) {
      _for = widget.day;
      _revision = HrMinutes.revision.value;
      _energy = _load();
    }
    final l = context.l10n;
    final muted = context.tokens.muted;
    final today = widget.day == AppClock.today();
    final r = widget.recovery;
    final tracker = context
        .watch<HabitsController>()
        .habits
        .where((h) => h.special == 'recovery' && !h.isArchived)
        .firstOrNull;
    Widget part(String value, String label, String source, Color color, VoidCallback? onTap) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            FittedBox(
              child: Text(
                value,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: value == '–' ? null : color),
              ),
            ),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            Text(
              source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: muted),
            ),
          ],
        ),
      ),
    );
    return FutureBuilder<EnergyDay?>(
      future: _energy,
      builder: (context, snap) {
        final energy = snap.data?.now;
        return Container(
          key: const ValueKey('scores-tile'),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF30D158).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.batteryCharging, size: 20, color: Color(0xFF30D158)),
              const SizedBox(width: 8),
              part(
                r == null ? '–' : '${r.score}',
                l.recovery_title,
                l.wear_src_app_morning,
                r == null ? muted : recoveryColor(r.level),
                tracker == null ? null : () => AppNavigator.push(RecoveryPage(habitId: tracker.id)),
              ),
              part(
                widget.readiness == null ? '–' : '${widget.readiness}',
                l.helio_readiness,
                l.wear_src_strap_morning,
                const Color(0xFF30D158),
                () => _open(HealthMetric.readiness, widget.day),
              ),
              part(
                energy == null ? '–' : '${energy.round()}',
                l.energy_title,
                today ? l.wear_src_app_now : l.wear_src_app_end,
                energyColor,
                null,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles, required this.day});

  final List<_Tile> tiles;
  final DateTime day;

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
              onTap: switch (metric) {
                final HealthMetric m => () => _open(m, day),
                final VoidCallback f => f,
                _ => null,
              },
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
                      child: Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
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

/// The day's heart rate: its course, with lowest, mean and highest.
class _HeartDay extends StatelessWidget {
  const _HeartDay({required this.day, required this.cursor});

  final DateTime day;
  final ValueNotifier<double?> cursor;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final course = HrMinutes.course(day);
    final stats = statsOfMinutes(course, own: HrMinutes.own(day).length);
    final summary = HeartDays.on(day);
    final habit = _heartHabit(context, 'heart');
    final min = stats?.min ?? summary?.min;
    final avg = stats?.avg ?? summary?.avg;
    final max = stats?.max ?? summary?.max;
    final resting = summary?.resting ?? stats?.resting;
    return TrackerSection(
      title: l.wear_hr_day,
      subtitle: avg == null ? null : l.wear_hr_range('$avg', '${min ?? '–'}', '${max ?? '–'}'),
      trailing: IconButton(
        tooltip: l.wear_open_tracker,
        onPressed: () =>
            habit == null ? _open(HealthMetric.heartAvg) : AppNavigator.push(HeartTrackerPage(habitId: habit)),
        icon: const Icon(LucideIcons.chevronRight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (course.length < 2)
            Text(l.wear_hr_none, style: TextStyle(fontSize: 13, color: muted))
          else ...[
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
            if (stats != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l.wear_coverage(stats.minutes, stats.ownMinutes),
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The night: stages, when, how long and how well.
class _SleepNight extends StatelessWidget {
  const _SleepNight({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final night = SleepNights.on(day);
    final habit = _heartHabit(context, 'sleep');
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String time(DateTime t) => use24 ? DateFormat.Hm().format(t) : DateFormat.jm().format(t);
    return TrackerSection(
      title: l.wear_sleep,
      subtitle: night == null ? null : '${_duration(night.asleepMinutes)} · ${time(night.start)}–${time(night.end)}',
      trailing: IconButton(
        tooltip: l.wear_open_tracker,
        onPressed: () =>
            habit == null ? _open(HealthMetric.sleep) : AppNavigator.push(SleepTrackerPage(habitId: habit)),
        icon: const Icon(LucideIcons.chevronRight),
      ),
      child: night == null
          ? Text(l.wear_sleep_none, style: TextStyle(fontSize: 13, color: context.tokens.muted))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (night.hasStages) ...[Hypnogram(night: night, color: sleepColor), const SizedBox(height: 10)],
                TrackerStats(
                  children: [
                    if (night.hasStages) ...[
                      TrackerStat(value: _duration(night.deepMinutes), label: l.sleep_stage_deep, color: sleepColor),
                      TrackerStat(value: _duration(night.remMinutes), label: l.sleep_stage_rem, color: sleepColor),
                    ],
                    TrackerStat(
                      value: '${(night.efficiency * 100).round()} %',
                      label: l.wear_efficiency,
                      color: sleepColor,
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// What the last seven days show, one chart at a time.
enum _WeekView { heart, resting, hrv, sleep, steps, stress }

class _WeekCard extends StatefulWidget {
  const _WeekCard({required this.day});

  final DateTime day;

  @override
  State<_WeekCard> createState() => _WeekCardState();
}

class _WeekCardState extends State<_WeekCard> {
  _WeekView? _view;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final profile = context.watch<ProfileController>().profile;
    final first = widget.day.addDays(-6);
    final days = [for (var i = 0; i < 7; i++) first.addDays(i)];
    final heart = HeartDays.all();
    final steps = stepDays.all();
    final nights = SleepNights.all();
    final strap = strapDays.all();
    final ranges = <RangePoint?>[
      for (final d in days)
        if (heart[d.dayKey] case final h? when h.hasRange)
          (low: h.min!.toDouble(), high: h.max!.toDouble(), mid: (h.resting ?? h.avg)?.toDouble())
        else
          null,
    ];
    final series = <_WeekView, List<double?>>{
      _WeekView.resting: [for (final d in days) heart[d.dayKey]?.resting?.toDouble()],
      _WeekView.hrv: [for (final d in days) heart[d.dayKey]?.hrv],
      _WeekView.sleep: [for (final d in days) (nights[d.dayKey]?.asleepMinutes).let((m) => m / 60)],
      _WeekView.steps: [for (final d in days) steps[d.dayKey]?.toDouble()],
      _WeekView.stress: [for (final d in days) strap[d.dayKey]?.stress?.toDouble()],
    };
    final views = [
      if (ranges.any((r) => r != null)) _WeekView.heart,
      for (final e in series.entries)
        if (e.value.any((v) => v != null)) e.key,
    ];
    if (views.isEmpty) return const SizedBox.shrink();
    final view = views.contains(_view) ? _view! : views.first;
    String label(_WeekView v) => switch (v) {
      _WeekView.heart => l.wear_week_tab_heart,
      _WeekView.resting => l.heart_resting,
      _WeekView.hrv => l.heart_hrv,
      _WeekView.sleep => l.wear_sleep,
      _WeekView.steps => l.wear_steps,
      _WeekView.stress => l.helio_stress_avg,
    };
    final metric = switch (view) {
      _WeekView.heart => HealthMetric.heartAvg,
      _WeekView.resting => HealthMetric.resting,
      _WeekView.hrv => HealthMetric.hrv,
      _WeekView.sleep => HealthMetric.sleep,
      _WeekView.steps => HealthMetric.steps,
      _WeekView.stress => HealthMetric.stress,
    };
    final values = series[view] ?? const <double?>[];
    final known = values.whereType<double>().toList();
    final avg = known.isEmpty ? null : known.reduce((a, b) => a + b) / known.length;
    final chart = switch (view) {
      _WeekView.heart => RangeBarChart(points: ranges, firstDay: first, color: heartColor, height: 160),
      _WeekView.sleep => GoalBarChart(
        values: values,
        firstDay: first,
        color: sleepColor,
        goal: profile.sleepGoalMinutes / 60,
        goalLabel: _duration(profile.sleepGoalMinutes),
        label: (v) => v.toStringAsFixed(v < 10 ? 1 : 0),
        height: 150,
      ),
      _WeekView.steps => GoalBarChart(
        values: values,
        firstDay: first,
        color: stepsColor,
        goal: profile.stepGoal.toDouble(),
        goalLabel: NumberFormat.compact().format(profile.stepGoal),
        height: 150,
      ),
      _ => LineSeriesChart(
        values: values,
        firstDay: first,
        color: metric.color,
        height: 150,
        bridge: true,
        guides: [if (avg != null) (value: avg, label: 'Ø', color: context.tokens.muted)],
      ),
    };
    return TrackerSection(
      title: label(view),
      subtitle: view == _WeekView.heart
          ? l.heart_range_chart_sub
          : avg == null
          ? null
          : l.wear_week_avg(metric.format(avg)),
      trailing: TextButton(onPressed: () => _open(metric), child: Text(l.wear_details)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (views.length > 1) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final v in views)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(label(v)),
                        selected: v == view,
                        onSelected: (_) => setState(() => _view = v),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          chart,
        ],
      ),
    );
  }
}

extension on int? {
  double? let(double Function(int) f) => this == null ? null : f(this!);
}

/// Every health value with data, each opening its page over time.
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
