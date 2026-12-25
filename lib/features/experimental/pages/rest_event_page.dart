// its mAI life (experimental): one moment of rest stress up close: from the
// start of sitting still to half an hour after, every reading the strap kept
// on one time line: heart rate (with the sitting baseline and where it starts
// to count), stress with its bands, HRV, blood oxygen, breathing, skin
// temperature and steps. The cursor starts at the moment and moves all
// charts together.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/experimental/data/rest_stress.dart';
import 'package:its_mai_life/features/trackers/widgets/blood_pressure_card.dart' show formatTime;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/features/wearables/data/strap_series.dart';
import 'package:its_mai_life/features/wearables/pages/strap_day_page.dart' show stressBands;

/// The readings of one span, as seconds from its start.
class EventWindow {
  EventWindow(this.from, this.to);

  final DateTime from;
  final DateTime to;
  final hr = <(double, double)>[];
  final stress = <(double, double)>[];
  final hrv = <(double, double)>[];
  final spo2 = <(double, double)>[];
  final breath = <(double, double)>[];
  final skin = <(double, double)>[];
  final steps = <(double, double)>[];

  double _s(DateTime t) => t.difference(from).inSeconds.toDouble();
  bool _in(DateTime t) => !t.isBefore(from) && !t.isAfter(to);

  /// Fills the window from what is kept (heart rate minutes must be loaded).
  void fill() {
    for (var d = from.atMidnight; !d.isAfter(to); d = d.addDays(1)) {
      DateTime at(int minute) => d.add(Duration(minutes: minute));
      for (final m in HrMinutes.course(d)) {
        if (_in(at(m.minute))) hr.add((_s(at(m.minute)), m.avg));
      }
      if (StrapSeriesStore.on(d) case final s?) {
        void put(List<(double, double)> out, List<DayPoint> pts) {
          for (final p in pts) {
            if (_in(at(p.minute))) out.add((_s(at(p.minute)), p.value));
          }
        }

        put(stress, s.stress);
        put(hrv, s.hrv);
        put(breath, s.breath);
        put(skin, s.skin);
        for (final o in s.oxygen) {
          if (_in(at(o.minute))) spo2.add((_s(at(o.minute)), o.value));
        }
      }
      for (final e in (StrapActivity.minutes(d.dayKey).entries.toList()..sort((a, b) => a.key - b.key))) {
        if (_in(at(e.key))) steps.add((_s(at(e.key)), e.value[StrapActivity.steps].toDouble()));
      }
    }
  }

  static double? mean(List<(double, double)> v) => v.isEmpty ? null : v.fold(0.0, (a, p) => a + p.$2) / v.length;
}

class RestEventPage extends StatefulWidget {
  const RestEventPage({super.key, required this.event, required this.baseline});

  final RestEvent event;
  final RestBaseline baseline;

  @override
  State<RestEventPage> createState() => _RestEventPageState();
}

class _RestEventPageState extends State<RestEventPage> {
  late final DateTime _from = widget.event.at.subtract(Duration(minutes: widget.event.stillMinutes + 10));
  late final DateTime _to = widget.event.at.add(const Duration(minutes: 30));
  late final _cursor = ValueNotifier<double?>(widget.event.at.difference(_from).inSeconds.toDouble());
  EventWindow? _window;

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
    for (var d = _from.atMidnight; !d.isAfter(_to); d = d.addDays(1)) {
      await HrMinutes.load(d);
    }
    final w = EventWindow(_from, _to)..fill();
    if (mounted) setState(() => _window = w);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final e = widget.event;
    final b = widget.baseline;
    final w = _window;
    final locale = Localizations.localeOf(context).toString();
    final length = _to.difference(_from).inSeconds.toDouble();
    String clock(double s) => formatTime(context, _from.add(Duration(seconds: s.round())));
    final threshold = b.hr + RestStressPrefs.hrDelta;
    Widget chart(
      String title,
      List<(double, double)> pts,
      Color color,
      String Function(double) format, {
      List<ChartGuide> guides = const [],
      List<(double, double, Color)> bands = const [],
      bool zero = false,
      String? subtitle,
    }) => TrackerSection(
      title: title,
      subtitle: subtitle,
      child: pts.length < 2
          ? Text(l.rest_ev_no_data, style: TextStyle(fontSize: 13, color: muted))
          : CourseChart(
              points: pts,
              length: length,
              color: color,
              cursor: _cursor,
              format: format,
              guides: guides,
              bands: bands,
              zero: zero,
              timeLabel: clock,
              gap: 600,
              height: 130,
            ),
    );
    return Scaffold(
      appBar: AppBar(title: Text('${DateFormat.MMMEd(locale).format(e.at)} · ${formatTime(context, e.at)}')),
      body: w == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
              children: [
                TrackerStats(
                  children: [
                    TrackerStat(
                      value: '${e.hr.round()}',
                      label: l.rest_ev_hr,
                      color: const Color(0xFFFF375F),
                      strong: true,
                    ),
                    TrackerStat(
                      value: '+${(e.hr - b.hr).round()}',
                      label: l.rest_ev_over,
                      color: const Color(0xFFFF9F0A),
                    ),
                    TrackerStat(value: '${e.stillMinutes}', label: l.rest_ev_still, color: const Color(0xFF64D2FF)),
                    TrackerStat(
                      value: EventWindow.mean(w.stress)?.round().toString() ?? '–',
                      label: l.rest_ev_stress,
                      color: const Color(0xFFFF9F0A),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
                  child: Text(
                    l.rest_ev_window(clock(0), clock(length), formatTime(context, e.at)),
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ),
                chart(
                  l.metric_heart_avg,
                  w.hr,
                  const Color(0xFFFF375F),
                  (v) => '${v.round()} bpm',
                  subtitle: l.rest_ev_hr_sub(b.hr.round(), threshold.round()),
                  guides: [
                    (value: b.hr, label: l.rest_ev_base, color: muted),
                    (value: threshold, label: '+${RestStressPrefs.hrDelta}', color: const Color(0xFFFF9F0A)),
                  ],
                ),
                chart(
                  l.helio_stress_avg,
                  w.stress,
                  const Color(0xFFFF9F0A),
                  (v) => '${v.round()}',
                  bands: stressBands,
                  zero: true,
                ),
                chart(
                  'HRV',
                  w.hrv,
                  const Color(0xFF7E57C2),
                  (v) => '${v.round()} ms',
                  guides: [if (b.hrv != null) (value: b.hrv!, label: l.rest_ev_base, color: muted)],
                ),
                chart('SpO₂', w.spo2, const Color(0xFF64D2FF), (v) => '${v.round()} %'),
                chart(l.wear_breathing, w.breath, const Color(0xFF64D2FF), (v) => v.toStringAsFixed(1)),
                chart(l.helio_skin, w.skin, const Color(0xFF64D2FF), (v) => '${v.toStringAsFixed(1)} °C'),
                chart(l.wear_steps, w.steps, const Color(0xFF30D158), (v) => '${v.round()}', zero: true),
              ],
            ),
    );
  }
}
