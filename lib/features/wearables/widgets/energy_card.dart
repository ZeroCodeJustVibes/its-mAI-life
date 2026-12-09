// its mAI life: the Energy card: unstrap's body battery
// (github.com/sayed0am/unstrap, MIT) from the day's heart rate minutes and
// the nights, at waking and now, with what recharged and drained it.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/workout_series.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/trackers/data/energy.dart';
import 'package:its_mai_life/features/trackers/data/readiness.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/features/wearables/data/hr_minutes.dart';
import 'package:its_mai_life/services/health_sync.dart';

const energyColor = Color(0xFF30D158);

/// Energy of [day]: the model runs over the week before, so its start washes
/// out. Null without heart rate minutes on the day.
Future<EnergyDay?> energyOf(DateTime day, {required int maxHr, int needMinutes = 480}) async {
  final first = day.addDays(-7);
  final hr = <int, double>{};
  for (var i = 0; i <= 7; i++) {
    final d = first.addDays(i);
    await HrMinutes.load(d);
    final base = d.millisecondsSinceEpoch ~/ 60000;
    for (final m in HrMinutes.course(d)) {
      hr[base + m.minute] = m.avg;
    }
  }
  final dayStart = day.millisecondsSinceEpoch ~/ 60000;
  if (!hr.keys.any((m) => m >= dayStart && m < dayStart + 1440)) return null;
  final heart = HeartDays.all();
  final nights = SleepNights.all();
  final rests = [
    for (var i = 0; i < 14; i++)
      if (heart[day.addDays(-i).dayKey]?.resting case final r?) r.toDouble(),
  ];
  final rest = rests.isEmpty ? 60.0 : Readiness.median(rests);
  final now = DateTime.now().millisecondsSinceEpoch ~/ 60000;
  return EnergyModel.simulate(
    from: first.millisecondsSinceEpoch ~/ 60000,
    to: math.min(now, dayStart + 1439),
    dayStart: dayStart,
    hr: hr,
    rest: rest,
    maxHr: maxHr.toDouble(),
    nights: [
      for (var i = 0; i <= 8; i++)
        if (nights[first.addDays(i).dayKey] case final n?)
          (
            start: n.start,
            end: n.end,
            stages: n.stages,
            hrvScore: Readiness.on(first.addDays(i), nights: nights, heart: heart, needMinutes: needMinutes)?.hrv,
          ),
    ],
  );
}

class EnergyCard extends StatefulWidget {
  const EnergyCard({super.key, required this.day});

  final DateTime day;

  @override
  State<EnergyCard> createState() => _EnergyCardState();
}

class _EnergyCardState extends State<EnergyCard> {
  Future<EnergyDay?>? _energy;
  DateTime? _for;
  int _revision = -1;
  final _cursor = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  Future<EnergyDay?> _load() {
    final profile = context.read<ProfileController>().profile;
    WorkoutsController? workouts;
    try {
      workouts = context.read<WorkoutsController>();
    } on ProviderNotFoundException {
      workouts = null;
    }
    final maxHr = maxHrFor(profile.maxHeartRateOn(widget.day), workouts?.workouts ?? const []);
    return energyOf(widget.day, maxHr: maxHr, needMinutes: profile.sleepGoalMinutes);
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
    return FutureBuilder<EnergyDay?>(
      future: _energy,
      builder: (context, snap) {
        final e = snap.data;
        if (e == null || e.now == null) return const SizedBox.shrink();
        return TrackerSection(
          title: l.energy_title,
          subtitle: [
            if (e.atWake != null) l.energy_at_wake(e.atWake!.round().toString()),
            l.energy_now(e.now!.round().toString()),
          ].join(' · '),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CourseChart(
                points: [
                  for (var i = 0; i < e.course.length; i++)
                    if (e.course[i] case final v?) (i * 60.0, v),
                ],
                length: 86400,
                color: energyColor,
                cursor: _cursor,
                format: (v) => '${v.round()}',
                timeLabel: (s) => TimeOfDay(hour: (s ~/ 3600) % 24, minute: (s % 3600) ~/ 60).format(context),
                gap: 20 * 60,
                zero: true,
                height: 140,
              ),
              const SizedBox(height: 6),
              Text(
                l.energy_flows(
                  '+${e.recharged.round()}',
                  '−${e.drainedEffort.round()}',
                  '−${e.drainedAwake.round()}',
                ),
                style: TextStyle(fontSize: 12, color: muted),
              ),
              if (e.restarted) Text(l.energy_restarted, style: TextStyle(fontSize: 12, color: muted)),
              const SizedBox(height: 4),
              Text(l.energy_explain, style: TextStyle(fontSize: 11.5, color: muted)),
            ],
          ),
        );
      },
    );
  }
}
