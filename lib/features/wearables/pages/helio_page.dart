// its mAI life: the Amazfit Helio Strap: pairing with the Zepp key, sync,
// live heart rate, find, the strap's health settings, alarms, profile,
// restart and its log. Built on unstrap's protocol
// (github.com/sayed0am/unstrap, MIT).
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/profile/state/profile_controller.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/wearables/pages/helio_alerts_page.dart';
import 'package:its_mai_life/features/wearables/pages/helio_firmware_page.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';

const _helioColor = Color(0xFFFF9F0A);

/// Gadgetbridge's guide to reading the key on a computer, for accounts that
/// can't sign in inside the app (Google, Apple and the like).
const _computerGuide = 'https://gadgetbridge.org/basics/pairing/huami-xiaomi-server/#on-a-computer';

class HelioPage extends StatefulWidget {
  const HelioPage({super.key});

  @override
  State<HelioPage> createState() => _HelioPageState();
}

class _HelioPageState extends State<HelioPage> {
  Timer? _poll;
  HelioState _state = const HelioState();
  Map<int, ({int? value, List<int>? choices, int type})>? _health;
  ({List<HelioAlarm> alarms, int max, bool smart})? _alarms;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_state.live) unawaited(Helio.live(false));
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = await Helio.state();
    if (mounted) setState(() => _state = s);
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Runs [work] with the buttons held, telling the user when it fails.
  Future<T?> _run<T>(Future<T> Function() work) async {
    if (_working) return null;
    if (!await HrSensor.permissions()) return null;
    setState(() => _working = true);
    try {
      return await work();
    } on PlatformException catch (e) {
      if (mounted) _say(context.l10n.helio_failed(e.message ?? e.code));
      return null;
    } finally {
      if (mounted) setState(() => _working = false);
      unawaited(_refresh());
    }
  }

  Future<void> _signIn() async {
    final l = context.l10n;
    final out = await Helio.signIn(
      title: l.helio_zepp_title,
      note: l.helio_zepp_note,
      close: l.cancel,
      fetching: l.helio_zepp_fetching,
      thirdParty: l.helio_zepp_third_party,
    );
    if (!mounted || out == null) return;
    final address = out['address'] as String?;
    final key = out['key'] as String?;
    if (address != null && key != null) {
      await Helio.pair(address, key);
      if (mounted) setState(() {});
      unawaited(_sync());
      return;
    }
    _say(switch (out['error']) {
      'noStrap' => l.helio_zepp_no_strap,
      'noKey' => l.helio_zepp_no_key,
      final Object? e => l.helio_failed('$e'),
    });
  }

  Future<void> _manual() async {
    final l = context.l10n;
    final address = TextEditingController(text: Helio.address);
    final key = TextEditingController();
    // A short scan, so a strap nearby fills in its address.
    var scan = const <FoundSensor>[];
    if (await HrSensor.permissions() && await HrSensor.scanStart()) {
      await Future<void>.delayed(const Duration(seconds: 4));
      scan = await HrSensor.scanResults();
      await HrSensor.scanStop();
    }
    if (!mounted) return;
    final straps = [
      for (final r in scan)
        if (r.name.toLowerCase().contains('helio') || r.name.toLowerCase().contains('amazfit')) r,
    ];
    if (address.text.isEmpty && straps.isNotEmpty) address.text = straps.first.address;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.helio_manual),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.helio_manual_body, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 12),
              TextField(
                controller: address,
                decoration: InputDecoration(labelText: l.helio_address, hintText: 'AA:BB:CC:DD:EE:FF'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: key,
                decoration: InputDecoration(labelText: l.helio_key, hintText: '0123456789abcdef…'),
              ),
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(_computerGuide), mode: LaunchMode.externalApplication),
                icon: const Icon(LucideIcons.externalLink, size: 16),
                label: Text(l.helio_key_guide),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l.helio_pair)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final a = Helio.normalizeAddress(address.text);
    final k = Helio.normalizeKey(key.text);
    if (a == null || k == null) {
      _say(a == null ? l.helio_bad_address : l.helio_bad_key);
      return;
    }
    await Helio.pair(a, k);
    if (mounted) setState(() {});
    unawaited(_sync());
  }

  Future<void> _sync() async {
    final l = context.l10n;
    final habits = context.read<HabitsController>();
    final workouts = context.read<WorkoutsController>();
    final r = await _run(() => HelioSync.sync(habits: habits, workouts: workouts));
    if (!mounted) return;
    if (r == null) {
      if (_state.error case final e?) _say(l.helio_failed(e));
      return;
    }
    _say(l.helio_synced(r.minutes, r.nights, r.workouts));
    setState(() {});
  }

  Future<void> _forget() async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.helio_forget),
        content: Text(l.helio_forget_body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l.helio_forget)),
        ],
      ),
    );
    if (ok != true) return;
    await Helio.forget();
    if (mounted) {
      setState(() {
        _health = null;
        _alarms = null;
      });
    }
  }

  Future<void> _loadHealth() async {
    final h = await _run(Helio.health);
    if (h != null && mounted) setState(() => _health = h);
  }

  Future<void> _setHealth(int setting, int value) async {
    final h = await _run(() => Helio.setHealth(setting, value));
    if (h != null && mounted) setState(() => _health = h);
  }

  Future<void> _loadAlarms() async {
    final a = await _run(Helio.alarms);
    if (a != null && mounted) setState(() => _alarms = a);
  }

  Future<void> _editAlarm(HelioAlarm? alarm) async {
    final list = _alarms;
    if (list == null) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: alarm == null
          ? const TimeOfDay(hour: 7, minute: 0)
          : TimeOfDay(hour: alarm.hour, minute: alarm.minute),
    );
    if (picked == null) return;
    final HelioAlarm next;
    if (alarm == null) {
      final used = {for (final a in list.alarms) a.index};
      final free = [for (var i = 0; i < list.max; i++) i].where((i) => !used.contains(i));
      if (free.isEmpty) return;
      next = HelioAlarm(index: free.first, hour: picked.hour, minute: picked.minute);
    } else {
      next = alarm.copyWith(hour: picked.hour, minute: picked.minute);
    }
    final ok = await _run(() => Helio.saveAlarm(next, isNew: alarm == null));
    if (ok == true) await _loadAlarms();
  }

  Future<void> _sendProfile() async {
    final l = context.l10n;
    final p = context.read<ProfileController>().profile;
    final ok = await _run(
      () => Helio.setProfile(
        birthYear: p.birthDate?.year,
        gender: switch (p.sex) {
          ProfileSex.male => 'male',
          ProfileSex.female => 'female',
          ProfileSex.other => 'other',
          ProfileSex.unspecified => null,
        },
        heightCm: p.heightCm > 0 ? p.heightCm.round() : null,
        weightKg: p.weightKg > 0 ? p.weightKg : null,
      ),
    );
    if (ok != null && mounted) _say(ok ? l.helio_profile_sent : l.helio_profile_unsupported);
  }

  Future<void> _showLog() async {
    final text = await Helio.log();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.helio_log),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            reverse: true,
            child: SelectableText(
              text.isEmpty ? '—' : text,
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final ok = await _run(Helio.rereadNights);
              if (ok == true && context.mounted) {
                Navigator.pop(context);
                _say(this.context.l10n.helio_reread_done);
              }
            },
            child: Text(context.l10n.helio_reread_nights),
          ),
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: text)),
            child: Text(context.l10n.helio_copy),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.close)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Helio Strap'),
        actions: [
          IconButton(tooltip: l.helio_log, onPressed: _showLog, icon: const Icon(LucideIcons.scrollText)),
        ],
      ),
      body: ValueListenableBuilder(
        valueListenable: Helio.revision,
        builder: (context, _, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: Helio.paired ? _paired(context) : _unpaired(context),
        ),
      ),
    );
  }

  List<Widget> _unpaired(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    return [
      const Icon(LucideIcons.activity, size: 48, color: _helioColor),
      const SizedBox(height: 12),
      Text(l.helio_intro, style: const TextStyle(fontSize: 15)),
      const SizedBox(height: 8),
      Text(l.helio_intro_key, style: TextStyle(fontSize: 13, color: muted)),
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: Helio.supported ? _signIn : null,
        icon: const Icon(LucideIcons.logIn),
        label: Text(l.helio_zepp_sign_in),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: Helio.supported ? _manual : null,
        icon: const Icon(LucideIcons.keyRound),
        label: Text(l.helio_manual),
      ),
      const SizedBox(height: 20),
      Text(l.helio_credit, style: TextStyle(fontSize: 12, color: muted)),
    ];
  }

  List<Widget> _paired(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final s = _state;
    final synced = Helio.lastSync;
    final battery = s.battery ?? Helio.lastBattery;
    final today = strapDays.on(AppClock.today()) ?? strapDays.on(AppClock.today().addDays(-1));
    final status = switch (s.status) {
      'connecting' => l.sensor_connecting,
      'syncing' => l.helio_syncing(s.step),
      'connected' => l.sensor_connected,
      _ => l.helio_idle,
    };
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.activity, color: _helioColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(Helio.address, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(status, style: TextStyle(fontSize: 12.5, color: muted)),
                      ],
                    ),
                  ),
                  if (battery != null)
                    Chip(
                      avatar: Icon(s.charging ? LucideIcons.batteryCharging : LucideIcons.battery, size: 16),
                      label: Text('$battery %'),
                    ),
                ],
              ),
              if (s.status == 'syncing') ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(value: s.progress > 0 ? s.progress : null),
              ],
              const SizedBox(height: 8),
              Text(
                [
                  synced == null
                      ? l.helio_never
                      : l.helio_last_sync(
                          '${synced.dayKey} ${TimeOfDay.fromDateTime(synced).format(context)}',
                        ),
                  if (s.firmware != null) 'Firmware ${s.firmware}',
                ].join(' · '),
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ValueListenableBuilder(
                    valueListenable: HelioSync.busy,
                    builder: (context, busy, _) => FilledButton.icon(
                      onPressed: busy || _working ? null : _sync,
                      icon: const Icon(LucideIcons.download, size: 18),
                      label: Text(l.helio_sync),
                    ),
                  ),
                  if (s.finding)
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await _run(() => Helio.find(on: false));
                        await _refresh();
                      },
                      icon: const Icon(LucideIcons.circleStop, size: 18),
                      label: Text(l.helio_find_stop),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _working
                          ? null
                          : () async {
                              await _run(() => Helio.find());
                              await _refresh();
                            },
                      icon: const Icon(LucideIcons.vibrate, size: 18),
                      label: Text(l.helio_find),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      if (today != null) _TodayTiles(day: today),
      Card(
        child: SwitchListTile(
          secondary: Icon(LucideIcons.heartPulse, color: s.live ? const Color(0xFFFF375F) : null),
          title: Text(l.helio_live),
          subtitle: Text(
            s.live ? (s.hr != null ? '${s.hr} bpm' : l.sensor_connecting) : l.helio_live_sub,
          ),
          value: s.live,
          onChanged: _working ? null : (on) => _run(() => Helio.live(on)),
        ),
      ),
      _section(l.helio_health, LucideIcons.slidersHorizontal, _health == null ? _loadHealth : null, [
        if (_health case final h?) ..._healthRows(context, h),
      ]),
      _section(l.helio_alarms, LucideIcons.alarmClock, _alarms == null ? _loadAlarms : null, [
        if (_alarms case final a?) ...[
          for (final alarm in a.alarms)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                TimeOfDay(hour: alarm.hour, minute: alarm.minute).format(context),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(_days(context, alarm.days)),
              onTap: () => _editAlarm(alarm),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: alarm.enabled,
                    onChanged: _working
                        ? null
                        : (on) async {
                            final ok = await _run(() => Helio.saveAlarm(alarm.copyWith(enabled: on), isNew: false));
                            if (ok == true) await _loadAlarms();
                          },
                  ),
                  IconButton(
                    tooltip: l.delete,
                    onPressed: _working
                        ? null
                        : () async {
                            final ok = await _run(() => Helio.deleteAlarm(alarm.index));
                            if (ok == true) await _loadAlarms();
                          },
                    icon: const Icon(LucideIcons.trash2, size: 18),
                  ),
                ],
              ),
            ),
          if (a.alarms.length < a.max)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _working ? null : () => _editAlarm(null),
                icon: const Icon(LucideIcons.plus, size: 18),
                label: Text(l.helio_alarm_add),
              ),
            ),
        ],
      ]),
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.bellRing),
              title: Text(l.hl_title),
              subtitle: Text(l.hl_sub),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HelioAlertsPage())),
            ),
            ListTile(
              leading: const Icon(LucideIcons.cpu),
              title: Text(l.fw_title),
              subtitle: s.firmware == null ? null : Text(s.firmware!),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => HelioFirmwarePage(installed: s.firmware)),
              ),
            ),
            ListTile(
              leading: const Icon(LucideIcons.userRound),
              title: Text(l.helio_profile),
              subtitle: Text(l.helio_profile_sub),
              onTap: _working ? null : _sendProfile,
            ),
            ListTile(
              leading: const Icon(LucideIcons.rotateCw),
              title: Text(l.helio_restart),
              onTap: _working ? null : () => _run(Helio.restart),
            ),
            ListTile(
              leading: const Icon(LucideIcons.unlink, color: Color(0xFFFF453A)),
              title: Text(l.helio_forget),
              onTap: _forget,
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text(l.helio_credit, style: TextStyle(fontSize: 12, color: muted)),
    ];
  }

  String _days(BuildContext context, int days) {
    final l = context.l10n;
    if (days == 0) return l.helio_alarm_once;
    if (days == 0x7F) return l.helio_alarm_daily;
    final names = MaterialLocalizations.of(context).narrowWeekdays;
    // narrowWeekdays starts on Sunday; the strap's bit 0 is Monday.
    return [
      for (var i = 0; i < 7; i++)
        if (days & (1 << i) != 0) names[(i + 1) % 7],
    ].join(' ');
  }

  Widget _section(String title, IconData icon, VoidCallback? load, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              if (load != null) TextButton(onPressed: _working ? null : load, child: Text(context.l10n.helio_read)),
            ],
          ),
          ...children,
        ],
      ),
    ),
  );

  List<Widget> _healthRows(BuildContext context, Map<int, ({int? value, List<int>? choices, int type})> h) {
    final l = context.l10n;
    String interval(int v) => switch (v) {
      0 => l.helio_off,
      HelioSetting.continuous => l.helio_hr_continuous,
      _ => l.helio_every_minutes(v),
    };
    Widget toggle(int key, String title, [String? sub]) {
      final s = h[key];
      if (s == null) return const SizedBox.shrink();
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: sub == null ? null : Text(sub),
        value: (s.value ?? 0) != 0,
        onChanged: _working ? null : (on) => _setHealth(key, on ? 1 : 0),
      );
    }

    Widget choice(int key, String title, String Function(int) label) {
      final s = h[key];
      if (s == null) return const SizedBox.shrink();
      final options = {...?s.choices, ?s.value}.toList()..sort();
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        trailing: options.length < 2
            ? Text(s.value == null ? '—' : label(s.value!))
            : DropdownButton<int>(
                value: s.value,
                items: [for (final o in options) DropdownMenuItem(value: o, child: Text(label(o)))],
                onChanged: _working ? null : (v) => v == null ? null : _setHealth(key, v),
              ),
      );
    }

    String bpm(int v) => v == 0 ? l.helio_off : '$v bpm';
    String pct(int v) => v == 0 ? l.helio_off : '$v %';
    return [
      choice(HelioSetting.hrInterval, l.helio_hr_interval, interval),
      toggle(HelioSetting.activityHr, l.helio_activity_hr),
      choice(HelioSetting.highHrAlert, l.helio_high_hr, bpm),
      choice(HelioSetting.lowHrAlert, l.helio_low_hr, bpm),
      toggle(HelioSetting.stress, l.helio_stress),
      toggle(HelioSetting.smartSpo2, l.helio_spo2),
      choice(HelioSetting.lowSpo2Alert, l.helio_low_spo2, pct),
      if (_otherHealth(h) case final rest when rest.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: Text(l.helio_more_settings(rest.length)),
          subtitle: Text(l.helio_more_settings_sub, style: const TextStyle(fontSize: 12)),
          children: [
            for (final k in rest)
              switch (h[k]!) {
                final s when s.type == _typeBool => toggle(k, l.helio_setting_key(_hexKey(k))),
                final s when s.type == _typeEnum => choice(k, l.helio_setting_key(_hexKey(k)), (v) => '$v'),
                final s => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.helio_setting_key(_hexKey(k))),
                  trailing: Text(s.value == null ? '—' : '${s.value}'),
                ),
              },
          ],
        ),
    ];
  }

  static const _typeBool = 0x0B;
  static const _typeEnum = 0x10;

  static const _knownHealth = {
    HelioSetting.hrInterval,
    HelioSetting.activityHr,
    HelioSetting.highHrAlert,
    HelioSetting.lowHrAlert,
    HelioSetting.stress,
    HelioSetting.smartSpo2,
    HelioSetting.lowSpo2Alert,
    HelioSetting.calorieTarget,
  };

  /// Every health key the strap reports beyond the ones named above.
  static List<int> _otherHealth(Map<int, ({int? value, List<int>? choices, int type})> h) =>
      (h.keys.where((k) => !_knownHealth.contains(k)).toList()..sort());

  static String _hexKey(int k) => '$k (0x${k.toRadixString(16).padLeft(2, '0').toUpperCase()})';
}

/// The strap's own figures for the last day: readiness, sleep score,
/// stress, PAI and skin temperature.
class _TodayTiles extends StatelessWidget {
  const _TodayTiles({required this.day});

  final StrapDay day;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final tiles = [
      if (day.readiness case final r?) (l.helio_readiness, '$r'),
      if (day.sleepScore case final s?) (l.helio_sleep_score, '$s'),
      if (day.stress case final s?) (l.helio_stress_avg, '$s'),
      if (day.pai case final p?) ('PAI', '${p.round()} · ${day.paiTotal?.round() ?? '—'}'),
      if (day.skin case final t?) (l.helio_skin, '${t.toStringAsFixed(1)} °C'),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 16,
          runSpacing: 10,
          children: [
            for (final (label, value) in tiles)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text(label, style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
