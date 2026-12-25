// its mAI life: experimental features: things being tried, each with a page
// that says what it does and lets it be turned on.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/experimental/data/rest_stress.dart';
import 'package:its_mai_life/features/experimental/pages/rest_event_page.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

class ExperimentalPage extends StatelessWidget {
  const ExperimentalPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return Scaffold(
      appBar: AppBar(title: Text(l.exp_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
            child: Text(l.exp_help, style: TextStyle(fontSize: 13, color: muted)),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('exp-rest-stress'),
              leading: const Icon(LucideIcons.armchair),
              title: Text(l.rest_title),
              subtitle: Text(RestStressPrefs.on ? l.exp_on : l.rest_sub),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: () => AppNavigator.push(const RestStressPage()),
            ),
          ),
        ],
      ),
    );
  }
}

class RestStressPage extends StatefulWidget {
  const RestStressPage({super.key});

  @override
  State<RestStressPage> createState() => _RestStressPageState();
}

class _RestStressPageState extends State<RestStressPage> {
  late Future<({RestBaseline? baseline, Map<String, List<RestEvent>> byDay})> _analysis = RestStress.analyse();

  Future<void> _set(Map<String, Object> changes) async {
    await RestStressPrefs.set(changes);
    setState(() => _analysis = RestStress.analyse());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final locale = Localizations.localeOf(context).toString();
    return Scaffold(
      appBar: AppBar(title: Text(l.rest_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(l.rest_help, style: TextStyle(fontSize: 13, color: muted, height: 1.35)),
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('rest-on'),
                  title: Text(l.rest_on),
                  subtitle: Text(l.rest_on_sub),
                  value: RestStressPrefs.on,
                  onChanged: (v) => _set({'on': v}),
                ),
                ListTile(
                  title: Text(l.rest_hr_delta),
                  trailing: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      for (final d in const [8, 9, 10]) ButtonSegment(value: d, label: Text('+$d')),
                    ],
                    selected: {RestStressPrefs.hrDelta},
                    onSelectionChanged: (v) => _set({'hrDelta': v.first}),
                  ),
                ),
                SwitchListTile(
                  title: Text(l.rest_buzz),
                  value: RestStressPrefs.buzz,
                  onChanged: (v) => _set({'buzz': v}),
                ),
                SwitchListTile(
                  title: Text(l.rest_notify),
                  value: RestStressPrefs.notify,
                  onChanged: (v) => _set({'notify': v}),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _analysis,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final a = snap.data!;
              final b = a.baseline;
              if (b == null) {
                return TrackerSection(
                  title: l.rest_baseline,
                  child: Text(l.rest_learning, style: TextStyle(fontSize: 13, color: muted)),
                );
              }
              final events = [for (final e in a.byDay.values) ...e]..sort((x, y) => y.at.compareTo(x.at));
              final hours = RestStress.byHour(events);
              final top = RestStress.maxOf(hours);
              final today = AppClock.today();
              final perDay = [
                for (var i = 13; i >= 0; i--) (a.byDay[today.addDays(-i).dayKey]?.length ?? 0).toDouble(),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TrackerSection(
                    title: l.rest_baseline,
                    subtitle: l.rest_baseline_sub(b.minutes),
                    child: TrackerStats(
                      children: [
                        TrackerStat(
                          value: '${b.hr.round()}',
                          label: l.rest_base_hr,
                          color: const Color(0xFFFF375F),
                          strong: true,
                        ),
                        TrackerStat(
                          value: b.hrv == null ? '–' : '${b.hrv!.round()} ms',
                          label: l.rest_base_hrv,
                          color: const Color(0xFF7E57C2),
                        ),
                        TrackerStat(
                          value: '≥ ${(b.hr + RestStressPrefs.hrDelta).round()}',
                          label: l.rest_trigger,
                          color: const Color(0xFFFF9F0A),
                        ),
                      ],
                    ),
                  ),
                  TrackerSection(
                    title: l.rest_events,
                    subtitle: l.rest_events_sub(events.length),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        GoalBarChart(
                          values: [for (final v in perDay) v > 0 ? v : null],
                          firstDay: today.addDays(-13),
                          color: const Color(0xFFFF9F0A),
                          goal: 0,
                          goalLabel: '',
                          height: 110,
                        ),
                        if (top > 0) ...[
                          const SizedBox(height: 10),
                          Text(l.rest_hours, style: TextStyle(fontSize: 12, color: muted)),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 40,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (var h = 6; h < 24; h++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 1),
                                      child: Container(
                                        height: math.max(2, 36 * hours[h] / top),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFF9F0A).withValues(alpha: hours[h] == 0 ? 0.15 : 0.8),
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              for (final h in const [6, 12, 18, 23])
                                Text('$h', style: TextStyle(fontSize: 10, color: muted)),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        for (final e in events.take(20))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(LucideIcons.armchair, size: 18),
                            trailing: const Icon(LucideIcons.chevronRight, size: 16),
                            onTap: () => AppNavigator.push(RestEventPage(event: e, baseline: b)),
                            title: Text('${DateFormat.MMMEd(locale).format(e.at)} · ${formatTime(context, e.at)}'),
                            subtitle: Text(
                              [
                                l.rest_event_hr(e.hr.round(), (e.hr - b.hr).round()),
                                if (e.hrv != null) 'HRV ${e.hrv!.round()} ms',
                                l.rest_event_still(e.stillMinutes),
                              ].join(' · '),
                            ),
                          ),
                        if (events.isEmpty) Text(l.rest_none, style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(l.rest_about, style: TextStyle(fontSize: 11.5, color: muted, height: 1.35)),
          ),
        ],
      ),
    );
  }
}
