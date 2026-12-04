// its mAI life: one morning check-in: the conditions, the tier, its tasks
// and the result, with a way to add the longer tasks afterwards.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_advice.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_tasks.dart';
import 'package:its_mai_life/features/checkin/widgets/checkin_text.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/services/app_icon_service.dart';

enum _Block { pulse, pvt, stroop, nback }

enum _Step { start, intro, task, result }

class CheckinPage extends StatefulWidget {
  const CheckinPage({
    super.key,
    required this.habitId,
    this.advice,
    this.wakeAt,
  });

  final String habitId;
  final CheckinAdvice? advice;

  /// When you woke up today (from Health Connect or the profile).
  final DateTime? wakeAt;

  @override
  State<CheckinPage> createState() => _CheckinPageState();
}

class _CheckinPageState extends State<CheckinPage> {
  final _prefs = CheckinStore.prefs();
  var _preCaffeine = true;
  var _quiet = true;
  var _step = _Step.start;
  CheckinTier _tier = CheckinTier.focus;
  var _plan = <_Block>[];
  var _at = 0;
  Checkin? _saved;
  DateTime _startedAt = DateTime.now();
  String _device = '';

  @override
  void initState() {
    super.initState();
    _tier = widget.advice?.tier ?? CheckinTier.focus;
    _saved = CheckinStore.on(AppClock.today().dayKey);
    unawaited(
      AppIconService.deviceModel().then((d) => _device = d),
    );
  }

  List<_Block> _blocksOf(CheckinTier tier) => switch (tier) {
        CheckinTier.pulse => [_Block.pulse],
        CheckinTier.focus => [_Block.pulse, _Block.pvt],
        CheckinTier.audit => [
            _Block.pulse,
            _Block.pvt,
            _Block.stroop,
            _Block.nback,
          ],
      };

  bool _doneToday(_Block b) {
    final s = _saved;
    if (s == null) return false;
    return switch (b) {
      _Block.pulse => s.kss != null,
      _Block.pvt => s.pvtMedianMs != null,
      _Block.stroop => s.stroopAccuracyPct != null,
      _Block.nback => s.nbackAccuracyPct != null,
    };
  }

  /// Runs [tier]; a longer tier than today's skips what is already done.
  void _begin(CheckinTier tier) {
    final extend = _saved != null && tier.index > _saved!.tier.index;
    _plan = [
      for (final b in _blocksOf(tier))
        if (!extend || !_doneToday(b)) b,
    ];
    _tier = tier;
    _at = 0;
    _startedAt = DateTime.now();
    _goTo(_plan.first);
  }

  void _goTo(_Block block) {
    setState(() {
      _step = block == _Block.pulse ? _Step.task : _Step.intro;
    });
  }

  Checkin _base(CheckinTier tier) {
    final wake = widget.wakeAt;
    return Checkin(
      date: AppClock.today().dayKey,
      startedAt: _startedAt,
      tier: tier,
      minutesAfterWake:
          wake == null ? null : _startedAt.difference(wake).inMinutes,
      preCaffeine: _preCaffeine,
      distractionFree: _quiet,
      device: _device,
      escalated: widget.advice?.escalated ?? false,
    );
  }

  /// The tier a run has reached once [block] is done: the audit only
  /// counts once its last task is done.
  CheckinTier _reached(_Block block) => switch (block) {
        _Block.pulse => CheckinTier.pulse,
        _Block.pvt || _Block.stroop => CheckinTier.focus,
        _Block.nback => CheckinTier.audit,
      };

