// its mAI life: the Sleep tracker's card on Today.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/data/sleep_rating.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart';
import 'package:its_mai_life/features/trackers/widgets/sleep_rating_sheet.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/health_sync.dart';

class SleepCard extends StatefulWidget {
  const SleepCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<SleepCard> createState() => _SleepCardState();
}

class _SleepCardState extends State<SleepCard> {
  HealthAccess _access = HealthAccess.unsupported;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final access = await HealthConnect.access([HealthKind.sleep]);
    if (!mounted) return;
    setState(() => _access = access);
  }

  Future<void> _connect() async {
    await HealthConnect.request([HealthKind.sleep]);
    if (!mounted) return;
    await HealthSync.sync(context.read<HabitsController>());
    await _load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([SleepNights.revision, Measurements.revision]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final l = context.l10n;
    final habit = context.watch<HabitsController>().byId(widget.habit.id) ?? widget.habit;
    final profile = context.watch<ProfileController>().profile;
    final today = AppClock.today();
    final night = SleepNights.on(today);
    final logged = habit.completions[today.dayKey]?.count ?? 0;
    final minutes = night?.asleepMinutes.toDouble() ?? logged;
    final goals = sleepGoalsOf(habit, profile);
    final goal = goals.minutes.toDouble();
    final color = habit.color;
    final muted = context.tokens.muted;
    final quality = night == null ? null : SleepQuality.of(night, goals);
    final run = SleepNights.onTimeRun(SleepNights.sorted(), goals);
    final rating = sleepRatings.on(today);
    String time(DateTime t) => formatMinuteOfDay(context, t.hour * 60 + t.minute);

    return SpecialCard(
      habit: habit,
      icon: LucideIcons.moon,
      title: habit.name,
      subtitle: minutes > 0
          ? l.sleep_last_night(
              formatDuration(Duration(minutes: minutes.round())),
              formatDuration(Duration(minutes: goal.round())),
            )
          : l.sleep_not_logged,
      progress: goal <= 0 ? null : (minutes / goal).clamp(0, 1).toDouble(),
      onOpen: () => AppNavigator.push(SleepTrackerPage(habitId: habit.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (night != null) ...[
            // The night over time, coloured by stage.
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: night.stages.isEmpty
                    ? ColoredBox(color: color.withValues(alpha: 0.55))
                    : Row(
                        children: [
                          for (final s in night.stages)
                            if (s.to > s.from)
                              Expanded(
                                flex: s.to - s.from,
                                child: ColoredBox(color: stageColor(s.type, color)),
                              ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(time(night.start), style: TextStyle(fontSize: 11.5, color: muted)),
                const Spacer(),
                Text(time(night.end), style: TextStyle(fontSize: 11.5, color: muted)),
              ],
            ),
            if (night.hasStages) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (final (name, m, type) in [
                    (l.sleep_stage_deep, night.deepMinutes, SleepStage.deep),
                    (l.sleep_stage_light, night.lightMinutes, SleepStage.light),
                    (l.sleep_stage_rem, night.remMinutes, SleepStage.rem),
                    (l.sleep_stage_awake, night.awakeMinutes, SleepStage.awake),
                  ])
                    if (m > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: stageColor(type, color), shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$name ${formatDuration(Duration(minutes: m))}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                ],
              ),
            ],
            const SizedBox(height: 10),
          ] else ...[
            Row(
              children: [
                Icon(LucideIcons.bedDouble, size: 16, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.sleep_window(
                      formatMinuteOfDay(context, profile.bedtimeMinute),
                      formatMinuteOfDay(context, profile.wakeMinute),
                    ),
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (quality != null || run > 1 || rating != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (quality != null)
                  _Pill(icon: LucideIcons.sparkles, text: l.sleep_quality_value(quality.score), color: color),
                if (night != null)
                  _Pill(
                    icon: goals.onTime(night) ? LucideIcons.circleCheck : LucideIcons.clock,
                    text: goals.onTime(night) ? l.sleep_card_on_time : l.sleep_card_off_time,
                    color: color,
                  ),
                if (run > 1) _Pill(icon: LucideIcons.flame, text: l.sleep_card_run(run), color: color),
                if (rating != null)
                  _Pill(
                    face: sleepRatingFaces[rating - 1],
                    text: sleepRatingName(context, rating),
                    color: color,
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (night == null && _access == HealthAccess.denied)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _connect,
                icon: const Icon(LucideIcons.heartPulse, size: 16),
                label: Text(l.sleep_connect),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => logSleepNight(context, habit),
                  icon: const Icon(LucideIcons.pencil, size: 16),
                  label: Text(l.sleep_log, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('sleep-rate'),
                  onPressed: () => rateSleep(context, today),
                  icon: rating == null
                      ? const Icon(LucideIcons.smile, size: 16)
                      : Text(sleepRatingFaces[rating - 1], style: const TextStyle(fontSize: 16)),
                  label: Text(
                    rating == null ? l.sleep_rate : l.sleep_rerate,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({this.icon, this.face, required this.text, required this.color});

  final IconData? icon;
  final String? face;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (face != null) Text(face!, style: const TextStyle(fontSize: 13)) else Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}
