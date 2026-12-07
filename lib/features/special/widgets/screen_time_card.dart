// its mAI life: the Screen time smart card: today against the limit, the
// apps that took the most, unlocks and the last seven days.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/special_card.dart';
import 'package:its_mai_life/services/life_bridge.dart';
import 'package:its_mai_life/services/screen_time_sync.dart';

class ScreenTimeCard extends StatefulWidget {
  const ScreenTimeCard({super.key, required this.habit});

  final Habit habit;

  @override
  State<ScreenTimeCard> createState() => _ScreenTimeCardState();
}

class _ScreenTimeCardState extends State<ScreenTimeCard>
    with WidgetsBindingObserver {
  bool? _access;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the usage access screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    final access = await LifeBridge.hasScreenAccess();
    if (!mounted) return;
    final gained = access && _access != true;
    setState(() => _access = access);
    if (gained) await _sync();
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    await ScreenTimeSync.sync(context.read<HabitsController>());
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = widget.habit;
    final muted = context.tokens.muted;
    final today = AppClock.today();
    final days = ScreenTimeSync.all();
    final todayUsage = days[today.dayKey];
    final minutes = habit.amountOn(today) ?? 0;
    final limit = habit.perDayTarget;
    final over = limit > 0 && minutes > limit;
    final ratio = limit <= 0 ? 0.0 : (minutes / limit).clamp(0.0, 1.0);
    final week = [
      for (var i = 6; i >= 0; i--) habit.amountOn(today.addDays(-i)) ?? 0,
    ];
    final barColor = over ? context.tokens.danger : habit.color;

    if (_access == false) {
      return SpecialCard(
        habit: habit,
        icon: LucideIcons.smartphone,
        title: habit.name,
        subtitle: l.screen_card_no_access,
        child: Padding(
          padding: const EdgeInsets.only(right: 8, top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.screen_card_access_why,
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: LifeBridge.openScreenAccess,
                icon: const Icon(LucideIcons.shieldCheck, size: 18),
                label: Text(l.screen_card_allow),
              ),
            ],
          ),
        ),
      );
    }

    return SpecialCard(
      habit: habit,
      icon: LucideIcons.smartphone,
      title: habit.name,
      subtitle: limit > 0
          ? l.screen_card_today_of(
              habit.amountText(minutes),
              habit.amountText(limit),
            )
          : l.screen_card_today(habit.amountText(minutes)),
      child: Padding(
        padding: const EdgeInsets.only(right: 8, top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (limit > 0) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  color: barColor,
                  backgroundColor: muted.withValues(alpha: 0.2),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                over
                    ? l.screen_card_over(habit.amountText(minutes - limit))
                    : l.screen_card_left(habit.amountText(limit - minutes)),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: over ? context.tokens.danger : muted,
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (todayUsage != null && todayUsage.apps.isNotEmpty) ...[
              for (final app in todayUsage.apps.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          app.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: todayUsage.total.inSeconds == 0
                                ? 0
                                : app.time.inSeconds /
                                      todayUsage.total.inSeconds,
                            minHeight: 6,
                            color: habit.color.withValues(alpha: 0.75),
                            backgroundColor: muted.withValues(alpha: 0.15),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          habit.amountText(app.time.inMinutes.toDouble()),
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
            ],
            SizedBox(
              height: 34,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, v) in week.indexed)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        child: _Bar(
                          value: v,
                          max: [limit, ...week].reduce((a, b) => a > b ? a : b),
                          color: limit > 0 && v > limit
                              ? context.tokens.danger
                              : habit.color.withValues(
                                  alpha: i == 6 ? 1 : 0.55,
                                ),
                          track: muted.withValues(alpha: 0.2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Icon(LucideIcons.lockOpen, size: 14, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    todayUsage == null
                        ? l.screen_card_hint
                        : l.screen_card_unlocks(todayUsage.unlocks),
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                ),
                TextButton.icon(
                  onPressed: _syncing ? null : _sync,
                  icon: _syncing
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.refreshCw, size: 16),
                  label: Text(l.steps_card_sync),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.value,
    required this.max,
    required this.color,
    required this.track,
  });

  final double value;
  final double max;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Container(
      height: value <= 0 || max <= 0 ? 3 : 4 + 30 * (value / max),
      decoration: BoxDecoration(
        color: value <= 0 ? track : color,
        borderRadius: BorderRadius.circular(3),
      ),
    ),
  );
}
