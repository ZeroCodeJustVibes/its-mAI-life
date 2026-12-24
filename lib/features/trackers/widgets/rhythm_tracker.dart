// its mAI life: the rhythm tracker: a chronotype (or wake time) to reach,
// and the way there a quarter of an hour at a time. The card says when to
// get up and go to bed now; each morning that kept the step counts, and once
// it held for a few days the next step comes. With "follow" on, the profile's
// wake and bed goals (and so the sleep page and the day planner) move along.
// SPDX-License-Identifier: GPL-3.0-only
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
import 'package:its_mai_life/features/trackers/data/chronotype.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';
import 'package:its_mai_life/features/trackers/pages/sleep_tracker_page.dart' show ChronotypeSection, chronotypeName;
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';

class RhythmCard extends StatefulWidget {
  const RhythmCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<RhythmCard> createState() => _RhythmCardState();
}

class _RhythmCardState extends State<RhythmCard> {
  RhythmPlan? _plan;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    SleepNights.revision.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    SleepNights.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final profileCtl = context.read<ProfileController>();
    final habits = context.read<HabitsController>();
    final today = AppClock.today();
    final plan = await Rhythm.advance(today, needMinutes: profileCtl.profile.sleepGoalMinutes);
    if (plan != null) {
      // The morning counts when it kept the step.
      final kept = Rhythm.kept(SleepNights.on(today), plan.wake) ? 1.0 : 0.0;
      if (habits.byId(widget.habit.id)?.amountOn(today) != kept) {
        await habits.setProgress(widget.habit.id, today, kept);
      }
      final p = profileCtl.profile;
      if (RhythmPrefs.followGoals && (p.wakeMinute != plan.wake || p.bedtimeMinute != plan.bed)) {
        await profileCtl.update(p.copyWith(wakeMinute: plan.wake, bedtimeMinute: plan.bed));
      }
    }
    if (mounted) {
      setState(() {
        _plan = plan;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final p = _plan;
    final goal = RhythmPrefs.goal;
    String t(int m) => formatMinuteOfDay(context, m);
    return SpecialCard(
      habit: widget.habit,
      icon: LucideIcons.sunrise,
      title: widget.habit.name,
      subtitle: p == null
          ? (RhythmPrefs.targetWake == null ? l.rhythm_no_goal : l.rhythm_no_nights)
          : p.reached
          ? l.rhythm_reached(t(p.target))
          : l.rhythm_toward(t(p.target), p.daysLeft),
      progress: p == null ? null : (p.held / RhythmPrefs.holdDays).clamp(0, 1).toDouble(),
      onOpen: () async {
        await AppNavigator.push(const RhythmPage());
        await _load();
      },
      child: !_loaded
          ? const SizedBox(height: 8)
          : p == null
          ? Text(l.rhythm_hint, style: TextStyle(fontSize: 13, color: muted))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Big(icon: LucideIcons.sunrise, value: t(p.wake), label: l.rhythm_wake),
                    ),
                    Expanded(
                      child: _Big(icon: LucideIcons.moon, value: t(p.bed), label: l.rhythm_bed),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (goal != null) chronotypeName(context, goal),
                    l.rhythm_held(p.held, RhythmPrefs.holdDays),
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
            ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: context.tokens.muted),
      const SizedBox(width: 8),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label, style: TextStyle(fontSize: 11.5, color: context.tokens.muted)),
        ],
      ),
    ],
  );
}

/// The goal, the pace, your wake times against the plan, and your chronotype.
class RhythmPage extends StatefulWidget {
  const RhythmPage({super.key});

  @override
  State<RhythmPage> createState() => _RhythmPageState();
}

class _RhythmPageState extends State<RhythmPage> {
  Future<void> _setGoal({Chronotype? goal, int? wake}) async {
    final need = context.read<ProfileController>().profile.sleepGoalMinutes;
    await RhythmPrefs.setGoal(goal: goal, wake: wake, needMinutes: need);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final need = context.watch<ProfileController>().profile.sleepGoalMinutes;
    final target = RhythmPrefs.targetWake;
    final goal = RhythmPrefs.goal;
    final step = RhythmPrefs.step;
    final today = AppClock.today();
    final first = today.addDays(-29);
    final nights = SleepNights.all();
    final wakes = [
      for (var i = 0; i < 30; i++)
        if (nights[first.addDays(i).dayKey] case final n?) n.wakeMinute / 60 else null,
    ];
    String t(int m) => formatMinuteOfDay(context, m);
    return Scaffold(
      appBar: AppBar(title: Text(l.rhythm_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
            child: Text(l.rhythm_help, style: TextStyle(fontSize: 13, color: muted)),
          ),
          TrackerSection(
            title: l.rhythm_goal,
            subtitle: target == null ? null : l.rhythm_goal_sub(t(target), t((target - need - Rhythm.latency) % 1440)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final c in Chronotype.values)
                      ChoiceChip(
                        key: ValueKey('rhythm-goal-${c.name}'),
                        label: Text('${chronotypeName(context, c)} · ${t(Chronotypes.wakeFor(c, need))}'),
                        selected: goal == c,
                        onSelected: (_) => _setGoal(goal: c),
                      ),
                    ActionChip(
                      avatar: const Icon(LucideIcons.clock, size: 14),
                      label: Text(goal == null && target != null ? t(target) : l.rhythm_own_time),
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(hour: (target ?? 420) ~/ 60, minute: (target ?? 420) % 60),
                        );
                        if (picked != null) await _setGoal(wake: picked.hour * 60 + picked.minute);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          TrackerSection(
            title: l.rhythm_pace,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.rhythm_step),
                const SizedBox(height: 6),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    for (final m in const [10, 15, 30]) ButtonSegment(value: m, label: Text('$m min')),
                  ],
                  selected: {RhythmPrefs.stepMinutes},
                  onSelectionChanged: (v) async {
                    await RhythmPrefs.setPace(stepMinutes: v.first);
                    setState(() {});
                  },
                ),
                Row(
                  children: [
                    Expanded(child: Text(l.rhythm_hold)),
                    IconButton(
                      onPressed: RhythmPrefs.holdDays <= 1
                          ? null
                          : () async {
                              await RhythmPrefs.setPace(holdDays: RhythmPrefs.holdDays - 1);
                              setState(() {});
                            },
                      icon: const Icon(LucideIcons.minus),
                    ),
                    Text('${RhythmPrefs.holdDays}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    IconButton(
                      onPressed: RhythmPrefs.holdDays >= 7
                          ? null
                          : () async {
                              await RhythmPrefs.setPace(holdDays: RhythmPrefs.holdDays + 1);
                              setState(() {});
                            },
                      icon: const Icon(LucideIcons.plus),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.rhythm_follow),
                  subtitle: Text(l.rhythm_follow_sub),
                  value: RhythmPrefs.followGoals,
                  onChanged: (v) async {
                    await RhythmPrefs.setPace(followGoals: v);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          TrackerSection(
            title: l.rhythm_wakes,
            subtitle: step == null ? null : l.rhythm_step_now(t(step)),
            child: wakes.every((w) => w == null)
                ? Text(l.rhythm_no_nights, style: TextStyle(fontSize: 13, color: muted))
                : LineSeriesChart(
                    values: wakes,
                    firstDay: first,
                    color: const Color(0xFFFF9F0A),
                    guides: [
                      if (step != null) (value: step / 60, label: t(step), color: muted),
                      if (target != null && target != step)
                        (value: target / 60, label: t(target), color: const Color(0xFF30D158)),
                    ],
                    height: 140,
                  ),
          ),
          const ChronotypeSection(),
        ],
      ),
    );
  }
}
