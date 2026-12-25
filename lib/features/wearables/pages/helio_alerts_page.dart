// its mAI life: what the Helio Strap does for the phone: stay connected,
// buzz for notifications and calls, show its health alerts and remind when
// it is off the wrist. The ideas follow unstrap
// (github.com/sayed0am/unstrap, MIT); the settings live natively, so they
// work while the app is closed.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';

/// The texts the native side shows in its notifications, in the app's language.
Map<String, String> helioNativeTexts(AppLocalizations l) => {
  'link_title': 'Helio Strap',
  'link_on': l.hl_n_on,
  'link_off': l.hl_n_off,
  'wear_title': l.hl_n_wear_title,
  'wear_text': l.hl_n_wear_text,
  'alert_title': l.hl_n_alert_title,
  'alert_1': l.hl_n_alert_1('{v}'),
  'alert_2': l.hl_n_alert_2('{v}'),
  'alert_3': l.hl_n_alert_3('{v}'),
  'alert_4': l.hl_n_alert_4('{v}'),
  'alert_5': l.hl_n_alert_5,
  'ch_link': l.hl_ch_link,
  'ch_health': l.hl_ch_health,
  'ch_wear': l.hl_ch_wear,
  // Placeholders the native side fills in.
  'link_pulled': l.hl_n_pulled('{t}'),
  'link_every': l.hl_n_every('{n}'),
  'gap_title': l.hl_n_gap_title('{what}'),
  'gap_text': l.hl_n_gap_text('{what}'),
  'gap_stress': l.hl_n_gap_stress,
  'gap_hrv': l.hl_n_gap_hrv,
  'gap_spo2': l.hl_n_gap_spo2,
  'gap_breath': l.hl_n_gap_breath,
  'rest_title': l.rest_n_title,
  'rest_text': l.rest_n_text('{bpm}', '{base}'),
};

class HelioAlertsPage extends StatefulWidget {
  const HelioAlertsPage({super.key});

  @override
  State<HelioAlertsPage> createState() => _HelioAlertsPageState();
}

