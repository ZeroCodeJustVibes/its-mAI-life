import 'package:flutter_test/flutter_test.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/features/trackers/data/blood_pressure.dart';
import 'package:its_mai_life/features/trackers/data/heart_health.dart';
import 'package:its_mai_life/features/trackers/data/measurements.dart';
import 'package:its_mai_life/services/health_sync.dart';

import 'support/app_harness.dart';

void main() {
  useEmptyStore();

  test('VO2max from the heart rate ratio', () {
    // 15.3 × 190 / 60
    expect(HeartHealth.estimateVo2max(maxHr: 190, resting: 60), closeTo(48.45, 0.01));
    expect(HeartHealth.estimateVo2max(maxHr: 190, resting: null), isNull);
    expect(HeartHealth.estimateVo2max(maxHr: 190, resting: 20), isNull);
  });

  test('fitness levels and fitness age follow age and sex', () {
    expect(HeartHealth.fitnessLevel(50, 35, ProfileSex.male), HealthLevel.superior);
    expect(HeartHealth.fitnessLevel(41, 35, ProfileSex.male), HealthLevel.good);
    expect(HeartHealth.fitnessLevel(41, 35, ProfileSex.female), HealthLevel.excellent);
    expect(HeartHealth.fitnessLevel(20, 25, ProfileSex.male), HealthLevel.low);
    // A better value means a younger fitness age.
    final fit = HeartHealth.fitnessAge(48, ProfileSex.male);
    final unfit = HeartHealth.fitnessAge(32, ProfileSex.male);
    expect(fit, lessThan(unfit));
    expect(fit, inInclusiveRange(20, 80));
    expect(HeartHealth.fitnessAge(10, ProfileSex.male), 80);
    expect(HeartHealth.fitnessAge(70, ProfileSex.female), 20);
  });

  test('the panel reads the trackers', () async {
    final today = AppClock.today();
    await HeartDays.save({
      for (var i = 0; i < 20; i++)
        today.addDays(-i).dayKey: HeartDay(resting: i < 7 ? 55 : 60, hrv: i < 7 ? 30 : 50, max: 180),
    });
    await vitalsNights.save({today.dayKey: const VitalsNight(spo2: 93, spo2Min: 88)});
    await BloodPressure.save(BpReading(id: 'a', at: today, systolic: 125, diastolic: 82));
    await Measurements.save(MeasureType.glucose, Measurement(id: 'g', at: today, value: 6.0));
    final h = HeartHealth.on(today, UserProfile(birthDate: DateTime(today.year - 40), sex: ProfileSex.male));
    expect(h.resting, 55);
    expect(h.restingBefore, 60);
    expect(h.restingLevel, RangeLevel.normal);
    expect(h.hrvLevel, RangeLevel.low);
    expect(h.spo2Level, RangeLevel.low);
    expect(h.pressure!.category, BpCategory.normal);
    expect(h.glucoseLevel, RangeLevel.high);
    // 208 − 0.7 × 40 = 180 over the 14 days' median resting rate, 57.5.
    expect(h.vo2max.estimate, closeTo(47.90, 0.01));
    expect(h.vo2max.measured, isNull);
    expect(h.vo2max.level, HealthLevel.excellent);
  });

  test('VO2max counts from the max and resting heart rate set by hand, week by week', () async {
    final today = AppClock.today();
    await HeartDays.save({for (var i = 0; i < 30; i++) today.addDays(-i).dayKey: HeartDay(resting: i < 14 ? 50 : 60)});
    final hand = UserProfile(
      birthDate: DateTime(today.year - 40),
      sex: ProfileSex.male,
      maxHeartRate: 190,
      restingHeartRate: 50,
      hrManual: true,
    );
    final v = HeartHealth.vo2maxOn(today, hand);
    expect(v.estimate, closeTo(15.3 * 190 / 50, 0.01));
    expect((v.maxHr, v.restHr), (190, 50));
    // Without a resting rate set by hand, each week's own 14 days count.
    final auto = UserProfile(
      birthDate: DateTime(today.year - 40),
      sex: ProfileSex.male,
      maxHeartRate: 190,
      hrManual: true,
    );
    final history = HeartHealth.vo2maxHistory(auto, weeks: 3);
    expect(history[today.dayKey], closeTo(15.3 * 190 / 50, 0.01));
    expect(history[today.addDays(-14).dayKey], closeTo(15.3 * 190 / 60, 0.01));
  });
}
