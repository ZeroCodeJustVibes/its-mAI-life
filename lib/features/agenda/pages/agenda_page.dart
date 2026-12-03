// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/features/agenda/data/agenda.dart';
import 'package:its_mai_life/features/agenda/state/agenda_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/features/settings/widgets/settings_rows.dart';

class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key});

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  DavStatus _status = const DavStatus();
  List<DavCollection> _calendars = const [];
  List<DavCollection> _lists = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final agenda = context.read<AgendaController>();
    final status = await DavSource.status();
    final calendars = status.calendar
        ? await DavSource.calendars()
        : const <DavCollection>[];
    final p = agenda.provider;
    final lists = p != null && status.providers[p] == ProviderState.granted
        ? await DavSource.taskLists(p)
        : const <DavCollection>[];
    if (!mounted) return;
    setState(() {
      _status = status;
      _calendars = calendars;
      _lists = lists;
      _loaded = true;
    });
  }

  Future<void> _pick(
    String title,
    List<DavCollection> available,
    List<PickedCollection> picked,
    Future<void> Function(List<PickedCollection>) save,
  ) async {
    final chosen = {for (final p in picked) p.title};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _CollectionPicker(
        title: title,
        available: available,
        chosen: chosen,
      ),
    );
    if (result == null) return;
    await save([
      for (final c in available)
        if (result.contains(c.title)) PickedCollection(c.id, c.title),
    ]);
    if (mounted) {
      unawaited(
        context.read<AgendaController>().refresh(
          habits: context.read<HabitsController>(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final agenda = context.watch<AgendaController>();
    final habits = context.watch<HabitsController>();
    final provider = agenda.provider;
    final hasTaskHabit = habits.habits.any((h) => h.special == 'tasks');
    String names(List<PickedCollection> p, String none) =>
        p.isEmpty ? none : p.map((e) => e.title).join(', ');

    return Scaffold(
      appBar: AppBar(
        title: Text(l.agenda_title),
        actions: [
          IconButton(
            tooltip: l.agenda_refresh,
            onPressed: () async {
              await agenda.refresh(habits: habits);
              await _load();
            },
            icon: const Icon(LucideIcons.refreshCw),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Text(
              _loaded && !_status.supported
                  ? l.agenda_unsupported
                  : l.agenda_intro,
            ),
          ),
          Card(
            child: Column(
              children: [
                if (!_status.calendar)
                  SettingRow(
                    icon: LucideIcons.calendar,
                    title: l.agenda_calendars,
                    subtitle: l.agenda_calendars_none,
                    trailing: FilledButton.tonal(
                      onPressed: !_status.supported
                          ? null
                          : () async {
                              await DavSource.request(['calendar']);
                              await _load();
                            },
                      child: Text(l.agenda_calendar_access),
                    ),
                  )
                else
                  PickerRow(
                    icon: LucideIcons.calendar,
                    title: l.agenda_calendars,
                    subtitle: names(agenda.calendars, l.agenda_calendars_none),
                    value: null,
                    onTap: () => _pick(
                      l.agenda_calendars,
                      _calendars,
                      agenda.calendars,
                      agenda.setCalendars,
                    ),
                  ),
                settingsDivider(context),
                PickerRow(
                  icon: LucideIcons.listChecks,
                  title: l.agenda_task_app,
                  value: provider?.label ?? l.agenda_task_app_none,
                  onTap: () => showOptionSheet(
                    context,
                    title: l.agenda_task_app,
                    options: [
                      l.agenda_task_app_none,
                      for (final p in TaskProvider.values)
                        _status.providers[p] == ProviderState.missing
                            ? '${p.label} (${l.agenda_task_missing})'
                            : p.label,
                    ],
                    index: provider == null ? 0 : provider.index + 1,
                    onSelected: (i) async {
                      final p = i == 0 ? null : TaskProvider.values[i - 1];
                      await agenda.setProvider(p);
                      if (p != null &&
                          _status.providers[p] == ProviderState.denied) {
                        await DavSource.request([p.name]);
                      }
                      await _load();
                    },
                  ),
                ),
                if (provider != null) ...[
                  settingsDivider(context),
                  if (_status.providers[provider] == ProviderState.granted)
                    PickerRow(
                      icon: LucideIcons.list,
                      title: l.agenda_task_lists,
                      subtitle: names(agenda.lists, l.agenda_task_lists_none),
                      value: null,
                      onTap: () => _pick(
                        l.agenda_task_lists,
                        _lists,
                        agenda.lists,
                        agenda.setLists,
                      ),
                    )
                  else
                    SettingRow(
                      icon: LucideIcons.list,
                      title: l.agenda_task_lists,
                      subtitle:
                          _status.providers[provider] == ProviderState.missing
                          ? l.agenda_task_missing
                          : null,
                      trailing: FilledButton.tonal(
                        onPressed:
                            _status.providers[provider] == ProviderState.missing
                            ? null
                            : () async {
                                await DavSource.request([provider.name]);
                                await _load();
                              },
                        child: Text(l.agenda_task_access),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (agenda.hasTasks) ...[
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  PickerRow(
                    icon: LucideIcons.siren,
                    title: l.agenda_urgent_window,
                    subtitle: l.agenda_urgent_window_sub,
                    value: l.agenda_hours(agenda.urgentHours),
                    onTap: () async {
                      final v = await showNumberKeypadDialog(
                        context,
                        title: l.agenda_urgent_window,
                        value: agenda.urgentHours.toDouble(),
                        unit: 'h',
                      );
                      if (v != null && v >= 0) {
                        await agenda.setUrgentHours(v.round());
                      }
                    },
                  ),
                  settingsDivider(context),
                  SettingRow(
                    icon: LucideIcons.squareCheckBig,
                    title: l.agenda_task_habit,
                    subtitle: l.agenda_task_habit_sub,
                    trailing: hasTaskHabit
                        ? const Icon(LucideIcons.check)
                        : FilledButton.tonal(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final added = l.agenda_task_habit_added;
                              await habits.create(
                                name: l.agenda_task_habit_name,
                                icon: 'listChecks',
                                category: '',
                                description: l.agenda_task_habit_sub,
                                color: 0xFF0A84FF,
                                interval: HabitInterval.daily,
                                targetFrequency: 1,
                                reminders: const [],
                                kind: HabitKind.quantitative,
                                perDayTarget: 3,
                                incrementAmount: 1,
                                special: 'tasks',
                              );
                              await agenda.creditHabits(habits);
                              messenger.showSnackBar(
                                SnackBar(content: Text(added)),
                              );
                            },
                            child: Text(l.add_habit),
                          ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              l.agenda_points_hint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionPicker extends StatefulWidget {
  const _CollectionPicker({
    required this.title,
    required this.available,
    required this.chosen,
  });

  final String title;
  final List<DavCollection> available;
  final Set<String> chosen;

  @override
  State<_CollectionPicker> createState() => _CollectionPickerState();
}

class _CollectionPickerState extends State<_CollectionPicker> {
  late final _chosen = {...widget.chosen};

  @override
  Widget build(BuildContext context) {
    final titles = <String>{};
    final unique = [
      for (final c in widget.available)
        if (titles.add(c.title)) c,
    ];
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              widget.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in unique)
                  CheckboxListTile(
                    value: _chosen.contains(c.title),
                    secondary: CircleAvatar(
                      radius: 8,
                      backgroundColor: c.color == null ? null : Color(c.color!),
                    ),
                    title: Text(c.title),
                    subtitle: c.account.isEmpty ? null : Text(c.account),
                    onChanged: (on) => setState(() {
                      on == true
                          ? _chosen.add(c.title)
                          : _chosen.remove(c.title);
                    }),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(_chosen),
              child: Text(context.l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}