  Future<void> _record(_Block block, Checkin Function(Checkin) add) async {
    final reached = _reached(block);
    final saved = await CheckinStore.save(add(_base(reached)));
    _saved = saved;
    if (!mounted) return;
    await context.read<HabitsController>().setProgress(
          widget.habitId,
          AppClock.today(),
          saved.tier.number.toDouble(),
        );
    if (!mounted) return;
    _at++;
    if (_at < _plan.length) {
      _goTo(_plan[_at]);
    } else {
      setState(() => _step = _Step.result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final running = _step == _Step.task && _plan[_at] != _Block.pulse;
    return PopScope(
      canPop: !running,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.checkin_title),
          automaticallyImplyLeading: !running,
        ),
        body: SafeArea(child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) => switch (_step) {
        _Step.start => _startView(context),
        _Step.intro => _introView(context, _plan[_at]),
        _Step.task => _taskView(_plan[_at]),
        _Step.result => _resultView(context),
      };

  Widget _startView(BuildContext context) {
    final l = context.l10n;
    final tokens = context.tokens;
    final advice = widget.advice;
    final saved = _saved;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(l.checkin_pre_title, style: Theme.of(context).textTheme.titleMedium),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _preCaffeine,
          onChanged: (v) => setState(() => _preCaffeine = v ?? false),
          title: Text(l.checkin_pre_caffeine),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _quiet,
          onChanged: (v) => setState(() => _quiet = v ?? false),
          title: Text(l.checkin_pre_quiet),
        ),
        if (!_preCaffeine || !_quiet)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l.checkin_flagged_note,
              style: TextStyle(color: tokens.warning),
            ),
          ),
        if (saved != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l.checkin_today_done(tierName(context, saved.tier)),
              style: TextStyle(color: tokens.muted),
            ),
          ),
        const SizedBox(height: 8),
        for (final tier in CheckinTier.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _TierTile(
              tier: tier,
              recommended: advice?.tier == tier,
              reasons: advice?.tier == tier && tier == CheckinTier.audit
                  ? advice!.reasons
                  : const [],
              onTap: () => _begin(tier),
            ),
          ),
      ],
    );
  }

  Widget _introView(BuildContext context, _Block block) {
    final l = context.l10n;
    final (title, text, icon) = switch (block) {
      _Block.pvt => (l.pvt_intro_title, l.pvt_intro, LucideIcons.timer),
      _Block.stroop => (l.stroop_intro_title, l.stroop_intro, LucideIcons.palette),
      _ => (l.nback_intro_title, l.nback_intro, LucideIcons.brain),
    };
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, size: 48),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: () => setState(() => _step = _Step.task),
            child: Text(l.checkin_start),
          ),
        ],
      ),
    );
  }

  Widget _taskView(_Block block) => switch (block) {
        _Block.pulse => PulseStep(
            onDone: (kss, clarity) =>
                _record(block, (c) => c.withPulse(kss, clarity)),
          ),
        _Block.pvt => PvtTask(
            seconds: _tier == CheckinTier.audit
                ? _prefs.pvtAuditSeconds
                : _prefs.pvtFocusSeconds,
            onDone: (r) => _record(block, (c) => c.withPvt(r)),
          ),
        _Block.stroop => StroopTask(
            seconds: _prefs.stroopSeconds,
            onDone: (r) => _record(block, (c) => c.withStroop(r)),
          ),
        _Block.nback => NBackTask(
            seconds: _prefs.nbackSeconds,
            onDone: (r) => _record(block, (c) => c.withNBack(r)),
          ),
      };

  Widget _resultView(BuildContext context) {
    final l = context.l10n;
    final saved = _saved!;
    final all = CheckinStore.all();
    final calibrating = CheckinStore.calibrating(saved, all);
    final session = all.where((c) => c.pvtMedianMs != null).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(l.checkin_done_title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        ...resultLines(context, saved).map(
          (line) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(line, style: const TextStyle(fontSize: 16)),
          ),
        ),
        if (averageLine(context, all, CheckinStore.prefs()) case final avg?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(avg, style: TextStyle(color: context.tokens.muted)),
          ),
        if (calibrating && saved.pvtMedianMs != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              l.checkin_calibrating(
                session,
                CheckinStore.calibrationSessions,
              ),
              style: TextStyle(color: context.tokens.muted),
            ),
          ),
        const SizedBox(height: 24),
        if (saved.tier == CheckinTier.pulse)
          OutlinedButton(
            onPressed: () => _begin(CheckinTier.focus),
            child: Text(l.checkin_add_focus),
          ),
        if (saved.tier != CheckinTier.audit) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _begin(CheckinTier.audit),
            child: Text(l.checkin_add_audit),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(l.checkin_finish),
        ),
      ],
    );
  }
}

class _TierTile extends StatelessWidget {
  const _TierTile({
    required this.tier,
    required this.recommended,
    required this.reasons,
    required this.onTap,
  });

  final CheckinTier tier;
  final bool recommended;
  final List<(CheckinReason, String)> reasons;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final sub = switch (tier) {
      CheckinTier.pulse => l.checkin_tier_pulse_sub,
      CheckinTier.focus => l.checkin_tier_focus_sub,
      CheckinTier.audit => l.checkin_tier_audit_sub,
    };
    return Material(
      color: recommended
          ? scheme.primary.withValues(alpha: 0.14)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tierName(context, tier),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (recommended)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l.checkin_recommended,
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(sub),
              for (final r in reasons)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '• ${reasonText(context, r)}',
                    style: TextStyle(color: context.tokens.warning),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
