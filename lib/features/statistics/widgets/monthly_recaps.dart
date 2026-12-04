// its mAI life: monthly recaps as story cards. A row of month bubbles on
// the statistics page; a tap plays the month full screen, card by card.
// SPDX-License-Identifier: GPL-3.0-only
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/icons/habit_glyph.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/utils/app_snackbar.dart';
import 'package:its_mai_life/core/utils/share_origin.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/statistics/data/monthly_recap.dart';

const _seenKey = 'recapsSeen';

String _monthKey(DateTime m) => '${m.year}-${m.month}';

String _monthName(BuildContext context, DateTime m, [String pattern = 'MMMM']) {
  final locale = Localizations.localeOf(context).toString();
  final text = DateFormat(pattern, locale).format(m);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// The month bubbles, newest first. Unwatched months have a coloured ring.
class MonthlyRecaps extends StatefulWidget {
  const MonthlyRecaps({super.key, required this.habits});

  final List<Habit> habits;

  @override
  State<MonthlyRecaps> createState() => _MonthlyRecapsState();
}

class _MonthlyRecapsState extends State<MonthlyRecaps> {
  List<MonthlyRecap>? _recaps;
  List<Habit>? _from;

  Set<String> get _seen => {
        for (final k in LocalStore.setting<List<dynamic>>(_seenKey, const []))
          '$k',
      };

  Future<void> _open(int index, List<MonthlyRecap> recaps) async {
    final seen = _seen..add(_monthKey(recaps[index].month));
    await LocalStore.writeSetting(_seenKey, seen.toList());
    await AppNavigator.push(RecapStoryPage(recaps: recaps, start: index));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(_from, widget.habits)) {
      _from = widget.habits;
      _recaps = MonthlyRecap.recent(widget.habits);
    }
    final recaps = _recaps!;
    if (recaps.isEmpty) return const SizedBox.shrink();
    final seen = _seen;
    final today = AppClock.today();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            context.l10n.recap_title,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
        ),
        SizedBox(
          height: 84 + MediaQuery.textScalerOf(context).scale(11.5) * 1.4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: recaps.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final r = recaps[i];
              final running =
                  r.month.year == today.year && r.month.month == today.month;
              return _Bubble(
                recap: r,
                seen: seen.contains(_monthKey(r.month)),
                label: running
                    ? context.l10n.recap_so_far_short
                    : _monthName(context, r.month),
                onTap: () => _open(i, recaps),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.recap,
    required this.seen,
    required this.label,
    required this.onTap,
  });

  final MonthlyRecap recap;
  final bool seen;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = recap.top?.habit.color ?? scheme.primary;
    final ring = seen
        ? null
        : SweepGradient(colors: [top, scheme.primary, scheme.tertiary, top]);
    return Semantics(
      button: true,
      label: '${context.l10n.recap_title}: $label',
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 80,
          child: Column(
            children: [
              Container(
                width: 70,
                height: 70,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: ring,
                  color: seen ? scheme.outlineVariant : null,
                ),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).scaffoldBackgroundColor,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [top, Color.lerp(top, Colors.black, 0.45)!],
                      ),
                    ),
                    alignment: Alignment.center,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.2,
                      child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _monthName(context, recap.month, 'MMM')
                              .replaceAll('.', '')
                              .toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            height: 1,
                          ),
                        ),
                        Text(
                          '${recap.totalDone}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: seen ? FontWeight.w500 : FontWeight.w700,
                  color: seen ? context.tokens.muted : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A month played as stories: tap right for next, left for back, hold to
/// pause. Runs on to the next month at the end.
class RecapStoryPage extends StatefulWidget {
  const RecapStoryPage({super.key, required this.recaps, this.start = 0});

  final List<MonthlyRecap> recaps;
  final int start;

  static const slideTime = Duration(seconds: 6);

  @override
  State<RecapStoryPage> createState() => _RecapStoryPageState();
}

class _RecapStoryPageState extends State<RecapStoryPage>
    with SingleTickerProviderStateMixin {
  late int _month = widget.start;
  int _slide = 0;
  bool _busy = false;
  final _shot = GlobalKey();
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: RecapStoryPage.slideTime)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        })
        ..forward();

  MonthlyRecap get _recap => widget.recaps[_month];

  int get _slides => _recap.habits.length + 2;

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _go(int month, int slide) {
    setState(() {
      _month = month;
      _slide = slide;
    });
    _clock.forward(from: 0);
  }

  void _next() {
    if (_slide < _slides - 1) return _go(_month, _slide + 1);
    if (_month < widget.recaps.length - 1) return _go(_month + 1, 0);
    Navigator.of(context).maybePop();
  }

  void _back() {
    if (_slide > 0) return _go(_month, _slide - 1);
    if (_month > 0) {
      final m = _month - 1;
      return _go(m, widget.recaps[m].habits.length + 1);
    }
    _go(_month, 0);
  }

  Future<void> _share() async {
    if (_busy) return;
    _clock.stop();
    setState(() => _busy = true);
    final origin = shareOrigin(context);
    final failed = context.l10n.share_failed;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw Exception('encode failed');
      final dir = await Directory.systemTemp.createTemp('recap_share');
      final file = File(
        '${dir.path}/recap_${_recap.month.year}_${_recap.month.month}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List());
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        sharePositionOrigin: origin,
      );
    } catch (_) {
      if (mounted) AppSnackbar.error(context, failed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _clock.forward();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    final slide = _slide == 0
        ? RecapIntroSlide(recap: recap)
        : _slide <= recap.habits.length
        ? RecapHabitSlide(recap: recap, item: recap.habits[_slide - 1])
        : RecapOutroSlide(recap: recap);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.sizeOf(context).width;
          d.localPosition.dx < w / 3 ? _back() : _next();
        },
        onLongPressStart: (_) => _clock.stop(),
        onLongPressEnd: (_) => _clock.forward(),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                key: _shot,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  child: KeyedSubtree(
                    key: ValueKey('$_month-$_slide'),
                    child: slide,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              top: pad.top + 8,
              child: AnimatedBuilder(
                animation: _clock,
                builder: (context, _) => Row(
                  children: [
                    for (var i = 0; i < _slides; i++)
                      Expanded(
                        child: Container(
                          height: 3,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: i < _slide
                                ? 1
                                : i == _slide
                                ? _clock.value
                                : 0,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 6,
              top: pad.top + 18,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(LucideIcons.x, color: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: pad.bottom + 18,
              child: Center(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _busy ? null : _share,
                  icon: const Icon(LucideIcons.share2, size: 18),
                  label: Text(context.l10n.share),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The shared look of a story card: a deep gradient in [color] with soft
/// circles, and room above and below for the bars and the share button.
class _StoryBackdrop extends StatelessWidget {
  const _StoryBackdrop({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final deep = Color.lerp(color, Colors.black, 0.62)!;
    final pad = MediaQuery.paddingOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(color, Colors.black, 0.15)!, deep],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -80,
            top: 60,
            child: _Blob(size: 260, color: Colors.white.withValues(alpha: 0.07)),
          ),
          Positioned(
            left: -60,
            bottom: 120,
            child: _Blob(size: 200, color: Colors.white.withValues(alpha: 0.05)),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(28, pad.top + 64, 28, pad.bottom + 90),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

const _kicker = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w800,
  letterSpacing: 2,
  color: Colors.white70,
);

class RecapIntroSlide extends StatelessWidget {
  const RecapIntroSlide({super.key, required this.recap});

  final MonthlyRecap recap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = AppClock.today();
    final running =
        recap.month.year == today.year && recap.month.month == today.month;
    final name = _monthName(context, recap.month);
    Widget stat(String value, String label, IconData icon) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Text(
                value,
                style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 16, color: Colors.white70),
                ),
              ),
            ],
          ),
        );
    return _StoryBackdrop(
      color: Theme.of(context).colorScheme.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${recap.month.year}', style: _kicker),
          const Spacer(),
          Text(
            running ? l.recap_so_far(name) : l.recap_your_month(name),
            style: const TextStyle(
              fontSize: 44,
              fontWeight: FontWeight.w900,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l.recap_in_review,
            style: const TextStyle(fontSize: 18, color: Colors.white70),
          ),
          const SizedBox(height: 36),
          stat('${recap.totalDone}', l.recap_checkins, LucideIcons.circleCheckBig),
          stat('${recap.activeDays}', l.recap_active_days, LucideIcons.calendarCheck),
          if (recap.perfectDays > 0)
            stat(
              '${recap.perfectDays}',
              l.recap_perfect_days,
              LucideIcons.sparkles,
            ),
          const Spacer(),
        ],
      ),
    );
  }
}

class RecapHabitSlide extends StatelessWidget {
  const RecapHabitSlide({super.key, required this.recap, required this.item});

  final MonthlyRecap recap;
  final RecapHabit item;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final habit = item.habit;
    final rank = recap.habits.indexOf(item) + 1;
    final before = _monthName(
      context,
      DateTime(recap.month.year, recap.month.month - 1),
    );
    final change = item.change;
    final amount = item.amount;
    return _StoryBackdrop(
      color: habit.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('#$rank · ${l.recap_frequent}'.toUpperCase(), style: _kicker),
          const Spacer(),
          Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Center(
                  child: HabitGlyph(glyph: habit.icon, size: 32, color: Colors.white),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  habit.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${item.days}',
                style: const TextStyle(
                  fontSize: 108,
                  fontWeight: FontWeight.w900,
                  height: 0.9,
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  l.recap_days(item.days),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              const Spacer(),
              _RateRing(pct: item.ratePct),
            ],
          ),
          const SizedBox(height: 24),
          _Line(LucideIcons.flame, l.recap_best_run(item.bestRun)),
          if (habit.kind == HabitKind.quantitative && amount > 0)
            _Line(
              LucideIcons.sigma,
              l.recap_total(
                '${NumberFormat.decimalPattern().format(amount.round())}'
                '${habit.unitLabel.isEmpty ? '' : ' ${habit.unitLabel}'}',
              ),
            ),
          _Line(
            change > 0
                ? LucideIcons.trendingUp
                : change < 0
                ? LucideIcons.trendingDown
                : LucideIcons.equal,
            change == 0
                ? l.recap_same(before)
                : l.recap_change(change > 0 ? '+$change' : '$change', before),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Colors.white70),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

class _RateRing extends StatelessWidget {
  const _RateRing({required this.pct});

  final int pct;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 84,
        height: 84,
        child: CustomPaint(
          painter: _RingPainter(pct / 100),
          child: Center(
            child: Text(
              '$pct%',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.ratio);

  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);
    final arc = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * ratio, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ratio != ratio;
}

class RecapOutroSlide extends StatelessWidget {
  const RecapOutroSlide({super.key, required this.recap});

  final MonthlyRecap recap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final top = recap.top;
    // 2024-01-01 was a Monday.
    final weekday = recap.bestWeekday == 0
        ? null
        : DateFormat('EEEE', locale)
            .format(DateTime(2024, 1, recap.bestWeekday));
    final next = _monthName(
      context,
      DateTime(recap.month.year, recap.month.month + 1),
    );
    Widget tile(String kicker, String value, IconData icon) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 26),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kicker.toUpperCase(), style: _kicker.copyWith(fontSize: 11)),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    return _StoryBackdrop(
      color: const Color(0xFFFF6B4A),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_monthName(context, recap.month).toUpperCase(), style: _kicker),
          const Spacer(),
          if (top != null)
            tile(l.recap_most_kept, top.habit.name, LucideIcons.trophy),
          if (weekday != null)
            tile(l.recap_best_day, weekday, LucideIcons.calendarHeart),
          if (recap.perfectDays > 0)
            tile(
              l.recap_perfect_days,
              '${recap.perfectDays}',
              LucideIcons.sparkles,
            ),
          const SizedBox(height: 24),
          Text(
            l.recap_next(next),
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}
