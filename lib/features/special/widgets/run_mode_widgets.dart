// its mAI life: picking a guided run, and following it while recording.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/special/data/run_modes.dart';
import 'package:its_mai_life/features/special/state/workout_recorder.dart';
import 'package:its_mai_life/features/special/widgets/workout_format.dart';

const _modeKey = 'lifeRunMode';
const _pickKey = 'lifeRunPick';

String runModeName(BuildContext context, RunMode m) {
  final l = context.l10n;
  return switch (m) {
    RunMode.free => l.rm_free,
    RunMode.zone2 => l.rm_zone2,
    RunMode.endurance => l.rm_endurance,
    RunMode.tempo => l.rm_tempo,
    RunMode.vo2max => l.rm_vo2max,
    RunMode.hiit => l.rm_hiit,
  };
}

String runModeAbout(BuildContext context, RunMode m) {
  final l = context.l10n;
  return switch (m) {
    RunMode.free => l.rm_free_sub,
    RunMode.zone2 => l.rm_zone2_sub,
    RunMode.endurance => l.rm_endurance_sub,
    RunMode.tempo => l.rm_tempo_sub,
    RunMode.vo2max => l.rm_vo2max_sub,
    RunMode.hiit => l.rm_hiit_sub,
  };
}

IconData runModeIcon(RunMode m) => switch (m) {
  RunMode.free => LucideIcons.footprints,
  RunMode.zone2 => LucideIcons.heart,
  RunMode.endurance => LucideIcons.route,
  RunMode.tempo => LucideIcons.gauge,
  RunMode.vo2max => LucideIcons.flame,
  RunMode.hiit => LucideIcons.zap,
};

/// The heart rate the mode's main part aims for, as "128–141 bpm".
String? runModeTarget(RunMode m, int maxHr, int restHr) {
  final plan = phasesOf(m);
  final main = plan.where((p) => p.kind == PhaseKind.work || p.kind == PhaseKind.steady).firstOrNull;
  if (main == null || (!main.guardLow && !main.guardHigh)) return null;
  final lo = bpmAt(main.low, maxHr, restHr);
  final hi = bpmAt(main.high, maxHr, restHr);
  return main.high >= 1.0 ? '≥ $lo bpm' : '$lo–$hi bpm';
}

/// How an option of [m] reads: "60 min", "20 min" or "5 ×".
String runOptionLabel(RunMode m, int option) => optionIsRepeats(m) ? '$option ×' : '$option min';

