// its mAI life: check-in settings: task lengths, when the audit is
// recommended, the evening warning signs, reminders and clean-only trends.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart';
import 'package:its_mai_life/features/checkin/data/checkin_reminders.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';

class CheckinSettingsPage extends StatefulWidget {
  const CheckinSettingsPage({super.key});

  @override
  State<CheckinSettingsPage> createState() => _CheckinSettingsPageState();
}

class _CheckinSettingsPageState extends State<CheckinSettingsPage> {
  CheckinPrefs _prefs = CheckinStore.prefs();

  Future<void> _save(CheckinPrefs prefs) async {
    setState(() => _prefs = prefs);
    await CheckinStore.savePrefs(prefs);
  }

  Future<T?> _pick<T>(
    String title,
    List<T> options,
    String Function(T) label,
    T current,
  ) =>
      showDialog<T>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(title),
          children: [
            for (final o in options)
              ListTile(
                title: Text(label(o)),
                trailing: o == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(context).pop(o),
              ),
          ],
        ),
      );

  String _clock(int hour) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay(hour: hour % 24, minute: 0),
        alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat,
      );

  String _minuteClock(int minute) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay(hour: (minute ~/ 60) % 24, minute: minute % 60),
        alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat,
      );

  Widget _seconds(
    String title,
    int value,
    List<int> options,
    CheckinPrefs Function(int) apply,
  ) {
    final l = context.l10n;
    return ListTile(
      title: Text(title),
      trailing: Text(l.checkin_seconds(value)),
      onTap: () async {
        final v = await _pick(title, options, l.checkin_seconds, value);
        if (v != null) await _save(apply(v));
      },
    );
  }

  Future<void> _pickTriggers(List<Habit> habits) async {
    final chosen = {..._prefs.triggerHabits};
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(l.checkin_set_triggers),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final h in habits)
                  CheckboxListTile(
                    value: chosen.contains(h.id),
                    title: Text(h.name),
                    onChanged: (v) => set(
                      () => v == true ? chosen.add(h.id) : chosen.remove(h.id),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await _save(_prefs.copyWith(triggerHabits: chosen));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habitsController = context.watch<HabitsController>();
    final habits = [
      for (final h in habitsController.habits)
        if (!h.isArchived && h.special != 'checkin') h,
    ];
    final checkin = habitsController.habits
        .where((h) => h.special == 'checkin' && !h.isArchived)
        .firstOrNull;
    final wake = context.watch<ProfileController>().profile.wakeMinute;
    final triggerNames = [
      for (final h in habits)
        if (_prefs.triggerHabits.contains(h.id)) h.name,
    ];
    Widget head(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(l.checkin_settings)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (checkin != null) ...[
            head(l.checkin_set_reminders),
            SwitchListTile(
              title: Text(l.checkin_set_reminders_on),
              subtitle: Text(
                l.checkin_set_reminders_sub(
                  _minuteClock(wake + checkinMainDelay),
                  _minuteClock(wake + checkinFallbackDelay),
                ),
              ),
              value: hasCheckinReminders(checkin),
              onChanged: (on) => habitsController.update(
                checkin.copyWith(
                  reminders: checkinReminders(
                    checkin,
                    on: on,
                    wakeMinute: wake,
                    main: l.checkin_remind_main,
                    fallback: l.checkin_remind_fallback,
                  ),
                ),
              ),
            ),
          ],
          head(l.checkin_set_lengths),
          _seconds(
            l.checkin_set_pvt_focus,
            _prefs.pvtFocusSeconds,
            const [60, 75, 90, 120, 180],
            (v) => _prefs.copyWith(pvtFocusSeconds: v),
          ),
          _seconds(
            l.checkin_set_pvt_audit,
            _prefs.pvtAuditSeconds,
            const [60, 90, 120, 180],
            (v) => _prefs.copyWith(pvtAuditSeconds: v),
          ),
          _seconds(
            l.checkin_set_stroop,
            _prefs.stroopSeconds,
            const [30, 45, 60, 90],
            (v) => _prefs.copyWith(stroopSeconds: v),
          ),
          _seconds(
            l.checkin_set_nback,
            _prefs.nbackSeconds,
            const [30, 45, 60, 90],
            (v) => _prefs.copyWith(nbackSeconds: v),
          ),
          head(l.checkin_set_advice),
          ListTile(
            title: Text(l.checkin_set_sleep),
            trailing: Text(formatDuration(
              Duration(minutes: (_prefs.sleepHours * 60).round()),
            )),
            onTap: () async {
              final v = await _pick(
                l.checkin_set_sleep,
                const [5.5, 6.0, 6.5, 7.0, 7.5],
                (h) => formatDuration(Duration(minutes: (h * 60).round())),
                _prefs.sleepHours,
              );
              if (v != null) await _save(_prefs.copyWith(sleepHours: v));
            },
          ),
          ListTile(
            title: Text(l.checkin_set_eff),
            subtitle: Text(l.checkin_set_eff_sub),
            trailing: Text('${_prefs.efficiencyPct} %'),
            onTap: () async {
              final v = await _pick(
                l.checkin_set_eff,
                const [75, 80, 85, 90],
                (p) => '$p %',
                _prefs.efficiencyPct,
              );
              if (v != null) await _save(_prefs.copyWith(efficiencyPct: v));
            },
          ),
          ListTile(
            title: Text(l.checkin_set_triggers),
            subtitle: Text(
              triggerNames.isEmpty
                  ? '${l.checkin_set_triggers_sub}\n${l.checkin_set_triggers_none}'
                  : '${l.checkin_set_triggers_sub}\n${triggerNames.join(', ')}',
            ),
            isThreeLine: true,
            onTap: () => _pickTriggers(habits),
          ),
          ListTile(
            title: Text(l.checkin_set_trigger_hour),
            subtitle: Text(l.checkin_set_trigger_hour_sub),
            trailing: Text(_clock(_prefs.triggerHour)),
            onTap: () async {
              final v = await _pick(
                l.checkin_set_trigger_hour,
                const [17, 18, 19, 20, 21, 22],
                _clock,
                _prefs.triggerHour,
              );
              if (v != null) await _save(_prefs.copyWith(triggerHour: v));
            },
          ),
          ListTile(
            title: Text(l.checkin_set_workout),
            trailing: Text(_clock(_prefs.lateWorkoutHour)),
            onTap: () async {
              final v = await _pick(
                l.checkin_set_workout,
                const [17, 18, 19, 20, 21],
                _clock,
                _prefs.lateWorkoutHour,
              );
              if (v != null) await _save(_prefs.copyWith(lateWorkoutHour: v));
            },
          ),
          ListTile(
            title: Text(l.checkin_set_hr),
            subtitle: Text(l.checkin_set_hr_sub),
            trailing: Text('${_prefs.hardHr} bpm'),
            onTap: () async {
              final v = await _pick(
                l.checkin_set_hr,
                const [120, 130, 140, 150, 160],
                (b) => '$b bpm',
                _prefs.hardHr,
              );
              if (v != null) await _save(_prefs.copyWith(hardHr: v));
            },
          ),
          head(l.checkin_stats_title),
          SwitchListTile(
            title: Text(l.checkin_set_clean),
            subtitle: Text(l.checkin_set_clean_sub),
            value: _prefs.cleanOnly,
            onChanged: (v) => _save(_prefs.copyWith(cleanOnly: v)),
          ),
        ],
      ),
    );
  }
}
