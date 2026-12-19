// its mAI life: the Morning check-in card on Today: today's recommended
// tier and why, or today's result next to the 7-day average.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_advice.dart';
import 'package:its_mai_life/features/checkin/data/checkin_reminders.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_page.dart';
import 'package:its_mai_life/features/checkin/pages/checkin_stats_page.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_text.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/special/data/sport.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';

/// Today's advice and wake time, read from sleep, habits and workouts.
class CheckinMorning {
  const CheckinMorning(this.advice, this.wakeAt, [this.day]);

  final CheckinAdvice advice;
  final DateTime wakeAt;

  /// The morning this was worked out for.
  final DateTime? day;

  static Future<CheckinMorning> read(BuildContext context) async {
    final habits = context.read<HabitsController>().habits;
    final workouts = context.read<WorkoutsController>().workouts;
    final profile = context.read<ProfileController>().profile;
    final prefs = CheckinStore.prefs();
    final today = AppClock.today();
    double? efficiency;
    DateTime? woke;
    if (await HealthConnect.access([HealthKind.sleep]) ==
        HealthAccess.granted) {
      final sessions = await HealthConnect.sleep(
        today.subtract(const Duration(hours: 12)),
        DateTime.now(),
      );
      final last = sessions == null || sessions.isEmpty ? null : sessions.last;
      if (last != null && last.end.atMidnight == today) {
        woke = last.end;
        if (last.inBed.inMinutes > 0 && last.stages.isNotEmpty) {
          efficiency = last.asleep.inMinutes / last.inBed.inMinutes * 100;
        }
      }
    }
    if (!context.mounted) {
      return CheckinMorning(adviseCheckin(prefs: prefs), DateTime.now());
    }
    final advice = adviseCheckin(
      prefs: prefs,
      sleepMinutes: sleptMinutes(habits, today),
      efficiencyPct: efficiency,
      triggers: [for (final h in lateTriggers(habits, prefs, today)) h.name],
      workouts: [
        for (final w in lateWorkouts(workouts, prefs, today))
          w.title.isNotEmpty ? w.title : sportLabel(context, w.sport),
      ],
    );
    final wake = woke ??
        today.add(Duration(minutes: profile.wakeMinute));
    return CheckinMorning(advice, wake, today);
  }
}

class CheckinCard extends StatefulWidget {
  const CheckinCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<CheckinCard> createState() => _CheckinCardState();
}

class _CheckinCardState extends State<CheckinCard> {
  CheckinMorning? _morning;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Last night may come in later (a strap or Health Connect sync): the
    // advice follows it instead of keeping what it saw first.
    SleepNights.revision.addListener(_reload);
  }

  @override
  void dispose() {
    SleepNights.revision.removeListener(_reload);
    super.dispose();
  }

  bool _loading = false;

  void _reload() {
    if (!_loading && mounted) unawaited(_load());
  }

  Future<void> _load() async {
    _loading = true;
    try {
      await _read();
    } finally {
      _loading = false;
    }
  }

  Future<void> _read() async {
    final morning = await CheckinMorning.read(context);
    if (!mounted) return;
    setState(() => _morning = morning);
    final l = context.l10n;
    final advice = morning.advice;
    final wake = morning.wakeAt;
    await alignCheckinReminders(
      context.read<HabitsController>(),
      widget.habit,
      wakeMinute: wake.hour * 60 + wake.minute,
      main: advice.escalated
          ? l.checkin_remind_escalated(reasonText(context, advice.reasons.first))
          : l.checkin_remind_main,
      fallback: l.checkin_remind_fallback,
    );
  }

  void _open() {
    final m = _morning;
    AppNavigator.push(
      CheckinPage(
        habitId: widget.habit.id,
        advice: m?.advice,
        wakeAt: m?.wakeAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: CheckinStore.revision,
      builder: (context, _, _) => _card(context),
    );
  }

  Widget _card(BuildContext context) {
    // A new morning: work it out again rather than show yesterday's.
    if (_morning?.day case final d? when d != AppClock.today()) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
    final l = context.l10n;
    final tokens = context.tokens;
    final all = CheckinStore.all();
    final today = CheckinStore.on(AppClock.today().dayKey);
    final advice = _morning?.advice;
    final tier = advice?.tier ?? CheckinTier.focus;
    return SpecialCard(
      habit: widget.habit,
      icon: LucideIcons.brain,
      title: widget.habit.name,
      subtitle: today == null
          ? l.checkin_card_sub
          : l.checkin_card_done(tierName(context, today.tier)),
      child: Padding(
        padding: const EdgeInsets.only(right: 8, top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (today == null) ...[
              for (final r in advice?.reasons ?? const <(CheckinReason, String)>[])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• ${reasonText(context, r)}',
                    style: TextStyle(color: tokens.warning),
                  ),
                ),
              const SizedBox(height: 4),
              FilledButton.icon(
                onPressed: _open,
                icon: const Icon(LucideIcons.play, size: 18),
                label: Text(l.checkin_card_start(tierName(context, tier))),
              ),
            ] else ...[
              for (final line in resultLines(context, today))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(line),
                ),
              if (averageLine(context, all, CheckinStore.prefs())
                  case final avg?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(avg, style: TextStyle(color: tokens.muted)),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (today.tier != CheckinTier.audit)
                    TextButton(
                      onPressed: _open,
                      child: Text(l.checkin_card_more),
                    ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () =>
                        AppNavigator.push(const CheckinStatsPage()),
                    icon: const Icon(LucideIcons.chartLine, size: 18),
                    label: Text(l.checkin_card_trends),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
