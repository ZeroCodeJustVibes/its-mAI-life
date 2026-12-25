// its mAI life: the InfluxDB settings: where to write (https URL, org,
// bucket, token), on or off, a test, sending now and sending everything.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/sync/data/influx_sync.dart';

class InfluxPage extends StatefulWidget {
  const InfluxPage({super.key});

  @override
  State<InfluxPage> createState() => _InfluxPageState();
}

class _InfluxPageState extends State<InfluxPage> {
  late InfluxConfig _c = InfluxSync.config;
  late final _url = TextEditingController(text: _c.url);
  late final _org = TextEditingController(text: _c.org);
  late final _bucket = TextEditingController(text: _c.bucket);
  late final _token = TextEditingController(text: _c.token);
  bool _busy = false;
  String? _status;
  bool _good = false;

  @override
  void dispose() {
    _url.dispose();
    _org.dispose();
    _bucket.dispose();
    _token.dispose();
    super.dispose();
  }

  InfluxConfig _fromFields({bool? on}) => InfluxConfig(
    url: _url.text.trim(),
    org: _org.text.trim(),
    bucket: _bucket.text.trim(),
    token: _token.text.trim(),
    on: on ?? _c.on,
  );

  Future<void> _save({bool? on}) async {
    final next = _fromFields(on: on);
    setState(() => _c = next);
    await InfluxSync.save(next);
  }

  Future<void> _do(Future<String?> Function() work) async {
    setState(() => _busy = true);
    final error = await work();
    if (!mounted) return;
    final l = context.l10n;
    setState(() {
      _busy = false;
      _good = error == null;
      _status = error == null
          ? l.influx_ok
          : error == 'config'
          ? l.influx_https_only
          : l.influx_failed(error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final ready = _fromFields().ready && _fromFields().urlOk;
    InputDecoration deco(String label, [String? hint]) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.influx_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(l.influx_help, style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('influx-url'),
            controller: _url,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            decoration: deco(l.influx_url, 'https://influx.example.org'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _org, onChanged: (_) => setState(() {}), decoration: deco(l.influx_org)),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('influx-bucket'),
            controller: _bucket,
            onChanged: (_) => setState(() {}),
            decoration: deco(l.influx_bucket),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('influx-token'),
            controller: _token,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            decoration: deco(l.influx_token),
          ),
          const SizedBox(height: 4),
          Text(l.influx_token_local, style: TextStyle(fontSize: 11.5, color: muted)),
          SwitchListTile(
            key: const ValueKey('influx-on'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.influx_on),
            subtitle: Text(l.influx_on_sub),
            value: _c.on,
            onChanged: ready || _c.on ? (v) => _save(on: v) : null,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy || !ready
                    ? null
                    : () => _do(() async {
                        await _save();
                        return InfluxSync.test(_fromFields());
                      }),
                icon: const Icon(LucideIcons.plugZap, size: 16),
                label: Text(l.influx_test),
              ),
              FilledButton.icon(
                key: const ValueKey('influx-now'),
                onPressed: _busy || !_c.on
                    ? null
                    : () => _do(() async {
                        await _save();
                        return await InfluxSync.run() ? null : InfluxSync.status.value.$2;
                      }),
                icon: const Icon(LucideIcons.upload, size: 16),
                label: Text(l.influx_now),
              ),
              OutlinedButton.icon(
                onPressed: _busy || !_c.on
                    ? null
                    : () => _do(() async => await InfluxSync.backfill() ? null : InfluxSync.status.value.$2),
                icon: const Icon(LucideIcons.history, size: 16),
                label: Text(l.influx_all),
              ),
            ],
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _status!,
                style: TextStyle(color: _good ? context.tokens.success : context.tokens.warning),
              ),
            ),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: InfluxSync.status,
            builder: (context, _, _) => Text(
              InfluxSync.lastAt == 0
                  ? l.influx_never
                  : l.influx_last(
                      DateFormat.MMMd().add_jm().format(DateTime.fromMillisecondsSinceEpoch(InfluxSync.lastAt)),
                      InfluxSync.lastPoints,
                    ),
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ),
          const SizedBox(height: 16),
          Text(l.influx_schema, style: TextStyle(fontSize: 11.5, color: muted, height: 1.4)),
        ],
      ),
    );
  }
}
