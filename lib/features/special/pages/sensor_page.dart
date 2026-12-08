// its mAI life: find, test and pair a Bluetooth heart rate sensor (chest or
// arm strap) for workouts.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/special/widgets/sensor_widgets.dart';
import 'package:its_mai_life/features/trackers/widgets/tracker_charts.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/wearables/pages/helio_page.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';

String sensorLocation(BuildContext context, int code) {
  final l = context.l10n;
  return switch (code) {
    1 => l.sensor_loc_chest,
    2 => l.sensor_loc_wrist,
    3 => l.sensor_loc_finger,
    4 => l.sensor_loc_hand,
    5 => l.sensor_loc_ear,
    6 => l.sensor_loc_foot,
    _ => l.sensor_loc_other,
  };
}

class SensorPage extends StatefulWidget {
  const SensorPage({super.key});

  @override
  State<SensorPage> createState() => _SensorPageState();
}

class _SensorPageState extends State<SensorPage> {
  Timer? _poll;
  bool _scanning = false;
  bool _allowed = true;
  bool _bluetooth = true;
  List<FoundSensor> _found = const [];
  String? _testing;
  SensorState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final saved = context.read<WorkoutsController>().prefs.sensorAddress;
      await _scan();
      if (saved.isNotEmpty && mounted) await _test(saved);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(HrSensor.scanStop());
    // A sensor kept only for the test lets go; a recording keeps its own.
    unawaited(HrSensor.bandLive(false));
    if (!_recording) unawaited(HrSensor.disconnect());
    super.dispose();
  }

  bool get _recording => context.read<WorkoutRecorder>().isRecording;

  Future<void> _scan() async {
    final allowed = await HrSensor.permissions();
    final on = await HrSensor.enabled();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _bluetooth = on;
    });
    if (!allowed || !on) return;
    final ok = await HrSensor.scanStart();
    if (!mounted) return;
    setState(() => _scanning = ok);
    _poll?.cancel();
    var ticks = 0;
    _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
      ticks++;
      final found = await HrSensor.scanResults();
      final state = _testing == null ? null : await HrSensor.state();
      // A band sends live heart rate only when asked, and is noted as a
      // band so its log and steps are read.
      if (state != null && state.band && state.address != null) {
        unawaited(BandSync.remember(state.address!));
      }
      if (ticks == 20) {
        await HrSensor.scanStop();
        if (mounted) setState(() => _scanning = false);
      }
      if (!mounted) return;
      setState(() {
        _found = found;
        _state = state;
      });
    });
  }

  Future<void> _test(String address) async {
    setState(() {
      _testing = address;
      _state = null;
    });
    await HrSensor.connect(address);
    await HrSensor.bandLive(true);
  }

  Future<void> _use(FoundSensor? found) async {
    final controller = context.read<WorkoutsController>();
    final s = _state;
    final address = found?.address ?? _testing;
    if (address == null) return;
    final name = found?.name.isNotEmpty == true
        ? found!.name
        : s != null && s.name.isNotEmpty
        ? s.name
        : address;
    await controller.setPrefs(
      controller.prefs.copyWith(
        sensorAddress: address,
        sensorName: name,
        useSensor: true,
      ),
    );
  }

  Future<void> _forget() async {
    final controller = context.read<WorkoutsController>();
    await controller.setPrefs(
      controller.prefs.copyWith(sensorAddress: '', sensorName: ''),
    );
    await HrSensor.disconnect();
    setState(() {
      _testing = null;
      _state = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final prefs = context.watch<WorkoutsController>().prefs;
    final muted = context.tokens.muted;
    final state = _state;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.sensor_title),
        actions: [
          if (_scanning)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: l.sensor_scan,
              onPressed: _scan,
              icon: const Icon(LucideIcons.refreshCw),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Card(
            child: SwitchListTile(
              secondary: const Icon(LucideIcons.heartPulse),
              title: Text(l.sensor_use),
              subtitle: Text(
                prefs.sensorAddress.isEmpty
                    ? l.sensor_none
                    : l.sensor_paired(prefs.sensorName),
              ),
              value: prefs.useSensor,
              onChanged: (v) => context.read<WorkoutsController>().setPrefs(
                prefs.copyWith(useSensor: v),
              ),
            ),
          ),
          // The Helio Strap needs its key, so it is set up on its own page.
          ValueListenableBuilder(
            valueListenable: Helio.revision,
            builder: (context, _, _) => Card(
              child: ListTile(
                leading: const Icon(LucideIcons.activity),
                title: const Text('Amazfit Helio Strap'),
                subtitle: Text(
                  Helio.paired ? Helio.address : l.sensor_helio_sub,
                ),
                trailing: Icon(
                  Helio.paired ? LucideIcons.check : LucideIcons.chevronRight,
                ),
                onTap: () => AppNavigator.push(const HelioPage()),
              ),
            ),
          ),
          if (!_allowed || !_bluetooth)
            TrackerSection(
              title: !_allowed ? l.sensor_permission : l.sensor_bluetooth_off,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: !_allowed ? _scan : HrSensor.openBluetooth,
                  child: Text(!_allowed ? l.sensor_allow : l.sensor_open_bt),
                ),
              ),
            ),
          if (_testing != null)
            TrackerSection(
              title: l.sensor_live,
              subtitle: state == null
                  ? l.sensor_connecting
                  : state.ready
                  ? l.sensor_connected
                  : l.sensor_connecting,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LiveHeart(sensor: state ?? const SensorState()),
                  if (state != null && state.ready) ...[
                    const SizedBox(height: 12),
                    _Info(state: state),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (prefs.sensorAddress == _testing)
                        TextButton.icon(
                          onPressed: _forget,
                          icon: const Icon(LucideIcons.unlink, size: 16),
                          label: Text(l.sensor_forget),
                        ),
                      const Spacer(),
                      if (prefs.sensorAddress != _testing)
                        FilledButton.icon(
                          onPressed: () => _use(
                            _found
                                .where((f) => f.address == _testing)
                                .firstOrNull,
                          ),
                          icon: const Icon(LucideIcons.check, size: 18),
                          label: Text(l.sensor_use_this),
                        )
                      else
                        Chip(
                          avatar: const Icon(LucideIcons.check, size: 16),
                          label: Text(l.sensor_in_use),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          TrackerSection(
            title: l.sensor_found,
            subtitle: l.sensor_found_sub,
            child: _found.isEmpty
                ? Text(
                    _scanning ? l.sensor_searching : l.sensor_nothing,
                    style: TextStyle(fontSize: 13, color: muted),
                  )
                : Column(
                    children: [
                      for (final f in _found)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            f.heartRate
                                ? LucideIcons.heartPulse
                                : LucideIcons.bluetooth,
                            color: f.rank == 0 ? zoneColorsStrong : null,
                          ),
                          title: Text(f.name.isEmpty ? f.address : f.name),
                          subtitle: Text(
                            [
                              if (f.rank == 0) l.sensor_recommended,
                              if (f.heartRate) l.sensor_hr_service,
                              '${f.rssi} dBm',
                            ].join(' · '),
                          ),
                          trailing: f.address == prefs.sensorAddress
                              ? const Icon(LucideIcons.check)
                              : f.address == _testing
                              ? const Icon(LucideIcons.radio)
                              : null,
                          onTap: () => f.name.toLowerCase().contains('helio')
                              ? AppNavigator.push(const HelioPage())
                              : _test(f.address),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              l.sensor_help,
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

const zoneColorsStrong = Color(0xFFFF3B30);

class _Info extends StatelessWidget {
  const _Info({required this.state});

  final SensorState state;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = state;
    final rows = <(String, String)>[
      if (s.manufacturer.isNotEmpty) (l.sensor_maker, s.manufacturer),
      if (s.model.isNotEmpty) (l.sensor_model, s.model),
      if (s.firmware.isNotEmpty) (l.sensor_firmware, s.firmware),
      if (s.location > 0)
        (l.sensor_location, sensorLocation(context, s.location)),
    ];
    // Everything a heart rate sensor can send, ticked when this one did.
    final waiting = s.packets < 10;
    final features = <(String, bool, String?)>[
      (l.wd_hr_chart, s.packets > 0, null),
      if (s.band) ...[
        (l.sensor_feat_band_log, true, null),
        (l.sensor_feat_band_steps, true, null),
      ],
      (
        l.sensor_feat_rr,
        s.hasRr,
        waiting
            ? null
            : s.band
            ? l.sensor_why_rr_band
            : l.sensor_why_rr,
      ),
      if (!s.band) ...[
        (l.sensor_feat_contact, s.contact >= 0, null),
        (l.sensor_feat_energy, s.energyKj >= 0, null),
      ],
      (
        l.sensor_feat_battery,
        s.battery >= 0,
        switch (s.batteryRead) {
          'none' => l.sensor_why_battery_none,
          'failed' => l.sensor_why_battery_failed,
          _ => null,
        },
      ),
      (l.sensor_feat_rsc, s.hasRsc, null),
      (l.sensor_feat_csc, s.hasCsc, null),
    ];
    final muted = context.tokens.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    k,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.tokens.muted,
                    ),
                  ),
                ),
                Text(v, style: const TextStyle(fontSize: 12.5)),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(
          l.sensor_features,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        for (final (name, has, why) in features)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  has ? LucideIcons.circleCheck : LucideIcons.circleMinus,
                  size: 16,
                  color: has ? const Color(0xFF30D158) : muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: name,
                      style: TextStyle(fontSize: 13, color: has ? null : muted),
                      children: [
                        if (!has && why != null)
                          TextSpan(
                            text: '\n$why',
                            style: TextStyle(fontSize: 11.5, color: muted),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          waiting ? l.sensor_feat_wait : l.sensor_feat_note,
          style: TextStyle(fontSize: 11.5, color: muted),
        ),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text(l.sensor_details, style: const TextStyle(fontSize: 13)),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                [
                  '${l.sensor_details_services}: ${s.services.isEmpty ? '–' : s.services.join(', ')}',
                  '${l.sensor_details_packets}: ${s.packets} (${l.sensor_feat_rr}: ${s.rrPackets})',
                  if (s.hrFlags >= 0)
                    '${l.sensor_details_flags}: 0x${s.hrFlags.toRadixString(16).padLeft(2, '0')} = ${hrFlagsText(s.hrFlags)}',
                  'Battery: ${s.batteryRead.isEmpty ? '…' : s.batteryRead}',
                ].join('\n'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: muted,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The flags of a heart rate packet in words, for the details.
String hrFlagsText(int f) => [
  if (f & 0x01 != 0) '16-bit' else '8-bit',
  if (f & 0x04 == 0)
    'no contact info'
  else if (f & 0x02 != 0)
    'contact'
  else
    'no contact',
  if (f & 0x08 != 0) 'energy',
  if (f & 0x10 != 0) 'RR',
].join(', ');
