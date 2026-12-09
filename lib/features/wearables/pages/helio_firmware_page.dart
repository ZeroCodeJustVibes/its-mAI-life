// its mAI life: firmware updates for the Helio Strap: the check goes to
// Zepp's update server with the user's own sign-in, the install runs over
// Bluetooth (unstrap's DFU, github.com/sayed0am/unstrap, MIT).
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/state/hr_sensor.dart';
import 'package:its_mai_life/features/wearables/state/helio.dart';

class HelioFirmwarePage extends StatefulWidget {
  const HelioFirmwarePage({super.key, this.installed});

  /// The firmware the strap last reported.
  final String? installed;

  @override
  State<HelioFirmwarePage> createState() => _HelioFirmwarePageState();
}

class _HelioFirmwarePageState extends State<HelioFirmwarePage> {
  Map<dynamic, dynamic> _fw = const {};
  Map<dynamic, dynamic>? _check;
  String? _error;
  bool _checking = false;
  Timer? _poll;

  String get _status => '${_fw['status'] ?? 'idle'}';
  bool get _running => const {'downloading', 'installing', 'validating', 'applying'}.contains(_status);

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final fw = await Helio.firmware();
    if (!mounted) return;
    setState(() {
      _fw = fw;
      if (fw['check'] case final Map<dynamic, dynamic> c) _check ??= c;
      if (fw['status'] == 'done') _check = null;
    });
  }

  Future<void> _checkNow() async {
    final l = context.l10n;
    if (!await HrSensor.permissions()) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final out = await Helio.checkFirmware(
        title: l.helio_zepp_title,
        note: l.fw_check_note,
        close: l.cancel,
        fetching: l.fw_checking,
        thirdParty: l.helio_zepp_third_party,
      );
      if (!mounted || out == null) return;
      setState(() {
        if (out['error'] case final String e) {
          _error = e;
        } else {
          _check = out;
        }
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _install() async {
    await Helio.installFirmware();
    await _refresh();
  }

  String _partName(String p) => switch (p) {
    'firmware' => 'Firmware',
    'resource' || 'baseResource' || 'extResource' => 'Resources',
    'font' => 'Font',
    _ => p,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final check = _check;
    final parts = [
      for (final p in (check?['parts'] as List? ?? const []))
        if (p is Map) p,
    ];
    final part = _partName('${_fw['part'] ?? ''}');
    final progress = (_fw['progress'] as num?)?.toDouble() ?? 0;
    final status = switch (_status) {
      'downloading' => l.fw_downloading(part),
      'installing' => l.fw_installing(part),
      'validating' => l.fw_validating,
      'applying' => l.fw_applying,
      'done' => l.fw_done,
      'failed' => l.fw_failed('${_fw['error'] ?? ''}'),
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.fw_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(LucideIcons.cpu),
              title: Text(widget.installed == null ? l.fw_unknown : l.fw_current(widget.installed!)),
            ),
          ),
          const SizedBox(height: 8),
          if (status != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(status, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (_running) ...[
                      const SizedBox(height: 10),
                      LinearProgressIndicator(value: progress > 0 && progress < 1 ? progress : null),
                    ],
                  ],
                ),
              ),
            ),
          if (check != null && !_running) ...[
            if (check['upToDate'] == true)
              Card(
                child: ListTile(
                  leading: const Icon(LucideIcons.circleCheck, color: Color(0xFF30D158)),
                  title: Text(l.fw_up_to_date),
                ),
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l.fw_available, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      for (final p in parts) Text(l.fw_part(_partName('${p['part']}'), '${p['version']}')),
                      if (check['changeLog'] case final String log when log.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(l.fw_changes, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(log, style: TextStyle(fontSize: 13, color: muted)),
                      ],
                      const SizedBox(height: 10),
                      Text(l.fw_warning, style: TextStyle(fontSize: 12.5, color: muted)),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _install,
                        icon: const Icon(LucideIcons.download, size: 18),
                        label: Text(l.fw_install),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!, style: const TextStyle(color: Color(0xFFFF453A))),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _checking || _running ? null : _checkNow,
            icon: _checking
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.refreshCw, size: 18),
            label: Text(l.fw_check),
          ),
          const SizedBox(height: 8),
          Text(l.fw_check_note, style: TextStyle(fontSize: 12, color: muted)),
        ],
      ),
    );
  }
}
