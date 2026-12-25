// its mAI life: one day of the Helio Strap in full: heart rate, stress,
// blood oxygen, HRV, skin temperature and breathing through the day, the
// naps with their stages, breathing disturbances in the night and the day's
// calories, distance and floors.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class StrapDayPage extends StatefulWidget {
  const StrapDayPage({super.key, this.day});

  /// The day to open on; today without one.
  final DateTime? day;

  @override
  State<StrapDayPage> createState() => _StrapDayPageState();
}

class _StrapDayPageState extends State<StrapDayPage> {
  late DateTime _day = (widget.day ?? AppClock.today()).atMidnight;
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

  Future<void> _load() async {
    await HrMinutes.load(_day);
    if (mounted) setState(() {});
  }

  void _go(int days) {
    final next = _day.addDays(days);
    if (next.isAfter(AppClock.today())) return;
    setState(() => _day = next);
    _load();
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
    final today = AppClock.today();
    return Scaffold(
      appBar: AppBar(title: Text(l.strap_day_title)),
      body: ListenableBuilder(
        listenable: Listenable.merge([Measurements.revision, HrMinutes.revision]),
        builder: (context, _) {
          final s = StrapSeriesStore.on(_day) ?? const StrapSeries();
          final hr = HrMinutes.course(_day);
          final activity = activityOn(_day);
          List<(double, double)> pts(List<DayPoint> p) => [for (final x in p) (x.minute * 60.0, x.value)];
          Widget chart(
            String title,
            List<(double, double)> points,
            Color color,
            String Function(double) format, {
            String? subtitle,
            List<ChartGuide> guides = const [],
            List<(double, double, Color)> bands = const [],
            bool zero = false,
          }) => TrackerSection(
            title: title,
            subtitle: subtitle,
            child: CourseChart(
              points: points,
              length: 86400,
              color: color,
              cursor: _cursor,
              format: format,
              guides: guides,
              bands: bands,
              zero: zero,
              timeLabel: _clock,
              gap: 3600,
            ),
          );
          String range(Iterable<double> v) {
            final list = v.toList();
            if (list.isEmpty) return '';
            final mean = list.reduce((a, b) => a + b) / list.length;
            return l.strap_day_range(
              list.reduce(math.min).toStringAsFixed(0),
              mean.toStringAsFixed(0),
              list.reduce(math.max).toStringAsFixed(0),
            );
          }

          // HRV and breathing come only from the night: say so, so a line
          // ending at wake-up does not read as lost data.
          String sleepOnly(String r) => r.isEmpty ? l.strap_day_sleep_only : '$r · ${l.strap_day_sleep_only}';

          final children = <Widget>[
            if (hr.isNotEmpty)
              chart(
                l.metric_heart_avg,
                [for (final m in hr) (m.minute * 60.0, m.avg)],
                const Color(0xFFFF375F),
                (v) => '${v.round()} bpm',
                subtitle: range(hr.map((m) => m.avg)),
              ),
            if (s.stress.isNotEmpty)
              chart(
                l.helio_stress_avg,
                pts(s.stress),
                const Color(0xFFFF9F0A),
                (v) => v.round().toString(),
                subtitle: range(s.stress.map((p) => p.value)),
                zero: true,
                // Zepp's bands: relaxed, normal, medium, high.
                bands: stressBands,
              ),
            if (s.oxygen.isNotEmpty)
              chart(
                l.metric_spo2,
                [for (final p in s.oxygen) (p.minute * 60.0, p.value)],
                const Color(0xFF64D2FF),
                (v) => '${v.round()} %',
                subtitle: range(s.oxygen.map((p) => p.value)),
                guides: [(value: 90, label: '90', color: muted)],
              ),
            if (s.hrv.isNotEmpty)
              chart(
                'HRV',
                pts(s.hrv),
                const Color(0xFF7E57C2),
                (v) => '${v.round()} ms',
                subtitle: sleepOnly(range(s.hrv.map((p) => p.value))),
              ),
            if (s.skin.isNotEmpty)
              chart(
                l.helio_skin,
                pts(s.skin),
                const Color(0xFF64D2FF),
                (v) => '${v.toStringAsFixed(1)} °C',
                subtitle: s.skin.isEmpty
                    ? null
                    : l.strap_day_range(
                        s.skin.map((p) => p.value).reduce(math.min).toStringAsFixed(1),
                        (s.skin.fold(0.0, (a, p) => a + p.value) / s.skin.length).toStringAsFixed(1),
                        s.skin.map((p) => p.value).reduce(math.max).toStringAsFixed(1),
                      ),
              ),
            if (s.breath.isNotEmpty)
              chart(
                l.metric_breathing,
                pts(s.breath),
                const Color(0xFF64D2FF),
                (v) => '${v.round()} /min',
                subtitle: sleepOnly(range(s.breath.map((p) => p.value))),
              ),
            if (s.disturbances case final d?)
              TrackerSection(
                title: l.strap_day_disturbances,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TrackerStats(
                      children: [
                        TrackerStat(
                          value: '${d.events}',
                          label: l.strap_day_events,
                          color: const Color(0xFF64D2FF),
                          strong: true,
                        ),
                        if (d.perHour case final p?)
                          TrackerStat(
                            value: p.toStringAsFixed(1),
                            label: l.strap_day_per_hour,
                            color: const Color(0xFF64D2FF),
                          ),
                        if (d.score case final sc?)
                          TrackerStat(value: '$sc', label: l.strap_day_score, color: const Color(0xFF64D2FF)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(l.strap_day_disturbances_note, style: TextStyle(fontSize: 12, color: muted, height: 1.35)),
                  ],
                ),
              ),
            if (StrapSeriesStore.napsOn(_day) case final naps when naps.isNotEmpty) NapsSection(naps: naps),
            if (activity != null && !activity.isEmpty)
              TrackerSection(
                title: l.strap_day_activity,
                child: TrackerStats(
                  children: [
                    if (activity.kcal case final k?)
                      TrackerStat(value: '${k.round()}', label: 'kcal', color: const Color(0xFF30D158)),
                    if (activity.meters case final m?)
                      TrackerStat(
                        value: '${(m / 1000).toStringAsFixed(1)} km',
                        label: l.strap_day_distance,
                        color: const Color(0xFF30D158),
                      ),
                    if (activity.floors case final f?)
                      TrackerStat(value: '${f.round()}', label: l.strap_day_floors, color: const Color(0xFF30D158)),
                  ],
                ),
              ),
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: l.strap_day_before,
                    icon: const Icon(LucideIcons.chevronLeft),
                    onPressed: () => _go(-1),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _day,
                          firstDate: DateTime(2020),
                          lastDate: today,
                        );
                        if (picked != null && mounted) {
                          setState(() => _day = picked.atMidnight);
                          await _load();
                        }
                      },
                      child: Text(DateFormat.yMMMMEEEEd().format(_day), textAlign: TextAlign.center),
                    ),
                  ),
                  IconButton(
                    tooltip: l.strap_day_after,
                    icon: const Icon(LucideIcons.chevronRight),
                    onPressed: _day.isBefore(today) ? () => _go(1) : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (children.isEmpty)
                TrackerSection(
                  title: l.strap_day_title,
                  child: Text(l.strap_day_none, style: TextStyle(fontSize: 13, color: muted)),
                )
              else
                ...children,
            ],
          );
        },
      ),
    );
  }
}

