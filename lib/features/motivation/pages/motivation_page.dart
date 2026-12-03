// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/motivation/data/motivation.dart';
import 'package:its_mai_life/features/motivation/state/motivation_controller.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';
import 'package:its_mai_life/features/todos/state/todos_controller.dart';

class MotivationPage extends StatelessWidget {
  const MotivationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.watch<MotivationController>();
    final habits = context.watch<HabitsController>().withArchived;
    final todos = context.watch<TodosController>().all;
    final settings = context.watch<SettingsController>();
    final s = controller.summary(habits, todos);
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: Text(l.motivation_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: SettingRow(
              icon: LucideIcons.sparkles,
              title: l.motivation_enabled,
              subtitle: l.motivation_enabled_sub,
              trailing: Switch(
                value: controller.enabled,
                onChanged: controller.setEnabled,
              ),
            ),
          ),
          const SizedBox(height: 12),
          LevelCard(summary: s),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: LucideIcons.target,
                  label: l.motivation_discipline,
                  value: s.discipline == null ? '–' : '${s.discipline}%',
                  info: l.motivation_discipline_sub,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  icon: LucideIcons.crown,
                  label: l.motivation_perfect_days,
                  value: '${s.perfectDays}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: LucideIcons.moon,
                  label: l.motivation_rest_days,
                  value: settings.secondChances ? '${s.restDays} 🌙' : '–',
                  info: settings.secondChances
                      ? l.motivation_rest_days_sub
                      : l.motivation_rest_days_off,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  icon: LucideIcons.listChecks,
                  label: l.motivation_tasks_done,
                  value: '${s.tasks}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SectionLabel(l.motivation_achievements),
          for (final a in Achievement.all) ...[
            _AchievementTile(achievement: a, value: s.valueOf(a.metric)),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: SectionLabel(l.motivation_rewards)),
              TextButton.icon(
                onPressed: () => _editReward(context, null),
                icon: const Icon(LucideIcons.plus, size: 18),
                label: Text(l.motivation_reward_add),
              ),
            ],
          ),
          if (controller.rewards.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l.motivation_rewards_empty,
                  style: TextStyle(color: context.tokens.muted),
                ),
              ),
            )
          else
            for (final r in controller.rewards)
              _RewardTile(reward: r, balance: s.balance),
          const SizedBox(height: 20),
          SectionLabel(l.motivation_journey),
          for (var i = 0; i < journeyLevels.length; i++)
            _JourneyTile(
              index: i,
              unlocked: s.level >= journeyLevels[i],
              color: accent,
            ),
          const SizedBox(height: 20),
          SectionLabel(l.motivation_how),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.motivation_how_body),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _editReward(BuildContext context, Reward? reward) async {
  final l = context.l10n;
  final controller = context.read<MotivationController>();
  final name = await showTextInputDialog(
    context,
    title: l.motivation_reward_name,
    initial: reward?.name ?? '',
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final cost = await showNumberKeypadDialog(
    context,
    title: l.motivation_reward_cost,
    value: (reward?.cost ?? 300).toDouble(),
  );
  if (cost == null || cost <= 0) return;
  if (reward == null) {
    await controller.addReward(name.trim(), cost.round());
  } else {
    await controller.updateReward(
      reward.copyWith(name: name.trim(), cost: cost.round()),
    );
  }
}

/// Level, progress to the next one and the points that can be spent.
class LevelCard extends StatelessWidget {
  const LevelCard({super.key, required this.summary, this.onTap});

  final MotivationSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = summary;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: scheme.primary.withValues(alpha: 0.16),
                    child: Text(
                      '${s.level}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.motivation_level(s.level),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          l.motivation_to_next(
                            s.levelEnd - s.earned,
                            s.level + 1,
                          ),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.tokens.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${s.balance}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        s.todayPoints > 0
                            ? l.motivation_today(s.todayPoints)
                            : l.motivation_balance,
                        style: TextStyle(
                          fontSize: 12,
                          color: s.todayPoints > 0
                              ? scheme.primary
                              : context.tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: s.levelProgress,
                  minHeight: 8,
                  backgroundColor: scheme.primary.withValues(alpha: 0.14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    this.info,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: info == null
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(label),
                  content: Text(info!),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(context.l10n.close),
                    ),
                  ],
                ),
              ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.tokens.muted,
                      ),
                    ),
                  ),
                  if (info != null)
                    Icon(
                      LucideIcons.info,
                      size: 14,
                      color: context.tokens.muted,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _tierColors = [
  Color(0xFF8A8A8A),
  Color(0xFFCD7F32),
  Color(0xFFB8C2CC),
  Color(0xFFFFC233),
];

IconData _achievementIcon(AchievementMetric m) => switch (m) {
  AchievementMetric.bestStreak => LucideIcons.flame,
  AchievementMetric.habitDays => LucideIcons.calendarCheck,
  AchievementMetric.perfectDays => LucideIcons.crown,
  AchievementMetric.tasks => LucideIcons.listChecks,
  AchievementMetric.urgentTasks => LucideIcons.siren,
  AchievementMetric.discipline => LucideIcons.target,
  AchievementMetric.activeHabits => LucideIcons.layers,
  AchievementMetric.level => LucideIcons.mountain,
};

(String, String) achievementText(BuildContext context, AchievementMetric m) {
  final l = context.l10n;
  return switch (m) {
    AchievementMetric.bestStreak => (l.ach_bestStreak, l.ach_bestStreak_sub),
    AchievementMetric.habitDays => (l.ach_habitDays, l.ach_habitDays_sub),
    AchievementMetric.perfectDays => (l.ach_perfectDays, l.ach_perfectDays_sub),
    AchievementMetric.tasks => (l.ach_tasks, l.ach_tasks_sub),
    AchievementMetric.urgentTasks => (l.ach_urgentTasks, l.ach_urgentTasks_sub),
    AchievementMetric.discipline => (l.ach_discipline, l.ach_discipline_sub),
    AchievementMetric.activeHabits => (
      l.ach_activeHabits,
      l.ach_activeHabits_sub,
    ),
    AchievementMetric.level => (l.ach_level, l.ach_level_sub),
  };
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.achievement, required this.value});

  final Achievement achievement;
  final int value;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final tier = achievement.tierFor(value);
    final next = achievement.nextFor(value);
    final color = _tierColors[tier];
    final (title, sub) = achievementText(context, achievement.metric);
    final from = tier == 0 ? 0 : achievement.tiers[tier - 1];
    final progress = next == null
        ? 1.0
        : ((value - from) / (next - from)).clamp(0, 1).toDouble();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: tier == 0 ? 0.12 : 0.22),
                border: Border.all(color: color, width: tier == 0 ? 1 : 2),
              ),
              child: Icon(
                _achievementIcon(achievement.metric),
                size: 20,
                color: tier == 0 ? context.tokens.muted : color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      for (var i = 1; i <= 3; i++)
                        Icon(
                          LucideIcons.star,
                          size: 14,
                          color: i <= tier
                              ? _tierColors[i]
                              : context.tokens.muted.withValues(alpha: 0.4),
                        ),
                    ],
                  ),
                  Text(
                    '$sub · $value',
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 5,
                      color: tier == 3 ? color : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    next == null ? l.motivation_maxed : l.motivation_next(next),
                    style: TextStyle(fontSize: 11, color: context.tokens.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RewardTile extends StatelessWidget {
  const _RewardTile({required this.reward, required this.balance});

  final Reward reward;
  final int balance;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final controller = context.read<MotivationController>();
    final affordable = balance >= reward.cost;
    return Card(
      child: ListTile(
        leading: const Icon(LucideIcons.gift),
        title: Text(reward.name),
        subtitle: Text(
          [
            '${reward.cost} pts',
            if (reward.redeemed > 0) l.motivation_reward_times(reward.redeemed),
            if (!affordable) l.motivation_reward_short(reward.cost - balance),
          ].join(' · '),
        ),
        onTap: () => _editReward(context, reward),
        onLongPress: () => controller.removeReward(reward.id),
        trailing: FilledButton.tonal(
          onPressed: affordable
              ? () async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (await controller.redeem(reward, balance)) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          l.motivation_reward_redeemed(reward.name),
                        ),
                      ),
                    );
                  }
                }
              : null,
          child: Text(l.motivation_reward_redeem),
        ),
      ),
    );
  }
}

