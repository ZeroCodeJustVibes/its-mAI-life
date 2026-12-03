// its mAI life: check and edit an import before it is saved.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/services/import_convert.dart';
import 'package:its_mai_life/services/import_service.dart';

class _Draft {
  _Draft(this.habit)
    : name = TextEditingController(text: habit.name),
      range = valueRange(habit);

  final Habit habit;
  final TextEditingController name;
  final (double, double)? range;
  bool include = true;
  ImportTarget target = ImportTarget.keep;
  bool convert = false;
  double fromMin = 0;
  double fromMax = 10;
  double toMin = 1;
  double toMax = 5;

  ValueMap? get map => convert
      ? ValueMap(fromMin: fromMin, fromMax: fromMax, toMin: toMin, toMax: toMax)
      : null;

  void useTarget(ImportTarget t) {
    target = t;
    final m = defaultMap(habit, t);
    if (m != null) {
      convert = true;
      fromMin = m.fromMin;
      fromMax = m.fromMax;
      toMin = m.toMin;
      toMax = m.toMax;
    }
  }

  Habit build() => convertImported(
    habit,
    name: name.text,
    target: target,
    map: map,
  );
}

/// Lists what will be imported. Each habit can be left out, renamed, given
/// another type, and its values remapped (e.g. a 0–10 day rating onto the
/// 1–5 faces). Pops the edited outcome, or null when cancelled.
class ImportReviewPage extends StatefulWidget {
  const ImportReviewPage({super.key, required this.outcome});

  final ImportOutcome outcome;

  @override
  State<ImportReviewPage> createState() => _ImportReviewPageState();
}

class _ImportReviewPageState extends State<ImportReviewPage> {
  late final _drafts = [for (final h in widget.outcome.habits) _Draft(h)];

  @override
  void dispose() {
    for (final d in _drafts) {
      d.name.dispose();
    }
    super.dispose();
  }

  void _import() {
    final kept = [
      for (final d in _drafts)
        if (d.include) d.build(),
    ];
    final ids = {for (final h in kept) h.id};
    Navigator.pop(
      context,
      ImportOutcome(
        habits: kept,
        source: widget.outcome.source,
        entries: kept.fold(0, (sum, h) => sum + h.completions.length),
        skipped: widget.outcome.skipped,
        notes: [
          for (final n in widget.outcome.notes)
            if (ids.contains(n.habitId)) n,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final count = _drafts.where((d) => d.include).length;
    return Scaffold(
      appBar: AppBar(title: Text(l.import_review_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Text(
            l.import_review_sub(widget.outcome.source),
            style: TextStyle(color: context.tokens.muted),
          ),
          const SizedBox(height: 12),
          for (final d in _drafts) _DraftCard(draft: d, onChanged: () => setState(() {})),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: count == 0 ? null : _import,
            child: Text(l.import_review_go(count)),
          ),
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({required this.draft, required this.onChanged});

  final _Draft draft;
  final VoidCallback onChanged;

  String _kindLabel(BuildContext context, Habit h) {
    final l = context.l10n;
    if (h.kind == HabitKind.negative) return l.import_type_quit;
    if (h.isScale) return l.import_type_faces;
    if (h.kind == HabitKind.quantitative) return l.import_type_amount;
    return l.import_type_yes_no;
  }

  String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = draft;
    final muted = context.tokens.muted;
    final range = d.range;
    final types = {
      ImportTarget.keep: l.import_type_keep(_kindLabel(context, d.habit)),
      ImportTarget.yesNo: l.import_type_yes_no,
      ImportTarget.amount: l.import_type_amount,
      ImportTarget.faces: l.import_type_faces,
      ImportTarget.quit: l.import_type_quit,
    };
    Widget number(String label, double value, ValueChanged<double> set) =>
        Expanded(
          child: TextFormField(
            key: ValueKey('${d.habit.id}-$label'),
            initialValue: _num(value),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: InputDecoration(labelText: label, isDense: true),
            onChanged: (t) {
              final v = double.tryParse(t.replaceAll(',', '.'));
              if (v != null) {
                set(v);
                onChanged();
              }
            },
          ),
        );
    final sample = range?.$2;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Checkbox(
                  value: d.include,
                  onChanged: (v) {
                    d.include = v ?? false;
                    onChanged();
                  },
                ),
                Expanded(
                  child: TextField(
                    controller: d.name,
                    enabled: d.include,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: l.import_review_name,
                    ),
                  ),
                ),
              ],
            ),
            if (d.include) ...[
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 6),
                child: Text(
                  range == null
                      ? l.import_review_empty
                      : l.import_review_values(
                          d.habit.completions.length,
                          _num(range.$1),
                          _num(range.$2),
                        ),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: DropdownButtonFormField<ImportTarget>(
                  initialValue: d.target,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l.import_review_type,
                    isDense: true,
                  ),
                  items: [
                    for (final MapEntry(:key, :value) in types.entries)
                      DropdownMenuItem(value: key, child: Text(value)),
                  ],
                  onChanged: (t) {
                    if (t == null) return;
                    d.useTarget(t);
                    onChanged();
                  },
                ),
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.only(left: 12),
                dense: true,
                title: Text(l.import_convert),
                subtitle: Text(l.import_convert_sub),
                value: d.convert,
                onChanged: range == null
                    ? null
                    : (v) {
                        d.convert = v;
                        if (v && range.$1 != range.$2) {
                          d.fromMin = range.$1;
                          d.fromMax = range.$2;
                        }
                        onChanged();
                      },
              ),
              if (d.convert) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      number(l.import_convert_from_min, d.fromMin, (v) => d.fromMin = v),
                      const SizedBox(width: 8),
                      number(l.import_convert_from_max, d.fromMax, (v) => d.fromMax = v),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('→'),
                      ),
                      number(l.import_convert_to_min, d.toMin, (v) => d.toMin = v),
                      const SizedBox(width: 8),
                      number(l.import_convert_to_max, d.toMax, (v) => d.toMax = v),
                    ],
                  ),
                ),
                if (sample != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, top: 6),
                    child: Text(
                      l.import_convert_preview(
                        [
                          for (final v in {range!.$1, (range.$1 + range.$2) / 2, sample})
                            '${_num(v)} → ${_num(d.map!.apply(v))}',
                        ].join(' · '),
                      ),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
