// its mAI life: settings for the smart habits and trackers. Each can sit
// on Home as its full card instead of only behind the Smart views row,
// and opens its edit form, its history and its health values from here.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/pages/habit_form_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/today/today_life.dart';
import 'package:its_mai_life/features/trackers/widgets/log_trackers.dart';
import 'package:its_mai_life/features/wearables/pages/metric_page.dart';

/// Which smart cards show on Home by themselves.
class HomeTrackers {
  const HomeTrackers._();

  static const storeKey = 'lifeHomeTrackers';
  static final revision = ValueNotifier(0);

  static Set<String> get ids => {
    for (final v in LocalStore.setting<List<dynamic>>(storeKey, const [])) '$v',
  };

  static bool shows(String habitId) => ids.contains(habitId);

  static Future<void> setShown(String habitId, bool on) async {
    final next = ids;
    on ? next.add(habitId) : next.remove(habitId);
    await LocalStore.writeSetting(storeKey, next.toList());
    revision.value++;
  }
}

/// The health values that belong to a tracker, for its settings.
List<HealthMetric> metricsOf(Habit h) => switch (h.special) {
  'heart' => const [HealthMetric.resting, HealthMetric.hrv, HealthMetric.heartAvg, HealthMetric.maxHr],
  'sleep' => const [HealthMetric.sleep, HealthMetric.sleepScore, HealthMetric.spo2, HealthMetric.breathing],
  'steps' => const [HealthMetric.steps],
  'weight' => const [HealthMetric.weight],
  'recovery' => const [HealthMetric.readiness, HealthMetric.stress, HealthMetric.hrv, HealthMetric.resting],
  _ => const [],
};

/// A smart card's settings: on Home or not, edit, history, health values.
Future<void> showSmartSettings(BuildContext context, Habit habit, {VoidCallback? onOpen}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => _SmartSettingsSheet(habitId: habit.id, onOpen: onOpen),
);

class _SmartSettingsSheet extends StatelessWidget {
  const _SmartSettingsSheet({required this.habitId, this.onOpen});

  final String habitId;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = context.watch<HabitsController>().byId(habitId);
    if (habit == null) return const SizedBox.shrink();
    final metrics = metricsOf(habit);
    void go(Widget page) {
      Navigator.of(context).pop();
      AppNavigator.push(page);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: Icon(smartIcon(habit), color: habit.color),
              title: Text(
                habit.name,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              subtitle: Text(habit.isTracker ? l.tracker_card_badge : l.special_card_badge),
            ),
            ValueListenableBuilder(
              valueListenable: HomeTrackers.revision,
              builder: (context, _, _) => SwitchListTile(
                secondary: const Icon(LucideIcons.house),
                title: Text(l.smart_show_home),
                subtitle: Text(l.smart_show_home_sub),
                value: HomeTrackers.shows(habit.id),
                onChanged: (on) => HomeTrackers.setShown(habit.id, on),
              ),
            ),
            ListTile(
              leading: const Icon(LucideIcons.pencil),
              title: Text(l.smart_edit),
              subtitle: Text(l.smart_edit_sub),
              onTap: () => go(HabitFormPage(habit: habit)),
            ),
            ListTile(
              leading: const Icon(LucideIcons.chartLine),
              title: Text(l.tracker_habit_details),
              onTap: () {
                if (onOpen != null) {
                  Navigator.of(context).pop();
                  onOpen!();
                } else {
                  go(HabitDetailsPage(habitId: habit.id));
                }
              },
            ),
            if (habit.special == 'caffeine' || habit.special == 'alcohol')
              ListTile(
                leading: const Icon(LucideIcons.cupSoda),
                title: Text(l.drink_settings),
                subtitle: Text(l.drink_settings_sub),
                onTap: () => go(DrinkSettingsPage(caffeine: habit.special == 'caffeine')),
              ),
            if (metrics.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  l.metric_all,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: context.tokens.muted),
                ),
              ),
              for (final m in metrics)
                ListTile(
                  leading: Icon(m.icon, color: m.color),
                  title: Text(m.title(context)),
                  trailing: Text(
                    m.latest() == null ? '–' : m.format(m.latest()!.$2),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () => go(MetricPage(metric: m)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Settings › Smart views: every smart card, whether it shows on Home, and
/// its settings.
class SmartViewsSettingsPage extends StatelessWidget {
  const SmartViewsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final smart = [
      for (final h in context.watch<HabitsController>().habits)
        if (hasSmartCard(h)) h,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.smart_views)),
      body: ValueListenableBuilder(
        valueListenable: HomeTrackers.revision,
        builder: (context, _, _) => ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Text(
                l.smart_settings_help,
                style: TextStyle(fontSize: 13, color: context.tokens.muted),
              ),
            ),
            if (smart.isNotEmpty)
              Card(
                child: Column(
                  children: [
                    for (final h in smart)
                      SwitchListTile(
                        secondary: Icon(smartIcon(h), color: h.color),
                        title: Text(h.name),
                        subtitle: Text(
                          HomeTrackers.shows(h.id) ? l.smart_on_home : l.smart_in_views,
                        ),
                        value: HomeTrackers.shows(h.id),
                        onChanged: (on) => HomeTrackers.setShown(h.id, on),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (final h in smart)
                    ListTile(
                      leading: const Icon(LucideIcons.settings2),
                      title: Text(l.smart_settings_of(h.name)),
                      trailing: const Icon(LucideIcons.chevronRight),
                      onTap: () => showSmartSettings(context, h),
                    ),
                  ListTile(
                    leading: const Icon(LucideIcons.plus),
                    title: Text(l.smart_add),
                    onTap: () => showRecommendedHabits(context),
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