/// The naps of a day or a stretch of days, each with its stages.
/// Zepp's stress bands: relaxed, normal, medium, high.
const List<(double, double, Color)> stressBands = [
  (0, 39, Color(0x1A64D2FF)),
  (40, 59, Color(0x1A30D158)),
  (60, 79, Color(0x1AFF9F0A)),
  (80, 100, Color(0x1AFF375F)),
];

class NapsSection extends StatelessWidget {
  const NapsSection({super.key, required this.naps, this.showDay = false});

  final List<Nap> naps;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    const color = Color(0xFF5E5CE6);
    final total = naps.fold(Duration.zero, (a, n) => a + n.length);
    String hm(Duration d) => '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';
    final time = DateFormat.jm();
    return TrackerSection(
      title: l.strap_day_naps,
      subtitle: l.strap_day_naps_sub(naps.length, hm(total)),
      child: Column(
        children: [
          for (final n in naps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.sofa, size: 16, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${showDay ? '${DateFormat.MMMEd().format(n.start)} · ' : ''}'
                          '${time.format(n.start)} – ${time.format(n.end)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Text(hm(n.length), style: TextStyle(fontSize: 13, color: muted)),
                    ],
                  ),
                  if (n.stages.isNotEmpty) ...[const SizedBox(height: 6), _StageBar(nap: n)],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StageBar extends StatelessWidget {
  const _StageBar({required this.nap});

  final Nap nap;

  @override
  Widget build(BuildContext context) {
    final whole = nap.length.inSeconds;
    if (whole <= 0) return const SizedBox.shrink();
    const color = Color(0xFF5E5CE6);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 10,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: color.withValues(alpha: 0.12))),
              for (final s in nap.stages)
                Positioned(
                  left: box.maxWidth * s.start.difference(nap.start).inSeconds / whole,
                  width: math.max(1, box.maxWidth * s.end.difference(s.start).inSeconds / whole),
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(color: stageColor(s.type, color)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
