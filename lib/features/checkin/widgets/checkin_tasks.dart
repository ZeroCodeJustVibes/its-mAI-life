// its mAI life: the check-in's short tasks: the Pulse ratings, a brief
// psychomotor vigilance task (PVT), a Stroop task and a 2-Back.
// Reactions are timed from the frame that shows the cue to the moment a
// finger touches the screen (pointer down), not when it lifts.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';

/// Milliseconds on a steady clock; tests pass the fake one.
typedef CheckinClock = int Function();

final _steady = Stopwatch()..start();
int _steadyMs() => _steady.elapsedMicroseconds ~/ 1000;

/// A stopwatch on a [CheckinClock].
class _Watch {
  _Watch(this.now);

  final CheckinClock now;
  int? _from;

  void start() => _from = now();
  void stop() => _from = null;
  int get ms => _from == null ? 0 : now() - _from!;
}

/// Starts [watch] once the frame that shows a cue has been drawn.
void _startOnFrame(_Watch watch) {
  watch.stop();
  SchedulerBinding.instance.addPostFrameCallback((_) => watch.start());
  SchedulerBinding.instance.scheduleFrame();
}

/// A bar that shows how much of a timed task is left.
class _TimeBar extends StatelessWidget {
  const _TimeBar({required this.left});

  final double left;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: left.clamp(0.0, 1.0),
        minHeight: 4,
        borderRadius: BorderRadius.circular(2),
      );
}

// ---- Pulse ---------------------------------------------------------------

/// KSS 1-9 with its verbal anchors, then clarity 1-5.
class PulseStep extends StatefulWidget {
  const PulseStep({super.key, required this.onDone});

  final void Function(int kss, int clarity) onDone;

  @override
  State<PulseStep> createState() => _PulseStepState();
}

class _PulseStepState extends State<PulseStep> {
  int? _kss;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final kss = [
      l.kss_1, l.kss_2, l.kss_3, l.kss_4, l.kss_5, //
      l.kss_6, l.kss_7, l.kss_8, l.kss_9,
    ];
    final clarity = [
      l.clarity_1, l.clarity_2, l.clarity_3, l.clarity_4, l.clarity_5,
    ];
    final theme = Theme.of(context);
    if (_kss == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(l.kss_question, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(l.kss_hint, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          for (var i = 0; i < 9; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ScoreTile(
                score: i + 1,
                label: kss[i],
                color: Color.lerp(
                  const Color(0xFF30D158),
                  const Color(0xFFFF453A),
                  i / 8,
                )!,
                onTap: () => setState(() => _kss = i + 1),
              ),
            ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(l.clarity_question, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(l.clarity_hint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        for (var i = 0; i < 5; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _ScoreTile(
              score: i + 1,
              label: clarity[i],
              color: Color.lerp(
                const Color(0xFFFF453A),
                const Color(0xFF30D158),
                i / 4,
              )!,
              onTap: () => widget.onDone(_kss!, i + 1),
            ),
          ),
        TextButton(
          onPressed: () => setState(() => _kss = null),
          child: Text(l.checkin_back_to_kss(_kss!)),
        ),
      ],
    );
  }
}

class _ScoreTile extends StatelessWidget {
  const _ScoreTile({
    required this.score,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final int score;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: color,
                  child: Text(
                    '$score',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(label)),
              ],
            ),
          ),
        ),
      );
}

// ---- PVT -----------------------------------------------------------------

/// Tap as soon as the counter appears. Cues come every 2-5 s at random; a
/// tap without a cue is a false start and restarts the wait.
class PvtTask extends StatefulWidget {
  const PvtTask({
    super.key,
    required this.seconds,
    required this.onDone,
    this.random,
    this.clock,
  });

  final int seconds;
  final ValueChanged<PvtResult> onDone;
  final math.Random? random;
  final CheckinClock? clock;

  @override
  State<PvtTask> createState() => _PvtTaskState();
}

