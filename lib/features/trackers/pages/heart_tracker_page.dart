// its mAI life: the heart rate tracker's page: each day's range with its
// mean, the resting heart rate and the heart rate variability (HRV) from
// Health Connect over a chosen range.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/core/database/health_db.dart';
import 'package:its_mai_life/features/wearables/data/day_figures.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/services/health_sync.dart';

class HeartTrackerPage extends StatefulWidget {
  const HeartTrackerPage({super.key, this.habitId});

  /// The heart rate tracker habit, when there is one; the page works without.
  final String? habitId;

  @override
  State<HeartTrackerPage> createState() => _HeartTrackerPageState();
}

class _HeartTrackerPageState extends State<HeartTrackerPage> {
  TrackerRange _range = TrackerRange.month;
  int? _selected;
  bool _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await HealthSync.sync(context.read<HabitsController>(), days: 30);
    if (mounted) setState(() => _syncing = false);
  }

  @override
  void initState() {
    super.initState();
    HealthDb.revision.addListener(_changed);
  }

  @override
  void dispose() {
    HealthDb.revision.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _select(int i) => setState(() => _selected = i == _selected ? null : i);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habitId == null ? null : context.watch<HabitsController>().byId(widget.habitId!);
    final color = habit?.color ?? const Color(0xFFFF375F);
    final today = AppClock.today();
    final first = today.addDays(-(_range.days - 1));
    final stored = HeartDays.all();
    final days = [
      for (var i = 0; i < _range.days; i++) stored[first.addDays(i).dayKey],
    ];
    final resting = [
      for (var i = 0; i < _range.days; i++)
        days[i]?.resting?.toDouble() ??
            switch (habit?.amountOn(first.addDays(i))) {
              final v? when v > 0 => v,
              _ => null,
            },
    ];
    // HRV from the one place every card reads it (the strap's night first).
    final hrvByDay = DayFigures.hrvByDay();
    final hrv = [for (var i = 0; i < _range.days; i++) hrvByDay[first.addDays(i).dayKey]];
    final strapMax = strapDays.all();
    final maxes = [
      for (var i = 0; i < _range.days; i++) (days[i]?.max ?? strapMax[first.addDays(i).dayKey]?.maxHr)?.toDouble(),
    ];
    double? mean(Iterable<double?> v) {
      final p = [for (final x in v) ?x];
      return p.isEmpty ? null : p.reduce((a, b) => a + b) / p.length;
    }

    final restingAvg = mean(resting);
    final hrvAvg = mean(hrv);
    final lows = [for (final d in days) ?d?.min];
    final highs = [for (final d in days) ?d?.max];
    // HRV of the last week against the range, rising means better recovery.
    final hrvWeek = mean(hrv.skip(math.max(0, hrv.length - 7)));
    final selected = _selected != null && _selected! < days.length ? _selected : null;
    final locale = Localizations.localeOf(context).toString();
    String fmt(double? v) => v == null ? '–' : '${v.round()}';
    final focus = selected == null ? null : days[selected];
    final focusLabel = selected == null
        ? null
        : '${DateFormat.MMMEd(locale).format(first.addDays(selected))}: '
              '${[
                if (focus?.min != null) '${l.heart_min} ${focus!.min}',
                if (focus?.avg != null) '${l.heart_mean} ${focus!.avg}',
                if (focus?.max != null) '${l.heart_max} ${focus!.max}',
                if (resting[selected] != null) '${l.heart_resting} ${fmt(resting[selected])}',
                if (focus?.hrv != null) '${l.heart_hrv} ${fmt(focus!.hrv)} ms',
              ].join(' · ')}';
    final hasRanges = days.any((d) => d?.hasRange ?? false);
    final vo2All = Measurements.of(MeasureType.vo2max);
    final vo2 = dailyMeans(vo2All, first, _range.days);
    final vo2Last = vo2All.isEmpty ? null : vo2All.last;
    return Scaffold(
      appBar: AppBar(
        title: Text(habit?.name ?? l.heart_page_title),
        actions: [
          IconButton(
            tooltip: l.steps_card_sync,
            onPressed: _syncing ? null : _sync,
            icon: _syncing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.refreshCw),
          ),
          if (habit != null)
            IconButton(
              tooltip: l.tracker_habit_details,
              icon: const Icon(LucideIcons.calendarDays),
              onPressed: () => AppNavigator.push(HabitDetailsPage(habitId: habit.id)),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          TrackerStats(
            children: [
              TrackerStat(
                value: fmt(restingAvg),
                label: '${l.heart_resting} · bpm',
                color: color,
                strong: true,
              ),
              TrackerStat(
                value: fmt(hrvAvg),
                label: '${l.heart_hrv} · ms',
                color: color,
              ),
              TrackerStat(
                value: lows.isEmpty ? '–' : '${lows.reduce(math.min)}',
                label: '${l.heart_lowest} · bpm',
                color: color,
              ),
              TrackerStat(
                value: highs.isEmpty ? '–' : '${highs.reduce(math.max)}',
                label: '${l.heart_highest} · bpm',
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: TrackerRangePicker(
              value: _range,
              onChanged: (r) => setState(() {
                _range = r;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          TrackerSection(
            title: l.heart_range_chart,
            subtitle: focusLabel ?? l.heart_range_chart_sub,
            child: hasRanges
                ? RangeBarChart(
                    points: [
                      for (final d in days)
                        d == null || !d.hasRange
                            ? null
                            : (
                                low: d.min!.toDouble(),
                                high: d.max!.toDouble(),
                                mid: d.avg?.toDouble(),
                              ),
                    ],
                    firstDay: first,
                    color: color,
                    selected: selected,
                    onSelect: _select,
                  )
                : _Empty(text: l.heart_card_hint),
          ),
          MetricDayCourse(
            key: ValueKey('heart-day-${selected ?? -1}'),
            metric: HealthMetric.heartAvg,
            day: selected != null ? first.addDays(selected) : today,
          ),
          TrackerSection(
            title: HealthMetric.maxHr.title(context),
            child: maxes.every((v) => v == null)
                ? _Empty(text: l.heart_card_hint)
                : LineSeriesChart(
                    values: maxes,
                    firstDay: first,
                    color: Color.lerp(color, const Color(0xFFFF9F0A), 0.5)!,
                    selected: selected,
                    onSelect: _select,
                    height: 130,
                  ),
          ),
          TrackerSection(
            title: l.heart_resting_chart,
            subtitle: restingAvg == null ? null : l.heart_avg_in_range(restingAvg.round()),
            child: resting.every((v) => v == null)
                ? _Empty(text: l.heart_card_hint)
                : LineSeriesChart(
                    values: resting,
                    firstDay: first,
                    color: color,
                    selected: selected,
                    onSelect: _select,
                    guides: [
                      if (restingAvg != null)
                        (
                          value: restingAvg,
                          label: 'Ø',
                          color: context.tokens.muted,
                        ),
                    ],
                  ),
          ),
          TrackerSection(
            title: l.heart_hrv_chart,
            subtitle: hrvAvg == null
                ? l.heart_hrv_none
                : hrvWeek == null
                ? l.heart_hrv_sub
                : hrvWeek >= hrvAvg
                ? l.heart_hrv_up(hrvWeek.round(), hrvAvg.round())
                : l.heart_hrv_down(hrvWeek.round(), hrvAvg.round()),
            child: hrvAvg == null
                ? _Empty(text: l.heart_hrv_hint)
                : LineSeriesChart(
                    values: hrv,
                    firstDay: first,
                    color: Color.lerp(color, const Color(0xFF7E57C2), 0.6)!,
                    selected: selected,
                    onSelect: _select,
                    guides: [
                      (value: hrvAvg, label: 'Ø', color: context.tokens.muted),
                    ],
                  ),
          ),
          if (vo2.any((v) => v != null))
            TrackerSection(
              title: l.vo2_title,
              subtitle: vo2Last == null ? null : l.vo2_sub(vo2Last.value.toStringAsFixed(1)),
              child: LineSeriesChart(
                values: vo2,
                firstDay: first,
                color: Color.lerp(color, const Color(0xFF30D158), 0.6)!,
                bridge: true,
                height: 130,
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              l.heart_hrv_explain,
              style: TextStyle(fontSize: 12, color: context.tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 80,
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: context.tokens.muted),
      ),
    ),
  );
}
