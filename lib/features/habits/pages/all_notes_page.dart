import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/express/express_button.dart';
import 'package:its_mai_life/core/express/express_surface.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/extensions/inset_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/widgets/app_empty_state.dart';
import 'package:its_mai_life/core/widgets/app_text_field.dart';
import 'package:its_mai_life/features/habits/data/habit_note.dart';
import 'package:its_mai_life/features/habits/pages/note_editor_page.dart';
import 'package:its_mai_life/features/habits/pages/notes_page.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/state/notes_controller.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';
import 'package:its_mai_life/features/statistics/widgets/statistics_filters.dart';
import 'package:its_mai_life/core/extensions/color_extensions.dart';

class AllNotesPage extends StatefulWidget {
  const AllNotesPage({super.key, this.habitId});

  final String? habitId;

  @override
  State<AllNotesPage> createState() => _AllNotesPageState();
}

class _AllNotesPageState extends State<AllNotesPage> {
  late String? _habitId = widget.habitId;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// A general note for a day: today, or another day picked.
  Future<void> _addGeneral(BuildContext context) async {
    final l = context.l10n;
    final today = AppClock.today();
    final which = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('notes-general-today'),
              leading: const Icon(LucideIcons.calendarCheck),
              title: Text(l.today),
              onTap: () => Navigator.pop(sheet, today),
            ),
            ListTile(
              leading: const Icon(LucideIcons.calendarSearch),
              title: Text(l.notes_other_day),
              onTap: () async {
                final d = await showDatePicker(
                  context: sheet,
                  initialDate: today,
                  firstDate: DateTime(2000),
                  lastDate: today.addDays(365),
                );
                if (sheet.mounted) Navigator.pop(sheet, d?.atMidnight);
              },
            ),
          ],
        ),
      ),
    );
    if (which == null || !context.mounted) return;
    await AppNavigator.push(
      NoteEditorPage(habitId: HabitNote.dayHabitId, dayKey: which.dayKey, accent: context.colors.primary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final habits = context.watch<HabitsController>();
    final notes = context.watch<NotesController>();

    if (_habitId != null && habits.byId(_habitId!) == null) _habitId = null;

    final tagged = [
      for (final habit in habits.habits)
        if (notes.hasAny(habit.id)) habit,
    ];
    final all = notes.byDate(habitId: _habitId);
    final query = _query.trim().toLowerCase();
    final entries = query.isEmpty
        ? all
        : [
            for (final note in all)
              if (note.text.toLowerCase().contains(query) ||
                  (habits.byId(note.habitId)?.name.toLowerCase().contains(query) ??
                      false) ||
                  (note.isGeneral && context.l10n.notes_general.toLowerCase().contains(query)))
                note,
          ];

    final items = <Object>[];
    var day = '';
    for (final note in entries) {
      if (!note.isGeneral && habits.byId(note.habitId) == null) continue;
      if (note.date != day) {
        day = note.date;
        items.add(parseDayKey(note.date));
      }
      items.add(note);
    }

    final style = context.watch<SettingsController>();
    final express = style.isExpressStyle;
    final minimal = style.isMinimalStyle;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('notes-add-general'),
        onPressed: () => _addGeneral(context),
        icon: const Icon(LucideIcons.notebookPen),
        label: Text(context.l10n.notes_add_general),
      ),
      appBar: AppBar(
        toolbarHeight: express ? 60 : (minimal ? 52 : null),
        leadingWidth: express ? 68 : null,
        leading: express
            ? Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Center(
                  child: ExpressIconButton(
                    icon: LucideIcons.arrowLeft,
                    onPressed: () => AppNavigator.pop(),
                  ),
                ),
              )
            : null,
        title: express || minimal ? null : Text(context.l10n.notes_all),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                context.l10n.notes_count(entries.length),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.tokens.muted,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (express)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: ExpressHeadline(title: context.l10n.notes_all),
              ),
            if (minimal)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: MinimalTitle(title: context.l10n.notes_all),
              ),
            if (all.isNotEmpty || query.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: AppTextField(
                  hint: context.l10n.notes_search,
                  controller: _search,
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
            if (notes.hasAny(HabitNote.dayHabitId) && tagged.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    key: const ValueKey('notes-general-filter'),
                    avatar: const Icon(LucideIcons.notebookPen, size: 16),
                    label: Text(context.l10n.notes_general),
                    selected: _habitId == HabitNote.dayHabitId,
                    onSelected: (on) => setState(() => _habitId = on ? HabitNote.dayHabitId : null),
                  ),
                ),
              ),
            if (tagged.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: HabitFilter(
                  habits: tagged,
                  selected: _habitId,
                  onSelected: (id) => setState(() => _habitId = id),
                ),
              ),
            Expanded(
              child: items.isEmpty && query.isNotEmpty
                  ? AppEmptyState(
                      icon: LucideIcons.searchX,
                      title: context.l10n.todo_search_empty,
                    )
                  : items.isEmpty
                  ? AppEmptyState(
                      icon: LucideIcons.notebookPen,
                      title: context.l10n.notes_empty_all,
                      message: context.l10n.notes_hint,
                    )
                  : ListView.builder(
                      padding: context.pagePadding(16, 0, 16, 24),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        if (item is DateTime) {
                          return _DayLabel(date: item, first: index == 0);
                        }
                        final note = item as HabitNote;
                        final habit = habits.byId(note.habitId);
                        // A general note for the day has no habit.
                        final accent = habit?.color.shownIn(context) ?? context.colors.primary;
                        final name = habit?.name ?? context.l10n.notes_general;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: GestureDetector(
                            onTap: () => AppNavigator.push(
                              NotesPage(
                                habitId: note.habitId,
                                date: parseDayKey(note.date),
                                accent: accent,
                              ),
                            ),
                            child: NoteCard(
                              note: note,
                              date: parseDayKey(note.date),
                              accent: accent,
                              habitName: _habitId == null ? name : '',
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel({required this.date, required this.first});

  final DateTime date;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final today = AppClock.today();
    final days = today.epochDay - date.atMidnight.epochDay;
    final label = switch (days) {
      0 => context.l10n.today,
      1 => context.l10n.yesterday,
      -1 => context.l10n.tomorrow,
      _ => DateFormat.yMMMMd(Localizations.localeOf(context).toString())
          .format(date),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 4 : 14, 4, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: context.tokens.muted,
        ),
      ),
    );
  }
}
