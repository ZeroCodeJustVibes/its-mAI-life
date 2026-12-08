// its mAI life: where the body data comes from, in one card: the paired
// Bluetooth device (with all-day heart rate) and Health Connect, each
// switched on and off on its own. Turning Health Connect off stops every
// read at once and can give its permissions back.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/special/pages/sensor_page.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/special/state/workouts_controller.dart';
import 'package:its_mai_life/features/wearables/pages/helio_page.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';
import 'package:its_mai_life/features/wearables/state/helio_sync.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:flutter/services.dart';
import 'package:its_mai_life/features/wearables/state/band_sync.dart';
import 'package:its_mai_life/features/wearables/state/wearable_sync.dart';
import 'package:its_mai_life/services/health_connect.dart';
import 'package:its_mai_life/services/health_steps.dart' show HealthAccess;

/// The kinds the app reads from Health Connect for the Wearables tab.
const wearableKinds = [
  HealthKind.heart,
  HealthKind.sleep,
  HealthKind.steps,
  HealthKind.activity,
  HealthKind.vitals,
  HealthKind.body,
  HealthKind.fitness,
];

const _deviceColor = Color(0xFFFF375F);
const _healthColor = Color(0xFF0A84FF);

/// How Health Connect is to be turned off.
enum HealthOff { pause, revoke }

/// Asks how to turn Health Connect off: only stop reading, or also give
/// the permissions back. Null when cancelled.
Future<HealthOff?> askHealthOff(BuildContext context) {
  final l = context.l10n;
  return showDialog<HealthOff>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(LucideIcons.unplug),
      title: Text(l.src_off_title),
      content: Text(l.src_off_body),
      actionsOverflowDirection: VerticalDirection.up,
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, HealthOff.pause),
          child: Text(l.src_off_pause),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, HealthOff.revoke),
          child: Text(l.src_off_revoke),
        ),
      ],
    ),
  );
}

class DataSourcesCard extends StatefulWidget {
  const DataSourcesCard({super.key, this.onChanged});

  /// After a source was switched, so the page can read again.
  final VoidCallback? onChanged;

  @override
  State<DataSourcesCard> createState() => _DataSourcesCardState();
}