class _HelioAlertsPageState extends State<HelioAlertsPage> with WidgetsBindingObserver {
  Map<dynamic, dynamic> _s = const {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_set({'texts': helioNativeTexts(context.l10n)}));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's notification access screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  void _show(Map<dynamic, dynamic> s) => setState(() {
    _s = s;
    _loaded = true;
  });

  Future<void> _load() async {
    final s = await Helio.link();
    if (mounted) _show(s);
  }

  Future<void> _set(Map<String, Object?> changes) async {
    try {
      final s = await Helio.setLink(changes);
      if (mounted) _show(s);
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
  }

  bool _b(String k) => _s[k] == true;
  int _i(String k) => (_s[k] as num?)?.toInt() ?? 0;
  String _str(String k) => '${_s[k] ?? ''}';

  Future<void> _stay(bool on) async {
    if (on && !await HrSensor.permissions()) return;
    await _set({'stay': on});
  }

  Future<void> _pickTime(String key) async {
    final m = _i(key);
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t != null) await _set({key: t.hour * 60 + t.minute});
  }

  String _time(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60).format(context);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final access = _b('access');
    final worn = _s['worn'];
    final apps = [
      for (final a in (_s['apps'] as List? ?? const []))
        if (a is Map) a,
    ];
    final mutedApps = {for (final p in (_s['muted'] as List? ?? const [])) '$p'};
    final patterns = {
      'one': l.hl_pattern_one,
      'two': l.hl_pattern_two,
      'three': l.hl_pattern_three,
      'long': l.hl_pattern_long,
    };
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: muted),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.hl_title)),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(LucideIcons.bluetoothConnected),
                    title: Text(l.hl_stay),
                    subtitle: Text(
                      [
                        l.hl_stay_sub,
                        if (worn == true) l.hl_worn,
                        if (worn == false) l.hl_not_worn,
                      ].join('\n'),
                    ),
                    isThreeLine: true,
                    value: _b('stay'),
                    onChanged: _stay,
                  ),
                ),
                if (_b('stay'))
                  Card(
                    child: ListTile(
                      leading: const Icon(LucideIcons.refreshCw),
                      title: Text(l.hl_pull),
                      subtitle: Text(l.hl_pull_sub),
                      isThreeLine: true,
                      trailing: DropdownButton<int>(
                        key: const ValueKey('pull-every'),
                        value: _s.containsKey('pullEvery') ? _i('pullEvery') : 15,
                        items: [
                          for (final n in const [1, 5, 10, 15, 60, 0])
                            DropdownMenuItem(value: n, child: Text(n == 0 ? l.hl_pull_off : l.hl_pull_min(n))),
                        ],
                        onChanged: (v) => v == null ? null : _set({'pullEvery': v}),
                      ),
                    ),
                  ),
                header(l.hl_section_notify),
                Card(
                  child: Column(
                    children: [
                      if (!access)
                        ListTile(
                          leading: const Icon(LucideIcons.bellRing, color: Color(0xFFFF9F0A)),
                          title: Text(l.hl_access),
                          subtitle: Text(l.hl_access_sub),
                          onTap: Helio.openNotificationAccess,
                        ),
                      SwitchListTile(
                        secondary: const Icon(LucideIcons.bell),
                        title: Text(l.hl_notify),
                        subtitle: Text(l.hl_notify_sub),
                        value: _b('notify'),
                        onChanged: access ? (on) => _set({'notify': on}) : null,
                      ),
                      if (_b('notify')) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final e in patterns.entries)
                                      ChoiceChip(
                                        label: Text(e.value),
                                        selected: _str('pattern') == e.key,
                                        onSelected: (_) => _set({'pattern': e.key}),
                                      ),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => Helio.testBuzz(_str('pattern')).catchError((Object _) {}),
                                icon: const Icon(LucideIcons.vibrate, size: 18),
                                label: Text(l.hl_test),
                              ),
                            ],
                          ),
                        ),
                        ExpansionTile(
                          leading: const Icon(LucideIcons.layoutGrid),
                          title: Text(l.hl_apps),
                          subtitle: Text(l.hl_apps_sub, style: TextStyle(fontSize: 12, color: muted)),
                          children: [
                            if (apps.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(l.hl_apps_none)),
                            for (final a in apps)
                              SwitchListTile(
                                dense: true,
                                title: Text('${a['label']}'),
                                value: !mutedApps.contains('${a['package']}'),
                                onChanged: (on) => _set({
                                  'muted': [
                                    for (final p in mutedApps)
                                      if (p != '${a['package']}') p,
                                    if (!on) '${a['package']}',
                                  ],
                                }),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                header(l.hl_section_calls),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(LucideIcons.phoneIncoming),
                        title: Text(l.hl_calls),
                        value: _b('calls'),
                        onChanged: access ? (on) => _set({'calls': on}) : null,
                      ),
                      if (_b('calls')) ...[
                        ListTile(
                          title: Text(l.hl_call_style),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: SegmentedButton<String>(
                              segments: [
                                ButtonSegment(value: 'steady', label: Text(l.hl_call_steady)),
                                ButtonSegment(value: 'pulsed', label: Text(l.hl_call_pulsed)),
                              ],
                              selected: {_str('callStyle')},
                              onSelectionChanged: (v) => _set({'callStyle': v.first}),
                            ),
                          ),
                        ),
                        ListTile(
                          title: Text(l.hl_call_length),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 6,
                              children: [
                                for (final n in const [0, 5, 10, 15])
                                  ChoiceChip(
                                    label: Text(n == 0 ? l.hl_call_until : l.hl_seconds('$n')),
                                    selected: _i('callLength') == n,
                                    onSelected: (_) => _set({'callLength': n}),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                header(l.hl_quiet),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(LucideIcons.moon),
                        title: Text(l.hl_quiet),
                        subtitle: Text(l.hl_quiet_range(_time(_i('quietFrom')), _time(_i('quietTo')))),
                        value: _b('quiet'),
                        onChanged: (on) => _set({'quiet': on}),
                      ),
                      if (_b('quiet')) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _pickTime('quietFrom'),
                                  child: Text(_time(_i('quietFrom'))),
                                ),
                              ),
                              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–')),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _pickTime('quietTo'),
                                  child: Text(_time(_i('quietTo'))),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SwitchListTile(
                          title: Text(l.hl_quiet_calls),
                          value: _b('quietCalls'),
                          onChanged: (on) => _set({'quietCalls': on}),
                        ),
                      ],
                    ],
                  ),
                ),
                header(l.hl_section_health),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(LucideIcons.heartPulse),
                        title: Text(l.hl_health),
                        subtitle: Text(l.hl_health_sub),
                        value: _b('healthAlerts'),
                        onChanged: (on) => _set({'healthAlerts': on}),
                      ),
                      SwitchListTile(
                        secondary: const Icon(LucideIcons.watch),
                        title: Text(l.hl_wear),
                        subtitle: Text(l.hl_wear_sub),
                        value: _b('wearReminder'),
                        onChanged: (on) => _set({'wearReminder': on}),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
