// its mAI life: the check-in's trends: 7-day averages of how sleepy you
// feel against how impaired you are, what goes with them, and an export.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/checkin/data/checkin_analysis.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_settings_page.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_text.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';

class CheckinStatsPage extends StatelessWidget {
  const CheckinStatsPage({super.key});

  Future<void> _export(BuildContext context) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/cognitive_baseline.csv');
    await file.writeAsString(CheckinStore.csv());
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv')],
      subject: 'Cognitive baseline',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.checkin_stats_title),
        actions: [
          IconButton(
            tooltip: l.checkin_export,
            icon: const Icon(LucideIcons.download),
            onPressed: () => _export(context),
          ),
          IconButton(
            tooltip: l.checkin_settings,
            icon: const Icon(LucideIcons.settings),
            onPressed: () => AppNavigator.push(const CheckinSettingsPage()),
          ),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: CheckinStore.revision,
        builder: (context, _, _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final l = context.l10n;
    final tokens = context.tokens;
    final prefs = CheckinStore.prefs();
    final all = CheckinStore.all();
    if (all.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(l.checkin_stats_empty, textAlign: TextAlign.center),
        ),
      );
    }
    final base = baselineCheckins(all, prefs);
    final today = AppClock.today();
    final kss = rollingAverage(base, (c) => c.kss, today: today);
    final lapses = rollingAverage(base, (c) => c.pvtLapses, today: today);
    final median = rollingAverage(base, (c) => c.pvtMedianMs, today: today);
    final factors = checkinFactors(
      checkins: base,
      habits: context.read<HabitsController>().habits,
      workouts: context.read<WorkoutsController>().workouts,
      triggerHabits: prefs.triggerHabits,
    );
    String factorName(CheckinFactor f) => switch (f.kind) {
          CheckinFactorKind.sleep => l.checkin_corr_sleep,
          CheckinFactorKind.water => l.checkin_corr_water,
          CheckinFactorKind.workout => l.checkin_corr_workout,
          CheckinFactorKind.trigger => l.checkin_corr_trigger(f.name),
          CheckinFactorKind.kss => l.checkin_corr_kss,
        };
    String r(double? v) => v == null ? '–' : v.toStringAsFixed(2);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(l.checkin_stats_trend, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 12),
        _Trend(
          label: l.checkin_stats_kss,
          values: kss,
          color: const Color(0xFFFFB300),
          max: 9,
        ),
        _Trend(
          label: l.checkin_stats_lapses,
          values: lapses,
          color: tokens.danger,
        ),
        _Trend(
          label: l.checkin_stats_median,
          values: median,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(l.checkin_stats_corr, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          l.checkin_stats_corr_hint,
          style: TextStyle(color: tokens.muted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        for (final f in factors)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(factorName(f)),
            subtitle: Text(
              f.days < minCorrelationDays
                  ? '${l.checkin_stats_few} · ${l.checkin_stats_n(f.days)}'
                  : '${l.checkin_corr_vs(l.checkin_stats_lapses)}: r ${r(f.lapsesR)}'
                        ' · ${l.checkin_corr_vs(l.checkin_stats_median)}: r ${r(f.medianR)}'
                        ' · ${l.checkin_stats_n(f.days)}',
            ),
          ),
      ],
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend({
    required this.label,
    required this.values,
    required this.color,
    this.max,
  });

  final String label;
  final List<double?> values;
  final Color color;
  final double? max;

  @override
  Widget build(BuildContext context) {
    final last = values.lastWhere((v) => v != null, orElse: () => null);
    final spots = [
      for (var i = 0; i < values.length; i++)
        values[i] == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), values[i]!),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(
                last == null ? '–' : last.toStringAsFixed(1),
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 90,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: max,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: const FlTitlesData(show: false),
                lineTouchData: const LineTouchData(enabled: false),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    color: color,
                    barWidth: 2.5,
                    isCurved: true,
                    preventCurveOverShooting: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: color.withValues(alpha: 0.12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