/// Asks which run to do and how long; null when the sheet was closed.
Future<({RunMode mode, int option})?> pickRunMode(
  BuildContext context, {
  required int maxHr,
  required int restHr,
  required bool hasHr,
}) {
  // The last pick, and the length last chosen for each mode.
  final kept = LocalStore.settingMap(_pickKey);
  final last = RunMode.values.asNameMap()[kept['mode'] ?? LocalStore.setting<String>(_modeKey, 'free')] ?? RunMode.free;
  final keptOptions = kept['options'] is Map ? kept['options'] as Map : const {};
  final options = {
    for (final m in RunMode.values)
      m: switch (keptOptions[m.name]) {
        final int o when runOptions(m).contains(o) => o,
        _ => defaultOption(m),
      },
  };
  return showModalBottomSheet<({RunMode mode, int option})>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      final l = sheet.l10n;
      final muted = sheet.tokens.muted;
      return StatefulBuilder(
        builder: (sheet, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(l.rm_title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Text(hasHr ? l.rm_codes : l.rm_no_hr, style: TextStyle(fontSize: 12.5, color: muted)),
                ),
                for (final m in RunMode.values) ...[
                  ListTile(
                    key: ValueKey('run-mode-${m.name}'),
                    leading: Icon(runModeIcon(m)),
                    selected: m == last,
                    title: Text(runModeName(sheet, m), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      [
                        runModeAbout(sheet, m),
                        [
                          ?runModeTarget(m, maxHr, restHr),
                          if (m != RunMode.free) l.rm_total(planMinutes(phasesOf(m, options[m]))),
                        ].join(' · '),
                      ].where((t) => t.isNotEmpty).join('\n'),
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                    isThreeLine: true,
                    onTap: () async {
                      await LocalStore.writeSetting(_pickKey, {
                        'mode': m.name,
                        'options': {for (final e in options.entries) e.key.name: e.value},
                      });
                      if (sheet.mounted) Navigator.pop(sheet, (mode: m, option: options[m]!));
                    },
                  ),
                  if (runOptions(m).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 72, right: 12, bottom: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final o in runOptions(m))
                            ChoiceChip(
                              key: ValueKey('run-option-${m.name}-$o'),
                              label: Text(runOptionLabel(m, o)),
                              selected: options[m] == o,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setSheet(() => options[m] = o),
                            ),
                        ],
                      ),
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

String phaseName(BuildContext context, RunMode mode, RunPhase p, int repeat, int repeats) {
  final l = context.l10n;
  return switch (p.kind) {
    PhaseKind.warmup => l.rm_warmup,
    PhaseKind.cooldown => l.rm_cooldown,
    PhaseKind.recover => l.rm_recover,
    PhaseKind.work => repeats > 1 ? l.rm_rep(repeat, repeats) : runModeName(context, mode),
    PhaseKind.steady => runModeName(context, mode),
  };
}

/// What to do now: the phase, the time left, the target and how the heart
/// is doing against it.
class CoachBanner extends StatelessWidget {
  const CoachBanner({super.key, required this.coach, required this.state, required this.color});

  final ({RunMode mode, List<RunPhase> plan, int maxHr, int restHr, String title}) coach;
  final RecordingState state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = context.tokens.muted;
    final at = phaseAt(coach.plan, state.elapsed.inSeconds);
    if (at == null) {
      return _box(context, Icon(LucideIcons.flag, color: color), l.rm_done, l.rm_done_sub, null);
    }
    final p = at.phase;
    final works = [
      for (var i = 0; i < coach.plan.length; i++)
        if (coach.plan[i].kind == PhaseKind.work) i,
    ];
    final repeat = works.indexOf(at.index) + 1;
    final name = phaseName(context, coach.mode, p, repeat, works.length);
    final bpm = state.sensor?.hr ?? 0;
    final status = zoneStatus(p, bpm, coach.maxHr, coach.restHr);
    final lo = bpmAt(p.low, coach.maxHr, coach.restHr);
    final hi = bpmAt(p.high, coach.maxHr, coach.restHr);
    final target = !p.guardLow && !p.guardHigh
        ? (p.kind == PhaseKind.work ? l.rm_all_out : l.rm_easy)
        : !p.guardLow
        ? '< $hi bpm'
        : !p.guardHigh
        ? '≥ $lo bpm'
        : '$lo–$hi bpm';
    final (text, tint) = switch (status) {
      ZoneStatus.high => (l.rm_ease_off, const Color(0xFFFF453A)),
      ZoneStatus.low => (l.rm_pick_up, const Color(0xFF0A84FF)),
      ZoneStatus.inZone => (l.rm_in_zone, const Color(0xFF30D158)),
      ZoneStatus.none => (bpm > 0 ? '$bpm bpm' : l.rm_no_hr_short, muted),
    };
    final left = at.left;
    return _box(
      context,
      Icon(runModeIcon(coach.mode), color: color),
      left == null ? name : '$name · ${formatClock(Duration(seconds: left))}',
      '${l.rm_target} $target',
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
        child: Text(
          text,
          style: TextStyle(fontWeight: FontWeight.w800, color: tint),
        ),
      ),
    );
  }

  Widget _box(BuildContext context, Widget icon, String title, String sub, Widget? trailing) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        icon,
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(sub, style: TextStyle(fontSize: 12.5, color: context.tokens.muted)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