class _JourneyTile extends StatelessWidget {
  const _JourneyTile({
    required this.index,
    required this.unlocked,
    required this.color,
  });

  final int index;
  final bool unlocked;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final (title, body) = switch (index) {
      0 => (l.journey_1_title, l.journey_1_body),
      1 => (l.journey_2_title, l.journey_2_body),
      2 => (l.journey_3_title, l.journey_3_body),
      3 => (l.journey_4_title, l.journey_4_body),
      4 => (l.journey_5_title, l.journey_5_body),
      5 => (l.journey_6_title, l.journey_6_body),
      6 => (l.journey_7_title, l.journey_7_body),
      7 => (l.journey_8_title, l.journey_8_body),
      8 => (l.journey_9_title, l.journey_9_body),
      _ => (l.journey_10_title, l.journey_10_body),
    };
    return Card(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          enabled: unlocked,
          leading: Icon(
            unlocked ? LucideIcons.bookOpen : LucideIcons.lock,
            color: unlocked ? color : context.tokens.muted,
          ),
          title: Text('${index + 1}. ${unlocked ? title : '???'}'),
          subtitle: unlocked
              ? null
              : Text(l.motivation_journey_locked(journeyLevels[index])),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(body)],
        ),
      ),
    );
  }
}

/// The level card shown on the Stats page. Hidden when motivation is off.
class MotivationBanner extends StatelessWidget {
  const MotivationBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<MotivationController>();
    if (!controller.enabled) return const SizedBox.shrink();
    final summary = controller.summary(
      context.watch<HabitsController>().withArchived,
      context.watch<TodosController>().all,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LevelCard(
        summary: summary,
        onTap: () => AppNavigator.push(const MotivationPage()),
      ),
    );
  }
}
