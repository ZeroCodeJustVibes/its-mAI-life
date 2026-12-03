// its mAI life: group headers between habit cards.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/widgets.dart';

/// One row of a habit list: a group [header] or the habit at [habit].
typedef HabitListRow = ({Widget? header, int habit});

/// The rows for [count] habits with [breaks] (a header before the habit at
/// that index).
List<HabitListRow> habitRows(int count, Map<int, Widget> breaks) => [
  for (var i = 0; i < count; i++) ...[
    if (breaks[i] case final header?) (header: header, habit: -1),
    (header: null, habit: i),
  ],
];
