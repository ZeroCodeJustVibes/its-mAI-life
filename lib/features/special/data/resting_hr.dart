// its mAI life: the resting heart rate the training load counts from.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';
import 'package:its_mai_life/services/health_sync.dart';

/// The resting heart rate set in the profile, else the median of the last
/// 30 days measured; 0 when neither is known.
int restingHrFor(UserProfile profile) {
  if (profile.restingHeartRate > 0) return profile.restingHeartRate;
  final today = AppClock.today();
  final from = today.addDays(-30).epochDay;
  final values = [
    for (final e in HeartDays.all().entries)
      if (dayKeyEpoch(e.key) >= from)
        if (e.value.resting case final r? when r > 30 && r < 110) r,
  ]..sort();
  return values.isEmpty ? 0 : values[values.length ~/ 2];
}

/// The resting heart rate the heart rate zones count from: only when the
/// profile asks for zones from the reserve, else 0 (share of the maximum).
int zoneRestHrFor(UserProfile profile) => profile.hrZonesReserve ? restingHrFor(profile) : 0;
