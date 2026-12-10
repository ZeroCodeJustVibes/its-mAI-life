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
import 'package:its_mai_life/core/icons/habit_icons.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/recommended.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/services/health_sync.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/pages/habit_details_page.dart';
import 'package:its_mai_life/features/habits/pages/habit_form_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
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

/// Settings › Smart views: every smart habit and tracker the app knows,
/// each with two switches: active (it exists and records), and shown in
/// full on Home. Tapping an active one opens its settings.
class SmartViewsSettingsPage extends StatefulWidget {
  const SmartViewsSettingsPage({super.key});

  @override
  State<SmartViewsSettingsPage> createState() => _SmartViewsSettingsPageState();
}

class _SmartViewsSettingsPageState extends State<SmartViewsSettingsPage> {
  final _busy = <String>{};

  Future<void> _setActive(RecommendedHabit r, Habit? active, bool on) async {
    final habits = context.read<HabitsController>();
    setState(() => _busy.add(r.key));
    try {
      if (!on) {
        if (active != null) await habits.archive(active.id);
        return;
      }
      // An archived one comes back with its history.
      final archived = habits.archived.where((h) => h.special == r.special).firstOrNull;
      if (archived != null) {
        await habits.restore(archived.id);
      } else {
        final profile = context.read<ProfileController>().profile;
        final workouts = context.read<WorkoutsController>();
        await r.create(context, habits, profile);
        await workouts.backfill(habits);
        await HealthSync.sync(habits);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(r.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final habits = context.watch<HabitsController>().habits;
    final smart = [
      for (final r in RecommendedHabit.all)
        if (r.isSmart) r,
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
              child: Text(l.smart_settings_help, style: TextStyle(fontSize: 13, color: muted)),
            ),
            for (final (title, group) in [
              (l.templates_habits, smart.where((r) => !r.isTracker)),
              (l.templates_trackers, smart.where((r) => r.isTracker)),
            ]) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title.toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        l.smart_active,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        l.smart_home,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ),
                  ],
                ),
              ),
              Card(
                child: Column(
                  children: [
                    for (final (i, r) in group.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 60),
                      _SmartRow(
                        recommended: r,
                        habit: habits.where((h) => h.special == r.special).firstOrNull,
                        busy: _busy.contains(r.key),
                        onActive: (h, on) => _setActive(r, h, on),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SmartRow extends StatelessWidget {
  const _SmartRow({required this.recommended, required this.habit, required this.busy, required this.onActive});

  final RecommendedHabit recommended;
  final Habit? habit;
  final bool busy;
  final void Function(Habit? habit, bool on) onActive;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final h = habit;
    final color = h?.color ?? Color(recommended.color);
    final home = h != null && HomeTrackers.shows(h.id);
    return InkWell(
      onTap: h == null ? null : () => showSmartSettings(context, h),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.16),
              child: Icon(h != null ? smartIcon(h) : HabitIcons.resolve(recommended.icon), color: color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h?.name ?? recommended.title(context), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    h == null ? recommended.subtitle(context) : (home ? l.smart_on_home : l.smart_in_views),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: context.tokens.muted),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 64,
              child: busy
                  ? const Center(
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : Switch(
                      value: h != null,
                      onChanged: (on) => onActive(h, on),
                    ),
            ),
            SizedBox(
              width: 64,
              child: Switch(
                value: home,
                onChanged: h == null ? null : (on) => HomeTrackers.setShown(h.id, on),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
