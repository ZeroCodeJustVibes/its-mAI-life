// its mAI life: the weather in a few words next to today's date, and the
// page that turns it on and picks the place.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/features/weather/weather.dart';
import 'package:its_mai_life/services/life_bridge.dart';

/// "☁ 4° · 2°/7° · 60 %". Nothing while the weather is off or unknown.
class WeatherChip extends StatefulWidget {
  const WeatherChip({super.key, this.fontSize = 13});

  final double fontSize;

  @override
  State<WeatherChip> createState() => _WeatherChipState();
}

class _WeatherChipState extends State<WeatherChip> {
  @override
  void initState() {
    super.initState();
    if (Weather.on) unawaited(Weather.refresh());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: Weather.revision,
        builder: (context, _, _) {
          final w = Weather.on ? Weather.cached : null;
          if (w == null) return const SizedBox.shrink();
          final muted = context.tokens.muted;
          final style = TextStyle(
            color: muted,
            fontSize: widget.fontSize,
            fontWeight: FontWeight.w600,
          );
          return Semantics(
            button: true,
            label: context.l10n.weather_a11y(
              w.temp.round(),
              w.min.round(),
              w.max.round(),
              w.rainPct,
            ),
            child: GestureDetector(
              onTap: () => AppNavigator.push(const WeatherPage()),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(weatherIcon(w), size: widget.fontSize + 3, color: muted),
                    const SizedBox(width: 4),
                    Text('${w.temp.round()}°', style: style),
                    Text(
                      '  ${w.min.round()}°/${w.max.round()}°',
                      style: style.copyWith(fontWeight: FontWeight.w500),
                    ),
                    if (w.rainPct >= 20) ...[
                      const SizedBox(width: 6),
                      Icon(LucideIcons.droplet, size: widget.fontSize, color: muted),
                      Text(
                        '${w.rainPct}%',
                        style: style.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key});

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> {
  final _query = TextEditingController();
  List<WeatherPlace> _results = const [];
  bool _busy = false;
  bool _noLocation = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _search(String text) {
    _debounce?.cancel();
    final language = Localizations.localeOf(context).languageCode;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final found = await Weather.search(text, language);
      if (mounted) setState(() => _results = found);
    });
  }

  Future<void> _pick(WeatherPlace place) async {
    await Weather.setPlace(place);
    if (!Weather.on) await Weather.setOn(true);
    await Weather.refresh(force: true);
    if (mounted) {
      setState(() {
        _results = const [];
        _query.clear();
      });
    }
  }

  Future<void> _useLocation() async {
    final name = context.l10n.weather_here;
    setState(() {
      _busy = true;
      _noLocation = false;
    });
    final at = await LifeBridge.location();
    if (!mounted) return;
    if (at == null) {
      setState(() {
        _busy = false;
        _noLocation = true;
      });
      return;
    }
    await _pick(WeatherPlace(name: name, lat: at.lat, lon: at.lon));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.weather_title)),
      body: ValueListenableBuilder<int>(
        valueListenable: Weather.revision,
        builder: (context, _, _) {
          final place = Weather.place;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              SwitchListTile(
                secondary: const Icon(LucideIcons.cloudSun),
                title: Text(l.weather_on),
                subtitle: Text(l.weather_on_sub),
                value: Weather.on,
                onChanged: (v) async {
                  await Weather.setOn(v);
                  if (v) await Weather.refresh(force: true);
                },
              ),
              ListTile(
                leading: const Icon(LucideIcons.mapPin),
                title: Text(l.weather_place),
                subtitle: Text(place?.name ?? l.weather_no_place),
                trailing: const WeatherChip(),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _useLocation,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.locateFixed, size: 18),
                  label: Text(l.weather_use_location),
                ),
              ),
              if (_noLocation)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    l.weather_no_location,
                    style: TextStyle(color: context.tokens.danger, fontSize: 13),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  controller: _query,
                  onChanged: _search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    hintText: l.weather_search,
                  ),
                ),
              ),
              for (final p in _results)
                ListTile(
                  leading: const Icon(LucideIcons.mapPin, size: 18),
                  title: Text(p.name),
                  onTap: () => _pick(p),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  l.weather_privacy,
                  style: TextStyle(color: context.tokens.muted, fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