class _PvtTaskState extends State<PvtTask> with SingleTickerProviderStateMixin {
  late final math.Random _random = widget.random ?? math.Random();
  late final _total = _Watch(widget.clock ?? _steadyMs);
  late final _cue = _Watch(widget.clock ?? _steadyMs);
  final _reactions = <int>[];
  var _falseStarts = 0;
  Timer? _wait;
  late final Ticker _ticker = createTicker((_) {
    if (!mounted) return;
    if (_showing && _cue.ms >= pvtTimeoutMs) {
      _respond(pvtTimeoutMs);
      return;
    }
    setState(() {});
  });
  var _showing = false;
  String _feedback = '';
  var _done = false;

  @override
  void initState() {
    super.initState();
    _total.start();
    _ticker.start();
    _scheduleCue();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  bool get _timeUp => _total.ms >= widget.seconds * 1000;

  void _scheduleCue() {
    _wait?.cancel();
    if (_timeUp) return _finish();
    final ms = 2000 + _random.nextInt(3001);
    _wait = Timer(Duration(milliseconds: ms), () {
      if (!mounted) return;
      if (_timeUp) return _finish();
      setState(() {
        _showing = true;
        _feedback = '';
      });
      _startOnFrame(_cue);
    });
  }

  void _respond(int ms) {
    _showing = false;
    _cue.stop();
    _reactions.add(ms);
    setState(() => _feedback = ms >= pvtTimeoutMs ? '—' : '$ms ms');
    _scheduleCue();
  }

  void _tap() {
    if (_done) return;
    if (!_showing) {
      _falseStarts++;
      setState(() => _feedback = context.l10n.pvt_too_early);
      _scheduleCue();
      return;
    }
    final ms = _cue.ms;
    if (ms < pvtFalseStartMs) {
      _falseStarts++;
      _showing = false;
      setState(() => _feedback = context.l10n.pvt_too_early);
      _scheduleCue();
      return;
    }
    _respond(ms);
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _wait?.cancel();
    _ticker.stop();
    widget.onDone(
      PvtResult(reactions: List.of(_reactions), falseStarts: _falseStarts),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final left = 1 - _total.ms / (widget.seconds * 1000);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _tap(),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: _TimeBar(left: left),
          ),
          Expanded(
            child: Center(
              child: _showing
                  ? Text(
                      '${_cue.ms}',
                      key: const Key('pvt-cue'),
                      style: TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w800,
                        color: tokens.warning,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    )
                  : Text(
                      _feedback,
                      style: TextStyle(fontSize: 22, color: tokens.muted),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              context.l10n.pvt_hint,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Stroop --------------------------------------------------------------

/// A colour word in some ink: tap the ink, not the word. Half the trials
/// match.
class StroopTask extends StatefulWidget {
  const StroopTask({
    super.key,
    required this.seconds,
    required this.onDone,
    this.random,
    this.clock,
  });

  final int seconds;
  final ValueChanged<StroopResult> onDone;
  final math.Random? random;
  final CheckinClock? clock;

  static const inks = [
    Color(0xFFE53935),
    Color(0xFF43A047),
    Color(0xFF1E88E5),
    Color(0xFFFDD835),
  ];

  @override
  State<StroopTask> createState() => _StroopTaskState();
}

class _StroopTaskState extends State<StroopTask> {
  late final math.Random _random = widget.random ?? math.Random();
  late final _total = _Watch(widget.clock ?? _steadyMs);
  late final _watch = _Watch(widget.clock ?? _steadyMs);
  final _trials = <StroopTrial>[];
  Timer? _clock;
  Timer? _gap;
  int? _word;
  int _ink = 0;
  var _done = false;

  @override
  void initState() {
    super.initState();
    _total.start();
    _clock = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() {});
    });
    _next();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _gap?.cancel();
    super.dispose();
  }

  void _next() {
    if (_total.ms >= widget.seconds * 1000) return _finish();
    final word = _random.nextInt(4);
    final match = _random.nextBool();
    var ink = word;
    if (!match) ink = (word + 1 + _random.nextInt(3)) % 4;
    setState(() {
      _word = word;
      _ink = ink;
    });
    _startOnFrame(_watch);
  }

  void _answer(int choice) {
    final word = _word;
    if (word == null || _done) return;
    _trials.add(
      StroopTrial(
        congruent: word == _ink,
        correct: choice == _ink,
        ms: _watch.ms,
      ),
    );
    setState(() => _word = null);
    _gap = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _next();
    });
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _clock?.cancel();
    widget.onDone(StroopResult(List.of(_trials)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final words = [l.stroop_red, l.stroop_green, l.stroop_blue, l.stroop_yellow];
    final left = 1 - _total.ms / (widget.seconds * 1000);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: _TimeBar(left: left),
        ),
        Expanded(
          child: Center(
            child: _word == null
                ? const SizedBox.shrink()
                : Text(
                    words[_word!].toUpperCase(),
                    key: const Key('stroop-word'),
                    style: TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w900,
                      color: StroopTask.inks[_ink],
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(l.stroop_hint, textAlign: TextAlign.center),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Semantics(
                      button: true,
                      label: words[i],
                      child: Listener(
                        onPointerDown: (_) => _answer(i),
                        child: Container(
                          height: 72,
                          decoration: BoxDecoration(
                            color: StroopTask.inks[i],
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---- 2-Back --------------------------------------------------------------

/// Letters every 2 s: tap Match when the letter is the same as two letters
/// before. About a third are matches.
class NBackTask extends StatefulWidget {
  const NBackTask({
    super.key,
    required this.seconds,
    required this.onDone,
    this.random,
  });

  final int seconds;
  final ValueChanged<NBackResult> onDone;
  final math.Random? random;

  static const letters = 'BCDFGHJKLMNPRSTVXZ';
  static const stepMs = 2000;
  static const showMs = 600;

  @override
  State<NBackTask> createState() => _NBackTaskState();
}

class _NBackTaskState extends State<NBackTask> {
  late final math.Random _random = widget.random ?? math.Random();
  final _seen = <String>[];
  Timer? _step;
  Timer? _hide;
  var _visible = false;
  var _responded = false;
  var _hits = 0, _misses = 0, _falseAlarms = 0, _rejections = 0;
  var _done = false;

  int get _steps => widget.seconds * 1000 ~/ NBackTask.stepMs;

  @override
  void initState() {
    super.initState();
    _show();
    _step = Timer.periodic(
      const Duration(milliseconds: NBackTask.stepMs),
      (_) => _advance(),
    );
  }

  @override
  void dispose() {
    _step?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  bool get _isTarget =>
      _seen.length > 2 && _seen.last == _seen[_seen.length - 3];

  void _score() {
    if (_seen.length <= 2) return;
    final target = _isTarget;
    if (target && _responded) _hits++;
    if (target && !_responded) _misses++;
    if (!target && _responded) _falseAlarms++;
    if (!target && !_responded) _rejections++;
  }

  void _advance() {
    if (!mounted) return;
    _score();
    if (_seen.length >= _steps) return _finish();
    _show();
  }

  void _show() {
    String letter;
    if (_seen.length >= 2 && _random.nextDouble() < 0.33) {
      letter = _seen[_seen.length - 2];
    } else {
      do {
        letter = NBackTask.letters[_random.nextInt(NBackTask.letters.length)];
      } while (_seen.length >= 2 && letter == _seen[_seen.length - 2]);
    }
    setState(() {
      _seen.add(letter);
      _visible = true;
      _responded = false;
    });
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: NBackTask.showMs), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _tap() {
    if (_done || _seen.length <= 2 || _responded) return;
    setState(() => _responded = true);
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _step?.cancel();
    _hide?.cancel();
    widget.onDone(
      NBackResult(
        hits: _hits,
        misses: _misses,
        falseAlarms: _falseAlarms,
        correctRejections: _rejections,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: _TimeBar(left: 1 - _seen.length / _steps),
        ),
        Expanded(
          child: Center(
            child: Text(
              _visible ? _seen.last : '',
              key: const Key('nback-letter'),
              style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(l.nback_hint, textAlign: TextAlign.center),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
          child: Listener(
            onPointerDown: (_) => _tap(),
            child: Container(
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _responded
                    ? scheme.primary
                    : scheme.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                l.nback_match,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: _responded ? scheme.onPrimary : scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
