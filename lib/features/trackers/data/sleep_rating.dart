// its mAI life: how you felt you slept, rated by hand, kept by the day you
// woke up next to what was measured.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:its_mai_life/features/trackers/data/measurements.dart';

/// Your own rating of a night, 1 (terrible) to 5 (great), by its wake day.
final sleepRatings = DayStore<int>(
  'lifeSleepRating',
  (v) => {'r': v},
  (m) => (m['r'] as num).toInt().clamp(1, 5),
);

/// The faces for ratings 1 to 5.
const sleepRatingFaces = ['😫', '😕', '😐', '🙂', '😄'];
