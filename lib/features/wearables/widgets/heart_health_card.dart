// its mAI life: the heart health panel: resting heart rate, HRV, blood
// oxygen, blood pressure, blood glucose and cardio fitness, each with how it
// compares and a way to its page.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/trackers/data/heart_health.dart';
import 'package:its_mai_life/features/trackers/pages/blood_pressure_page.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart';
import 'package:its_mai_life/features/trackers/widgets/measure_tracker.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';

const _good = Color(0xFF30D158);
const _warn = Color(0xFFFF9F0A);
const _calm = Color(0xFF64D2FF);

String _signed(int v) => v > 0 ? '+$v' : '$v';

class HeartHealthCard extends StatelessWidget {
  const HeartHealthCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final profile = context.watch<ProfileController>().profile;
    final h = HeartHealth.on(AppClock.today(), profile);
    if (h.isEmpty) return const SizedBox.shrink();
    final habits = context.read<HabitsController>().habits;
    String? habitOf(String special) => habits.where((x) => x.special == special && !x.isArchived).firstOrNull?.id;
    final bp = habitOf('bp');
    final glucose = habitOf('glucose');

    String range(RangeLevel? r, {String? low, String? high}) => switch (r) {
      RangeLevel.low => low ?? l.hh_low,
      RangeLevel.high => high ?? l.hh_high,
      RangeLevel.normal => l.hh_normal,
      null => '',
    };
    Color rangeColor(RangeLevel? r, {bool lowIsGood = false, bool highIsGood = false}) => switch (r) {
      RangeLevel.normal => _good,
      RangeLevel.low => lowIsGood ? _good : _warn,
      RangeLevel.high => highIsGood ? _good : _warn,
      null => _calm,
    };

    final rows = <Widget>[
      if (h.resting case final r?)
        _Row(
          icon: LucideIcons.heartPulse,
          title: l.heart_resting_chart,
          value: '${r.round()} bpm',
          note: h.restingBefore == null
              ? l.hh_last_week
              : l.hh_resting_vs(_signed((r - h.restingBefore!).round()), h.restingBefore!.round().toString()),
          level: range(h.restingLevel, low: l.hh_athletic),
          color: rangeColor(h.restingLevel, lowIsGood: true),
          onTap: () => AppNavigator.push(const MetricPage(metric: HealthMetric.resting)),
        ),
      if (h.hrv case final v?)
        _Row(
          icon: LucideIcons.activity,
          title: 'HRV',
          value: '${v.round()} ms',
          note: h.hrvBaseline == null ? l.hh_hrv_learning : l.hh_hrv_vs(h.hrvBaseline!.round().toString()),
          level: range(h.hrvLevel, low: l.hh_below_usual, high: l.hh_above_usual),
          color: rangeColor(h.hrvLevel, highIsGood: true),
          onTap: () => AppNavigator.push(const MetricPage(metric: HealthMetric.hrv)),
        ),
      if (h.spo2 case final s?)
        _Row(
          icon: LucideIcons.droplet,
          title: l.metric_spo2,
          value: '${s.round()} %',
          note: h.spo2Min == null ? l.hh_last_night : l.hh_spo2_min(h.spo2Min!.round().toString()),
          level: range(h.spo2Level),
          color: rangeColor(h.spo2Level),
          onTap: () => AppNavigator.push(const MetricPage(metric: HealthMetric.spo2)),
        ),
      if (h.pressure case final p?)
        _Row(
          icon: LucideIcons.gauge,
          title: l.hh_pressure,
          value: '${p.systolic}/${p.diastolic}',
          note: DateFormat.MMMd().add_jm().format(p.at),
          level: bpCategoryLabel(context, p.category),
          color: bpCategoryColor(p.category),
          onTap: bp == null ? null : () => AppNavigator.push(BloodPressurePage(habitId: bp)),
        ),
      if (h.glucose case final g?)
        _Row(
          icon: LucideIcons.candy,
          title: l.hh_glucose,
          value: '${MeasureSpec.glucose.show(g).toStringAsFixed(MeasureSpec.mgdl ? 0 : 1)} ${MeasureSpec.glucose.unit}',
          note: '${DateFormat.MMMd().add_jm().format(h.glucoseAt!)} · ${l.hh_fasting}',
          level: range(h.glucoseLevel, high: l.hh_raised),
          color: rangeColor(h.glucoseLevel),
          onTap: glucose == null ? null : () => AppNavigator.push(MeasurePage(habitId: glucose)),
        ),
      if (h.vo2max.value case final v?)
        _Row(
          icon: LucideIcons.wind,
          title: 'VO₂max',
          value: v.toStringAsFixed(1),
          note: [
            if (h.vo2max.estimate != null && h.vo2max.maxHr != null && h.vo2max.restHr != null)
              l.hh_vo2_calc(h.vo2max.maxHr!, h.vo2max.restHr!)
            else
              l.hh_vo2_measured,
            if (h.vo2max.estimate != null && h.vo2max.measured != null)
              l.hh_vo2_device(h.vo2max.measured!.toStringAsFixed(1)),
            if (h.vo2max.fitnessAge case final a?) l.hh_fitness_age(a),
          ].join(' · '),
          level: switch (h.vo2max.level) {
            HealthLevel.low => l.hh_fit_low,
            HealthLevel.fair => l.hh_fit_fair,
            HealthLevel.good => l.hh_fit_good,
            HealthLevel.excellent => l.hh_fit_excellent,
            HealthLevel.superior => l.hh_fit_superior,
            null => '',
          },
          color: switch (h.vo2max.level) {
            HealthLevel.low || HealthLevel.fair => _warn,
            null => _calm,
            _ => _good,
          },
          onTap: () => AppNavigator.push(const MetricPage(metric: HealthMetric.vo2max)),
        ),
    ];
    return TrackerSection(
      title: l.hh_title,
      subtitle: l.hh_sub,
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) const Divider(height: 1), r],
          const SizedBox(height: 8),
          Text(l.hh_note, style: TextStyle(fontSize: 11.5, color: context.tokens.muted, height: 1.3)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.value,
    required this.note,
    required this.level,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String note;
  final String level;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  if (note.isNotEmpty) Text(note, style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if (level.isNotEmpty)
                  Text(
                    level,
                    style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
            if (onTap != null) ...[const SizedBox(width: 4), Icon(LucideIcons.chevronRight, size: 18, color: muted)],
          ],
        ),
      ),
    );
  }
}