class _DataSourcesCardState extends State<DataSourcesCard> {
  Timer? _poll;
  SensorState? _live;
  HealthAccess? _access;
  bool _monitoring = WearableSync.monitoring;
  bool _health = HealthConnect.enabled;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _pollLive());
    unawaited(_pollLive());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    // What Health Connect itself allows, even while reading is paused.
    final a = await HealthConnect.allowed(const [HealthKind.heart]);
    if (mounted) setState(() => _access = a);
  }

  Future<void> _pollLive() async {
    if (!_monitoring) {
      if (_live != null && mounted) setState(() => _live = null);
      return;
    }
    final s = await HrSensor.state();
    if (mounted) setState(() => _live = s);
  }

  Future<void> _setMonitoring(bool on) async {
    final l = context.l10n;
    final address = context.read<WorkoutsController>().prefs.sensorAddress;
    if (BandSync.isBand(address)) {
      // A band measures by itself; it is only told to.
      if (!await HrSensor.permissions()) return;
      if (!await BandSync.setLogging(address, on)) return;
      await WearableSync.setMonitoring(on);
      if (!mounted) return;
      setState(() => _monitoring = on);
      widget.onChanged?.call();
      return;
    }
    if (on) {
      if (address.isEmpty || !await HrSensor.permissions()) return;
      final ok = await HrSensor.monitorStart(
        address,
        title: l.wear_monitor_title,
        waiting: l.sensor_connecting,
      );
      if (!ok) return;
    } else {
      await HrSensor.monitorStop();
      await WearableSync.take();
    }
    await WearableSync.setMonitoring(on);
    if (!mounted) return;
    setState(() => _monitoring = on);
    unawaited(_pollLive());
    widget.onChanged?.call();
  }

  Future<void> _syncHelio() async {
    final l = context.l10n;
    final habits = context.read<HabitsController>();
    final workouts = context.read<WorkoutsController>();
    final messenger = ScaffoldMessenger.of(context);
    if (!await HrSensor.permissions()) return;
    HelioResult? r;
    String? error;
    try {
      r = await HelioSync.sync(habits: habits, workouts: workouts);
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          r != null
              ? l.helio_synced(r.minutes, r.nights, r.workouts)
              : l.helio_failed(error ?? '—'),
        ),
      ),
    );
    widget.onChanged?.call();
  }

  Widget _helioSource(BuildContext context) {
    final l = context.l10n;
    final synced = Helio.lastSync;
    return _Source(
      icon: LucideIcons.activity,
      color: _deviceColor,
      title: 'Helio Strap',
      status: [
        synced == null
            ? l.helio_never
            : l.helio_last_sync(TimeOfDay.fromDateTime(synced).format(context)),
        if (Helio.lastBattery case final b?) '$b %',
      ].join(' · '),
      on: Helio.auto,
      onSwitch: Helio.setAuto,
      switchLabel: l.src_helio_auto,
      detail: l.src_helio_detail,
      action: Wrap(
        alignment: WrapAlignment.end,
        children: [
          ValueListenableBuilder(
            valueListenable: HelioSync.busy,
            builder: (context, busy, _) => TextButton.icon(
              onPressed: busy ? null : _syncHelio,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.download, size: 16),
              label: Text(l.helio_sync),
            ),
          ),
          TextButton.icon(
            onPressed: () => AppNavigator.push(const HelioPage()),
            icon: const Icon(LucideIcons.settings2, size: 16),
            label: Text(l.src_device_manage),
          ),
        ],
      ),
    );
  }

  Future<void> _readBand(String address) async {
    final l = context.l10n;
    final result = await BandSync.sync(address);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result == null
              ? l.src_band_failed
              : l.src_band_done(result.heartReadings, result.stepDays),
        ),
      ),
    );
    setState(() {});
    widget.onChanged?.call();
  }

  Future<void> _setHealth(bool on) async {
    if (on) {
      await HealthConnect.setEnabled(true);
      if (await HealthConnect.access(const [HealthKind.heart]) !=
          HealthAccess.granted) {
        await HealthConnect.request(wearableKinds);
      }
    } else {
      final how = await askHealthOff(context);
      if (how == null) return;
      await HealthConnect.setEnabled(false, revoke: how == HealthOff.revoke);
    }
    if (!mounted) return;
    setState(() => _health = HealthConnect.enabled);
    await _check();
    widget.onChanged?.call();
  }

  Future<void> _allow() async {
    await HealthConnect.request(wearableKinds);
    await _check();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final prefs = context.watch<WorkoutsController>().prefs;
    final paired = prefs.sensorAddress.isNotEmpty;
    final live = _live;
    final unsupported = _access == HealthAccess.unsupported;
    final band = paired && BandSync.isBand(prefs.sensorAddress);
    final synced = BandSync.lastSync;
    final deviceStatus = !paired
        ? l.src_device_none
        : band
        ? (synced == null
              ? l.src_band_never
              : l.src_band_read(TimeOfDay.fromDateTime(synced).format(context)))
        : !_monitoring
        ? l.src_device_workouts
        : live == null || !live.connected
        ? l.sensor_connecting
        : [
            l.sensor_connected,
            if (live.hr > 0) '${live.hr} bpm',
            if (live.battery >= 0) '${live.battery} %',
          ].join(' · ');
    final healthStatus = unsupported
        ? l.wear_hc_unsupported
        : !_health
        ? l.src_health_off
        : _access == HealthAccess.granted
        ? l.wear_hc_on
        : l.src_health_not_allowed;
    final nothing =
        !(_monitoring && paired) &&
        !(_health && _access == HealthAccess.granted) &&
        !Helio.paired;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.src_title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(l.src_sub, style: TextStyle(fontSize: 12.5, color: muted)),
            const SizedBox(height: 10),
            // One device row: the Helio Strap when one is paired, else the
            // Bluetooth sensor or band.
            ValueListenableBuilder(
              valueListenable: Helio.revision,
              builder: (context, _, _) => Helio.paired
                  ? _helioSource(context)
                  : _Source(
                      icon: LucideIcons.heartPulse,
                      color: _deviceColor,
                      title: paired ? prefs.sensorName : l.src_device,
                      status: deviceStatus,
                      on: _monitoring && paired,
                      onSwitch: paired ? _setMonitoring : null,
                      switchLabel: l.wear_monitor,
                      detail: band ? l.src_band_detail : l.src_device_detail,
                      action: Wrap(
                        alignment: WrapAlignment.end,
                        children: [
                          if (band)
                            ValueListenableBuilder(
                              valueListenable: BandSync.busy,
                              builder: (context, busy, _) => TextButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => _readBand(prefs.sensorAddress),
                                icon: busy
                                    ? const SizedBox.square(
                                        dimension: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        LucideIcons.download,
                                        size: 16,
                                      ),
                                label: Text(l.src_band_sync),
                              ),
                            ),
                          TextButton.icon(
                            onPressed: () =>
                                AppNavigator.push(const SensorPage()),
                            icon: Icon(
                              paired
                                  ? LucideIcons.settings2
                                  : LucideIcons.bluetooth,
                              size: 16,
                            ),
                            label: Text(
                              paired ? l.src_device_manage : l.src_device_pair,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            _Source(
              icon: LucideIcons.watch,
              color: _healthColor,
              title: 'Health Connect',
              status: healthStatus,
              on: _health && !unsupported,
              onSwitch: unsupported ? null : _setHealth,
              switchLabel: l.src_health_use,
              detail: l.src_health_detail,
              action: unsupported
                  ? null
                  : _health && _access != HealthAccess.granted
                  ? FilledButton.tonal(
                      onPressed: _allow,
                      child: Text(l.wear_hc_connect),
                    )
                  : TextButton.icon(
                      onPressed: HealthConnect.openSettings,
                      icon: const Icon(LucideIcons.externalLink, size: 16),
                      label: Text(l.src_health_manage),
                    ),
            ),
            if (nothing && _access != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.info,
                      size: 15,
                      color: Color(0xFFFF9F0A),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l.src_nothing,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFFFF9F0A),
                        ),
                      ),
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

/// One data source: what it is, its state, a switch and an action.
class _Source extends StatelessWidget {
  const _Source({
    required this.icon,
    required this.color,
    required this.title,
    required this.status,
    required this.on,
    required this.onSwitch,
    required this.switchLabel,
    required this.detail,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String status;
  final bool on;
  final ValueChanged<bool>? onSwitch;
  final String switchLabel;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: on ? 0.12 : 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: on ? 0.45 : 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: on ? color : muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      status,
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ],
                ),
              ),
              Semantics(
                label: switchLabel,
                child: Switch(value: on, onChanged: onSwitch),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 34, right: 4),
            child: Text(
              '$switchLabel · $detail',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
          if (action != null)
            Align(alignment: Alignment.centerRight, child: action),
        ],
      ),
    );
  }
}
