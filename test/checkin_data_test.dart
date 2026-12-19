// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/checkin/data/checkin.dart';
import 'package:its_mai_life/features/checkin/data/checkin_advice.dart';
import 'package:its_mai_life/features/checkin/data/checkin_store.dart';
import 'package:its_mai_life/features/habits/data/completion.dart';
import 'package:its_mai_life/features/trackers/data/sleep_nights.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('the PVT scores median, both lapse counts and false starts', () {
    const r = PvtResult(
      reactions: [250, 300, 360, 520, 280, 3000],
      falseStarts: 2,
    );
    expect(r.stimuli, 6);
    expect(r.medianMs, 330);
    expect(r.lapses, 3);
    expect(r.lapsesClassic, 2);
    expect(r.falseStarts, 2);
  });

  test('Stroop interference is mismatched minus matched, correct only', () {
    const r = StroopResult([
      StroopTrial(congruent: true, correct: true, ms: 600),
      StroopTrial(congruent: true, correct: true, ms: 700),
      StroopTrial(congruent: false, correct: true, ms: 800),
      StroopTrial(congruent: false, correct: true, ms: 900),
      StroopTrial(congruent: false, correct: false, ms: 300),
    ]);
    expect(r.accuracyPct, 80);
    expect(r.interferenceMs, 200);
  });

  test('2-Back accuracy counts hits and correct rejections', () {
    const r = NBackResult(
      hits: 4,
      misses: 1,
      falseAlarms: 1,
      correctRejections: 14,
    );
    expect(r.accuracyPct, 90);
  });

  test('a later run on the same day adds to the record', () async {
    final day = AppClock.today().dayKey;
    final start = DateTime.now();
    await CheckinStore.save(
      Checkin(date: day, startedAt: start, tier: CheckinTier.pulse).withPulse(6, 3),
    );
    await CheckinStore.save(
      Checkin(
        date: day,
        startedAt: start,
        tier: CheckinTier.focus,
      ).withPvt(const PvtResult(reactions: [300, 310, 400], falseStarts: 0)),
    );
    final saved = CheckinStore.on(day)!;
    expect(saved.tier, CheckinTier.focus);
    expect(saved.kss, 6);
    expect(saved.pvtLapses, 1);
    expect(CheckinStore.all(), hasLength(1));
    expect(CheckinStore.calibrating(saved, CheckinStore.all()), isTrue);
    final csv = CheckinStore.csv().split('\n');
    expect(csv.first, startsWith('Date,Started_At,Tier'));
    expect(csv[1], contains(',6,3,310,1,0,0,3,'));
  });

  test('the deep dive is recommended after a short night or a trigger', () {
    const prefs = CheckinPrefs();
    expect(adviseCheckin(prefs: prefs).tier, CheckinTier.focus);
    final short = adviseCheckin(prefs: prefs, sleepMinutes: 350);
    expect(short.tier, CheckinTier.audit);
    expect(short.reasons.single.$1, CheckinReason.shortSleep);
    expect(
      adviseCheckin(prefs: prefs, efficiencyPct: 80).reasons.single.$1,
      CheckinReason.poorSleep,
    );
  });

  test('a trigger habit counts from the evening hour when it has a time', () {
    final today = AppClock.today();
    final yesterday = today.addDays(-1).dayKey;
    final late = testHabit(id: 'a', name: 'Drinks').copyWith(
      completions: {
        yesterday: Completion(date: yesterday, hour: 22, minute: 10),
      },
    );
    final early = testHabit(id: 'b', name: 'Lunch beer').copyWith(
      completions: {
        yesterday: Completion(date: yesterday, hour: 13),
      },
    );
    final untimed = testHabit(id: 'c', name: 'Wine').copyWith(
      completions: {
        yesterday: Completion(date: yesterday),
      },
    );
    final prefs = const CheckinPrefs(triggerHabits: {'a', 'b', 'c'});
    expect(
      lateTriggers([late, early, untimed], prefs, today).map((h) => h.id),
      ['a', 'c'],
    );
  });

  test('pearson finds a clean line', () {
    expect(pearson([(1, 2), (2, 4), (3, 6)]), closeTo(1, 1e-9));
    expect(pearson([(1, 1), (2, 2)]), isNull);
  });

  test('short sleep counts only the night that ended today', () {
    final today = AppClock.today();
    SleepNight night(DateTime day, int minutes) => SleepNight(
      day: day.dayKey,
      start: day.subtract(const Duration(hours: 1)),
      end: day.add(const Duration(hours: 7)),
      asleepMinutes: minutes,
    );
    final yesterday = today.addDays(-1);
    // Last night not synced yet: the night before is not taken for it.
    expect(sleptMinutes(const [], today, nights: {yesterday.dayKey: night(yesterday, 300)}), isNull);
    expect(sleptMinutes(const [], today, nights: {today.dayKey: night(today, 420)}), 420);
  });
}
