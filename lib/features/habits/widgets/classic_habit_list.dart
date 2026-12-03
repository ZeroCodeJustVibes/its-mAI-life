import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/widgets/keep_built.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/inset_extensions.dart';
import 'package:its_mai_life/core/utils/responsive.dart';
import 'package:its_mai_life/core/widgets/pane_mark.dart';
import 'package:its_mai_life/core/widgets/stacked_corners.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/habits/widgets/habit_list_rows.dart';
import 'package:its_mai_life/features/habits/widgets/habit_card.dart';
import 'package:its_mai_life/features/habits/widgets/habit_heatmap.dart';
import 'package:its_mai_life/features/habits/widgets/habit_entrance.dart';
import 'package:its_mai_life/features/habits/widgets/habit_grid.dart';
import 'package:its_mai_life/features/habits/widgets/slot_transition.dart';
import 'package:its_mai_life/features/habits/widgets/swipe_check.dart';
import 'package:its_mai_life/core/extensions/color_extensions.dart';

class ClassicHabitList extends StatelessWidget {
  const ClassicHabitList({
    super.key,
    required this.habits,
    required this.mode,
    required this.reordering,
    required this.header,
    required this.onReorder,
    required this.onOpen,
    required this.onToggleToday,
    required this.onToggleDay,
    required this.onLongPress,
    this.onSwipe,
    this.leaving = const {},
    this.fold,
    this.more = const [],
    this.breaks = const {},
  });

  /// Group headers, shown before the habit at each index.
  final Map<int, Widget> breaks;

  final List<Habit> habits;
  final HeatmapMode mode;
  final bool reordering;
  final Set<String> leaving;
  final Widget header;
  final Widget? fold;
  final List<Habit> more;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<Habit> onOpen;
  final ValueChanged<Habit> onToggleToday;
  final void Function(Habit habit, DateTime date) onToggleDay;
  final ValueChanged<Habit> onLongPress;
  final ValueChanged<Habit>? onSwipe;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final columns =
              reordering || !hasRoom(context) ? 1 : habitColumns(box.maxWidth);
          return columns > 1 ? _grid(context, columns) : _list(context);
        },
      );

  Widget _grid(BuildContext context, int columns) {
    final compact = context.watch<SettingsController>().compactCards;
    return HabitGrid(
      columns: columns,
      header: header,
      count: habits.length,
      fold: fold,
      moreCount: more.length,
      gap: compact ? 4 : 12,
      padding: context.pagePadding(
        16,
        8 + MediaQuery.paddingOf(context).top,
        16,
        104,
      ),
      cell: (context, extra, slot, spot) {
        final habit = (extra ? more : habits)[slot];
        final corners = compact
            ? spot.corners(const Radius.circular(22), const Radius.circular(8))
            : BorderRadius.circular(24);
        return HabitEntrance(
          key: ValueKey(habit.id),
          index: slot,
          child: Opacity(
            opacity: extra ? 0.6 : 1,
            child: SlotTransition(
              leaving: leaving.contains(habit.id),
              child: PaneMark(
                id: habit.id,
                tint: habit.color.shownIn(context),
                corners: corners,
                child: SwipeCheck(
                  done: habit.isCompletedOn(AppClock.today()),
                  tint: habit.color.shownIn(context),
                  corners: corners,
                  onSwipe: onSwipe == null ? null : () => onSwipe!(habit),
                  child: KeepBuilt(
                    keys: [habit, mode, compact, corners, AppClock.today()],
                    build: () => HabitCard(
                      habit: habit,
                      mode: mode,
                      corners: compact ? corners : null,
                      onOpen: () => onOpen(habit),
                      onToggleToday: () => onToggleToday(habit),
                      onToggleDay: (date) => onToggleDay(habit, date),
                      onLongPress: () => onLongPress(habit),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _list(BuildContext context) {
    final rows = habitRows(habits.length, reordering ? const {} : breaks);
    return ReorderableListView.builder(
      padding: context.pagePadding(
        16,
        8 + MediaQuery.paddingOf(context).top,
        16,
        104,
      ),
      itemCount: rows.length + (fold == null ? 0 : 1 + more.length),
      buildDefaultDragHandles: false,
      onReorder: (oldIndex, newIndex) {
        onReorder(oldIndex, newIndex);
      },
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        child: child,
      ),
      header: header,
      itemBuilder: (context, row) {
        if (row < rows.length && rows[row].header != null) {
          return KeyedSubtree(
            key: ValueKey('break-$row'),
            child: rows[row].header!,
          );
        }
        final index = row < rows.length
            ? rows[row].habit
            : row - rows.length + habits.length;
        if (index == habits.length) {
          return KeyedSubtree(key: const ValueKey('fold'), child: fold!);
        }
        final extra = index > habits.length;
        final group = extra ? more : habits;
        final slot = extra ? index - habits.length - 1 : index;
        final habit = group[slot];
        if (reordering) {
          return ReorderableDelayedDragStartListener(
            key: ValueKey(habit.id),
            index: index,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: HabitCard(
                      habit: habit,
                      mode: mode,
                      onOpen: () {},
                      onToggleToday: () {},
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      LucideIcons.gripVertical,
                      color: context.tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final compact = context.watch<SettingsController>().compactCards;
        return HabitEntrance(
          key: ValueKey(habit.id),
          index: index,
          child: Opacity(
            opacity: extra ? 0.6 : 1,
            child: SlotTransition(
            leaving: leaving.contains(habit.id),
            child: Padding(
              padding: EdgeInsets.only(bottom: compact ? 3 : 12),
              child: PaneMark(
                id: habit.id,
                tint: habit.color.shownIn(context),
                corners: compact
                    ? stackedCorners(slot, group.length)
                    : BorderRadius.circular(24),
                child: SwipeCheck(
                  done: habit.isCompletedOn(AppClock.today()),
                  tint: habit.color.shownIn(context),
                  corners: compact
                      ? stackedCorners(slot, group.length)
                      : BorderRadius.circular(24),
                  onSwipe: onSwipe == null ? null : () => onSwipe!(habit),
                  child: KeepBuilt(
                  keys: [habit, mode, compact, slot, group.length, AppClock.today()],
                  build: () => HabitCard(
                    habit: habit,
                    mode: mode,
                    corners: compact
                        ? stackedCorners(slot, group.length)
                        : null,
                    onOpen: () => onOpen(habit),
                    onToggleToday: () => onToggleToday(habit),
                    onToggleDay: (date) => onToggleDay(habit, date),
                    onLongPress: () => onLongPress(habit),
                  ),
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}
