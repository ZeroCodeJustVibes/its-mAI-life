// its mAI life: settings of the time-perception layer: on or off, which
// suggestions, how often, and AI ideas through OpenRouter.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/widgets/life_dialogs.dart' show formatMinuteOfDay;
import 'package:its_mai_life/features/planner/data/ai_ideas.dart';
import 'package:its_mai_life/features/planner/data/day_planner.dart';
import 'package:its_mai_life/features/planner/data/time_perception.dart';

class TimePerceptionSettingsPage extends StatefulWidget {
  const TimePerceptionSettingsPage({super.key});

  @override
  State<TimePerceptionSettingsPage> createState() => _TimePerceptionSettingsPageState();
}

class _TimePerceptionSettingsPageState extends State<TimePerceptionSettingsPage> {
  late final _key = TextEditingController(text: AiIdeas.apiKey);
  late final _model = TextEditingController(text: AiIdeas.model);
  bool _hideKey = true;
  String? _test;
  bool _testing = false;

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _set(Future<void> Function() f) async {
    await f();
    if (mounted) setState(() {});
  }

  Widget _count(String k, int value, int min, int max, Future<void> Function(int) set, {String Function(int)? text}) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('$k-minus'),
            icon: const Icon(LucideIcons.minus, size: 18),
            onPressed: value <= min ? null : () => _set(() => set(value - 1)),
          ),
          SizedBox(
            width: 56,
            child: Text(
              text?.call(value) ?? '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            key: ValueKey('$k-plus'),
            icon: const Icon(LucideIcons.plus, size: 18),
            onPressed: value >= max ? null : () => _set(() => set(value + 1)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final on = TimeLayerStore.enabled;
    Widget kind(PlanKind k, String emoji, String title, String sub) => SwitchListTile(
      key: ValueKey('time-kind-${k.name}'),
      secondary: Text(emoji, style: const TextStyle(fontSize: 20)),
      title: Text(title),
      subtitle: Text(sub),
      value: TimeLayerStore.kindOn(k),
      onChanged: on ? (v) => _set(() => TimeLayerStore.setKindOn(k, v)) : null,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.time_layer)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Card(
            child: SwitchListTile(
              key: const ValueKey('time-layer-on'),
              secondary: const Icon(LucideIcons.hourglass),
              title: Text(l.time_layer),
              subtitle: Text(l.time_layer_sub),
              value: on,
              onChanged: (v) => _set(() => TimeLayerStore.setEnabled(v)),
            ),
          ),
          if (on) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
              child: Text(l.time_set_measures, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            Card(
              child: Column(
                children: [
                  kind(PlanKind.stop, '🔄', l.time_stop, l.time_stop_sub),
                  if (TimeLayerStore.kindOn(PlanKind.stop)) ...[
                    ListTile(
                      dense: true,
                      title: Text(l.time_set_stops_day),
                      trailing: _count('stops', TimeLayerStore.stopsPerDay, 1, 6, TimeLayerStore.setStopsPerDay),
                    ),
                    ListTile(
                      dense: true,
                      title: Text(l.time_set_stop_after),
                      trailing: _count(
                        'stopAfter',
                        TimeLayerStore.stopAfter ~/ 30,
                        2,
                        6,
                        (n) => TimeLayerStore.setStopAfter(n * 30),
                        text: (n) => '${n * 30} min',
                      ),
                    ),
                  ],
                  const Divider(height: 1),
                  kind(PlanKind.task, '⚡', l.time_twist, l.time_twist_sub),
                  if (TimeLayerStore.kindOn(PlanKind.task))
                    ListTile(
                      dense: true,
                      title: Text(l.time_set_twists_day),
                      trailing: _count('twists', TimeLayerStore.twistsPerDay, 1, 5, TimeLayerStore.setTwistsPerDay),
                    ),
                  const Divider(height: 1),
                  kind(PlanKind.first, '🌟', l.time_first, l.time_first_sub),
                  if (TimeLayerStore.kindOn(PlanKind.first))
                    SwitchListTile(
                      dense: true,
                      title: Text(l.time_set_weekends),
                      value: TimeLayerStore.firstsWeekendsOnly,
                      onChanged: (v) => _set(() => TimeLayerStore.setFirstsWeekendsOnly(v)),
                    ),
                  const Divider(height: 1),
                  kind(PlanKind.evening, '✍️', l.time_evening, l.time_evening_sub),
                  if (TimeLayerStore.kindOn(PlanKind.evening))
                    ListTile(
                      dense: true,
                      title: Text(l.time_evening_at),
                      trailing: Text(
                        formatMinuteOfDay(context, TimeLayerStore.eveningAt),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      onTap: () async {
                        final m = TimeLayerStore.eveningAt;
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
                        );
                        if (t != null) await _set(() => TimeLayerStore.setEveningAt(t.hour * 60 + t.minute));
                      },
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
              child: Text(l.time_set_repeat, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            Card(
              child: ListTile(
                title: Text(l.time_set_repeats),
                subtitle: Text(l.time_set_repeats_sub),
                trailing: _count(
                  'repeats',
                  TimeLayerStore.repeats,
                  1,
                  2,
                  TimeLayerStore.setRepeats,
                  text: (n) => '$n×',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
              child: Text(l.ai_title, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('ai-on'),
                      secondary: const Icon(LucideIcons.sparkles),
                      title: Text(l.ai_on),
                      subtitle: Text(l.ai_on_sub),
                      value: AiIdeas.wanted,
                      onChanged: (v) => _set(() => AiIdeas.setOn(v)),
                    ),
                    if (AiIdeas.wanted) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TextField(
                          key: const ValueKey('ai-key'),
                          controller: _key,
                          obscureText: _hideKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: l.ai_key,
                            hintText: 'sk-or-…',
                            suffixIcon: IconButton(
                              icon: Icon(_hideKey ? LucideIcons.eye : LucideIcons.eyeOff, size: 18),
                              onPressed: () => setState(() => _hideKey = !_hideKey),
                            ),
                          ),
                          onChanged: (v) => AiIdeas.setApiKey(v),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                        child: TextField(
                          key: const ValueKey('ai-model'),
                          controller: _model,
                          autocorrect: false,
                          decoration: InputDecoration(labelText: l.ai_model, helperText: l.ai_model_sub),
                          onChanged: (v) => AiIdeas.setModel(v),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: Row(
                          children: [
                            FilledButton.tonalIcon(
                              key: const ValueKey('ai-test'),
                              onPressed: _testing || _key.text.trim().isEmpty
                                  ? null
                                  : () async {
                                      setState(() => _testing = true);
                                      final r = await AiIdeas.test(Localizations.localeOf(context).languageCode);
                                      await AiIdeas.resetToday();
                                      if (mounted) {
                                        setState(() {
                                          _testing = false;
                                          _test = r;
                                        });
                                      }
                                    },
                              icon: _testing
                                  ? const SizedBox.square(
                                      dimension: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(LucideIcons.flaskConical, size: 16),
                              label: Text(l.ai_test),
                            ),
                          ],
                        ),
                      ),
                      if (_test != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                          child: Text(_test!, style: TextStyle(fontSize: 13, color: muted)),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: Text(l.ai_privacy, style: TextStyle(fontSize: 12, color: muted)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
