// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/icons/habit_icons.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/data/recommended.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// Lets the user pick a few recommended habits and adds them in one go.
Future<void> showRecommendedHabits(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _RecommendedSheet(),
  );
}

/// The same list as a page, reachable from Settings and the new-habit form.
class TemplatesPage extends StatelessWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.templates_title)),
      body: const _RecommendedSheet(page: true),
    );
  }
}

class _RecommendedSheet extends StatefulWidget {
  const _RecommendedSheet({this.page = false});

  final bool page;

  @override
  State<_RecommendedSheet> createState() => _RecommendedSheetState();
}

class _RecommendedSheetState extends State<_RecommendedSheet> {
  Set<String>? _picked;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habits = context.watch<HabitsController>();
    final profile = context.watch<ProfileController>().profile;
    final list = [
      for (final r in RecommendedHabit.forProfile(profile))
        // The templates page leaves smart ones to Settings › Smart views.
        if (!(widget.page && r.isSmart) && !r.existsIn(habits.habits, context)) r,
    ];
    final picked = _picked ??= {
      for (final r in list)
        if (r.preselected) r.key,
    };

    Future<void> add() async {
      setState(() => _busy = true);
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final workouts = context.read<WorkoutsController>();
      final agenda = context.read<AgendaController>();
      final done = l.recommended_added(picked.length);
      for (final r in list) {
        if (!picked.contains(r.key)) continue;
        if (!context.mounted) return;
        await r.create(context, habits, profile);
      }
      await workouts.backfill(habits);
      await agenda.creditHabits(habits);
      await HealthSync.sync(habits);
      navigator.pop();
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    }

    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(l.templates_all_added, textAlign: TextAlign.center),
      );
    }
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: widget.page ? double.infinity : MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.page)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  l.recommended_title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, widget.page ? 16 : 0, 20, 8),
              child: Text(l.recommended_sub),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (title, group) in [
                    (l.templates_habits, list.where((r) => !r.isTracker)),
                    (l.templates_trackers, list.where((r) => r.isTracker)),
                  ])
                    if (group.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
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
                      for (final r in group)
                        CheckboxListTile(
                          value: picked.contains(r.key),
                          onChanged: (on) => setState(() {
                            on == true ? picked.add(r.key) : picked.remove(r.key);
                          }),
                          secondary: CircleAvatar(
                            backgroundColor: Color(
                              r.color,
                            ).withValues(alpha: 0.16),
                            child: Icon(
                              HabitIcons.resolve(r.icon),
                              color: Color(r.color),
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(child: Text(r.title(context))),
                              if (r.special.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '✦',
                                  style: TextStyle(color: Color(r.color)),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(r.subtitle(context)),
                        ),
                    ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                onPressed: _busy || picked.isEmpty ? null : add,
                child: Text(l.recommended_add(picked.length)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
