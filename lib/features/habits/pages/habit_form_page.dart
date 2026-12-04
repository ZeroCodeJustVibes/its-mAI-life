import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:its_mai_life/features/habits/widgets/habit_delete.dart';
import 'package:its_mai_life/core/shortcuts/app_shortcuts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:its_mai_life/app/theme/app_palette.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';
import 'package:its_mai_life/core/extensions/date_extensions.dart';
import 'package:its_mai_life/core/extensions/color_extensions.dart';
import 'package:its_mai_life/core/extensions/inset_extensions.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';
import 'package:its_mai_life/core/icons/habit_icons.dart';
import 'package:its_mai_life/core/routing/app_navigator.dart';
import 'package:its_mai_life/core/utils/amount_format.dart';
import 'package:its_mai_life/core/utils/app_snackbar.dart';
import 'package:its_mai_life/core/utils/cover_storage.dart';
import 'package:its_mai_life/core/widgets/top_fade.dart';
import 'package:its_mai_life/core/widgets/app_confirm_dialog.dart';
import 'package:its_mai_life/core/widgets/app_text_field.dart';
import 'package:its_mai_life/core/widgets/section_label.dart';
import 'package:its_mai_life/features/habits/data/habit.dart';
import 'package:its_mai_life/features/special/widgets/recommended_sheet.dart';
import 'package:its_mai_life/features/habits/data/reminder.dart';
import 'package:its_mai_life/features/habits/data/substep.dart';
import 'package:its_mai_life/features/habits/state/habits_controller.dart';
import 'package:its_mai_life/features/habits/widgets/color_picker.dart';
import 'package:its_mai_life/features/habits/widgets/habit_form_basics.dart';
import 'package:its_mai_life/features/focus/widgets/focus_duration_fields.dart';
import 'package:its_mai_life/features/habits/widgets/flag_group.dart';
import 'package:its_mai_life/features/habits/widgets/habit_form_kind.dart';
import 'package:its_mai_life/features/habits/widgets/habit_goal_cards.dart';
import 'package:its_mai_life/core/widgets/number_keypad_dialog.dart';
import 'package:its_mai_life/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:its_mai_life/features/habits/widgets/habit_form_schedule.dart';
import 'package:its_mai_life/features/habits/widgets/habit_time_fields.dart';
import 'package:its_mai_life/features/habits/widgets/quant_preset_grid.dart';
import 'package:its_mai_life/core/express/express_button.dart';
import 'package:its_mai_life/core/express/express_motion.dart';
import 'package:its_mai_life/core/express/express_surface.dart';
import 'package:its_mai_life/features/habits/widgets/express_form_kit.dart';
import 'package:its_mai_life/core/widgets/sheet_type.dart';
import 'package:its_mai_life/features/habits/widgets/minimal_form_fields.dart';
import 'package:its_mai_life/features/habits/widgets/minimal_pickers.dart';
import 'package:its_mai_life/features/habits/widgets/minimal_substeps.dart';
import 'package:its_mai_life/features/habits/widgets/avoid_stats.dart';
import 'package:its_mai_life/features/habits/widgets/reminder_editor_sheet.dart';
import 'package:its_mai_life/features/habits/widgets/reminder_sound_picker.dart';
import 'package:its_mai_life/features/habits/widgets/reminder_tile.dart';
import 'package:its_mai_life/features/settings/state/settings_controller.dart';
import 'package:its_mai_life/features/todos/state/todo_tags_controller.dart';
import 'package:its_mai_life/services/health_steps.dart';
import 'package:its_mai_life/services/notification_service.dart';
import 'package:its_mai_life/services/reminder_sounds.dart';

class HabitFormPage extends StatefulWidget {
  const HabitFormPage({super.key, this.habit, this.template});

  final Habit? habit;
  final Habit? template;

  bool get isEditing => habit != null;

  @override
  State<HabitFormPage> createState() => _HabitFormPageState();
}

class _HabitFormPageState extends State<HabitFormPage> with ShortcutHost {
  @override
  Map<AppShortcut, VoidCallback> get shortcuts => {
        AppShortcut.save: _save,
        AppShortcut.create: () {},
        AppShortcut.createFolder: () {},
        AppShortcut.find: () {},
      };

  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _unitLabel;
  late final TextEditingController _dailyCost;
  final _scroll = ScrollController();
  final _nameFocus = FocusNode();
  final _unitFocus = FocusNode();
  final _noDaysKey = GlobalKey();
  final _lookAnchor = GlobalKey();

  String _icon = HabitIcons.defaultIcon;
  String _category = '';
  Color _color = AppPalette.brand;
  HabitInterval _interval = HabitInterval.daily;
  int _frequency = 1;
  List<int> _scheduleWeekdays = const [1, 3, 5];
  int _scheduleEvery = 2;
  DateTime? _scheduleStart;
  DateTime? _avoidSince;
  bool _fromLastDone = false;
  bool _monthWeekday = false;
  ScheduleUnit _scheduleUnit = ScheduleUnit.days;
  String _cover = '';
  int _coverClarity = 100;
  late List<Reminder> _reminders;
  ReminderSound _sound = defaultReminderSound;

  HabitKind _kind = HabitKind.positive;
  QuantKind _quantKind = QuantKind.generic;
  double _quantTarget = 8;
  bool _noGoal = false;
  double _quantIncrement = 1;
  String _bookCover = '';
  double _bookPages = 0;
  bool _focusOnly = false;
  bool _tracking = false;
  bool _anyAmount = false;
  bool _atMost = false;
  double _minimumAmount = 0;
  double _holdAmount = 0;
  String _stackAfter = '';
  GoalPeriod _goalPeriod = GoalPeriod.day;
  bool _rolling = false;
  int _allowance = 0;
  HabitSection _section = HabitSection.auto;
  DayCardAsk _askIn = DayCardAsk.none;
  Unanswered _unanswered = Unanswered.missed;
  double _unansweredValue = 0;
  bool _healthSteps = false;
  String _todoLink = '';
  bool _keepReminding = false;
  bool _trackSpent = false;
  int _cleanGoal = 0;
  double _totalGoal = 0;
  bool _anySteps = false;
  int _stepsNeeded = 1;
  int _difficulty = 0;
  int _focusMinutes = 25;
  bool _pomodoro = false;
  int _breakMinutes = 5;
  int _startMinute = -1;
  int _durationMinutes = 0;
  List<(int, int)> _moreTimes = const [];
  late List<Substep> _substeps;
  late final String _opened;

  bool get _kindLocked => widget.isEditing;

  DateTime get _startShown =>
      (_scheduleStart ?? widget.habit?.createdAt ?? AppClock.today()).atMidnight;

  bool get _copying => widget.template != null;

  bool get _monthly =>
      _scheduleUnit == ScheduleUnit.months && !_fromLastDone;

  bool get _planning => context.watch<SettingsController>().planningEnabled;

  bool get _focusTimeHabit =>
      _kind == HabitKind.quantitative &&
      _quantKind == QuantKind.time &&
      context.watch<SettingsController>().focusEnabled;

  bool get _offersTracking =>
      _tracking || context.watch<SettingsController>().trackingOption;

  bool get _offersDifficulty =>
      _difficulty > 0 || context.watch<SettingsController>().difficultyOption;

  bool get _needsUnit =>
      _kind == HabitKind.quantitative &&
      _quantKind != QuantKind.time &&
      !_scale &&
      _unitLabel.text.trim().isEmpty;

  Future<void> _reveal(FocusNode node) async {
    if (node.context == null && _scroll.hasClients) {
      await _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    node.requestFocus();
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      _reveal(_nameFocus);
    } else if (_needsUnit) {
      _reveal(_unitFocus);
    } else if (_noDays) {
      final hint = _noDaysKey.currentContext;
      if (hint != null) {
        Scrollable.ensureVisible(
          hint,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
        );
      }
    } else {
      _submit();
    }
  }

  bool get _noDays =>
      _kind != HabitKind.negative &&
      _interval == HabitInterval.weekdays &&
      _scheduleWeekdays.isEmpty;

  @override
  void initState() {
    super.initState();
    final habit = widget.habit ?? widget.template;
    if (habit == null) _color = context.read<SettingsController>().accentColor;
    _name = TextEditingController(text: habit?.name ?? '');
    _name.selection = TextSelection.collapsed(offset: _name.text.length);
    _description = TextEditingController(text: habit?.description ?? '');
    _unitLabel = TextEditingController(text: habit?.unitLabel ?? '');
    _dailyCost = TextEditingController(
      text: (habit?.dailyCost ?? 0) > 0 ? formatAmount(habit!.dailyCost) : '',
    );
    if (habit != null) {
      _icon = habit.icon;
      _category = habit.category;
      _color = habit.color;
      _interval = habit.interval;
      _frequency = habit.targetFrequency;
      if (habit.scheduleWeekdays.isNotEmpty) {
        _scheduleWeekdays = List.of(habit.scheduleWeekdays);
      }
      _scheduleEvery = habit.scheduleEvery;
      _scheduleStart = habit.scheduleStart;
      if (widget.isEditing && habit.kind == HabitKind.negative) {
        _avoidSince = habit.createdAt.atMidnight;
      }
      _fromLastDone = habit.fromLastDone;
      _monthWeekday = habit.monthWeekday;
      if (_copying && habit.interval == HabitInterval.everyXDays) {
        _scheduleStart ??= habit.createdAt.atMidnight;
      }
      _scheduleUnit = habit.scheduleUnit;
      _cover = habit.coverPath;
      _coverClarity = habit.coverClarity;
      _reminders = List.of(habit.reminders);
      _sound = ReminderSound(habit.soundName, habit.soundUri);
      _kind = habit.kind;
      _quantKind = habit.quantKind;
      _noGoal = habit.kind == HabitKind.quantitative && habit.perDayTarget <= 0;
      _quantTarget = habit.kind == HabitKind.quantitative && !_noGoal ? habit.perDayTarget : 8;
      _quantIncrement = habit.incrementAmount;
      _bookCover = habit.bookCoverPath;
      _bookPages = habit.bookPages;
      _focusOnly = habit.focusOnly;
      _tracking = habit.tracking;
      _anyAmount = habit.anyAmount;
      _atMost = habit.atMost;
      _minimumAmount = habit.minimumAmount;
      _holdAmount = habit.holdAmount;
      _stackAfter = _copying ? '' : habit.stackAfter;
      _goalPeriod = habit.goalPeriod;
      _rolling = habit.rollingWindow;
      _allowance = habit.allowance;
      _section = habit.section;
      _askIn = habit.askIn;
      _unanswered = habit.unanswered;
      _unansweredValue = habit.unansweredValue;
      _healthSteps = habit.readsSteps;
      _todoLink = habit.todoLink;
      _keepReminding = habit.keepReminding;
      _trackSpent = habit.trackSpent;
      _cleanGoal = habit.cleanGoal;
      _totalGoal = habit.totalGoal;
      _anySteps = habit.anySteps;
      _stepsNeeded = habit.stepsNeeded;
      _difficulty = habit.difficulty;
      _focusMinutes = habit.focusMinutes;
      _pomodoro = habit.focusBreakMinutes > 0;
      if (_pomodoro) _breakMinutes = habit.focusBreakMinutes;
      _startMinute = habit.startMinute;
      _durationMinutes = habit.durationMinutes;
      _moreTimes = habit.moreTimes;
      _substeps = List.of(habit.substeps);
    } else {
      _reminders = [];
      _substeps = [];
    }
    _opened = _snapshot();
  }

  /// A new, blank habit can start from a template instead.
  List<Widget> _templateEntry() {
    if (widget.isEditing || widget.template != null) return const [];
    final l = context.l10n;
    return [
      HabitOptionRow(
        icon: LucideIcons.layoutTemplate,
        title: l.template_start,
        subtitle: l.template_start_sub,
        value: '',
        color: _color,
        onTap: () {
          Navigator.of(context).pop();
          AppNavigator.push(const TemplatesPage());
        },
      ),
      const SizedBox(height: 18),
    ];
  }

  bool get _periodGoal =>
      (_kind == HabitKind.negative || _kind == HabitKind.quantitative) &&
      !_scale &&
      _goalPeriod != GoalPeriod.day;

  /// "Daily goal", "Weekly limit" … for the amount field.
  String get _goalLabel {
    final l = context.l10n;
    return switch ((_atMost, _goalPeriod)) {
      (false, GoalPeriod.day) => l.quant_daily_goal,
      (false, GoalPeriod.week) => l.goal_label_week,
      (false, GoalPeriod.month) => l.goal_label_month,
      (true, GoalPeriod.day) => l.limit_label_day,
      (true, GoalPeriod.week) => l.limit_label_week,
      (true, GoalPeriod.month) => l.limit_label_month,
    };
  }

  Future<void> _pickOption(
    String title,
    List<String> options,
    int index,
    ValueChanged<int> onSelected,
  ) => showOptionSheet(
    context,
    title: title,
    options: options,
    index: index,
    onSelected: (i) => setState(() => onSelected(i)),
  );

  /// Next to the goal: per day, week or month, fixed or rolling window,
  /// and for quit habits how many slips the streak allows.
  List<Widget> _periodOptions() {
    final l = context.l10n;
    final negative = _kind == HabitKind.negative;
    if (!negative && (_kind != HabitKind.quantitative || _noGoal)) {
      return const [];
    }
    final periods = negative
        ? [l.quit_rule_day, l.quit_rule_week, l.quit_rule_month]
        : [l.goal_period_day, l.goal_period_week, l.goal_period_month];
    final periodic = _goalPeriod != GoalPeriod.day;
    final window = periodic
        ? (_goalPeriod == GoalPeriod.week
              ? [l.goal_window_fixed_week, l.goal_window_rolling_week]
              : [l.goal_window_fixed_month, l.goal_window_rolling_month])
        : const <String>[];
    return [
      const SizedBox(height: 10),
      HabitOptionRow(
        icon: negative ? LucideIcons.flame : LucideIcons.calendarRange,
        title: negative ? l.quit_rule : l.goal_period,
        subtitle: negative
            ? (periodic
                  ? l.quit_rule_sub_period(_allowance)
                  : l.quit_rule_sub_day)
            : periodic
            ? (_atMost ? l.goal_period_sub_limit : l.goal_period_sub_more)
            : l.goal_period_sub_day,
        value: periods[_goalPeriod.index],
        color: _color,
        onTap: () => _pickOption(
          negative ? l.quit_rule : l.goal_period,
          periods,
          _goalPeriod.index,
          (i) => _goalPeriod = GoalPeriod.values[i],
        ),
      ),
      if (negative && periodic) ...[
        const SizedBox(height: 10),
        HabitOptionRow(
          icon: LucideIcons.shieldAlert,
          title: l.goal_allowance,
          subtitle: l.goal_allowance_sub,
          value: l.goal_allowance_value(_allowance),
          color: _color,
          onTap: () async {
            final v = await showNumberKeypadDialog(
              context,
              title: l.goal_allowance,
              value: _allowance.toDouble(),
            );
            if (v != null && mounted) {
              setState(() => _allowance = v.round().clamp(0, 99));
            }
          },
        ),
      ],
      if (periodic) ...[
        const SizedBox(height: 10),
        HabitOptionRow(
          icon: LucideIcons.moveHorizontal,
          title: l.goal_window,
          subtitle: _rolling ? l.goal_window_sub_rolling : l.goal_window_sub_fixed,
          value: window[_rolling ? 1 : 0],
          color: _color,
          onTap: () => _pickOption(
            l.goal_window,
            window,
            _rolling ? 1 : 0,
            (i) => _rolling = i == 1,
          ),
        ),
      ],
    ];
  }

  /// Weekly/monthly "do it" habits: calendar periods or a rolling window
  /// (the streak then counts days while the last 7/30 days hold enough).
  List<Widget> _frequencyWindow() {
    if (_interval != HabitInterval.weekly &&
        _interval != HabitInterval.monthly) {
      return const [];
    }
    final l = context.l10n;
    final window = _interval == HabitInterval.weekly
        ? [l.goal_window_fixed_week, l.goal_window_rolling_week]
        : [l.goal_window_fixed_month, l.goal_window_rolling_month];
    return [
      const SizedBox(height: 10),
      HabitOptionRow(
        icon: LucideIcons.moveHorizontal,
        title: l.goal_window,
        subtitle: _rolling ? l.goal_window_sub_rolling : l.goal_window_sub_fixed,
        value: window[_rolling ? 1 : 0],
        color: _color,
        onTap: () => _pickOption(
          l.goal_window,
          window,
          _rolling ? 1 : 0,
          (i) => _rolling = i == 1,
        ),
      ),
    ];
  }

  /// A scale's target period (its goal is an average), where the habit sits
  /// on Today and how an unanswered day counts.
  List<Widget> _trackingOptions() {
    final l = context.l10n;
    final negative = _kind == HabitKind.negative;
    final amount = _kind == HabitKind.quantitative;
    final periods = [l.goal_period_day, l.goal_period_week, l.goal_period_month];
    final sections = [
      l.today_section_auto,
      l.today_section_daily,
      l.today_section_occasional,
    ];
    final unanswered = [
      l.unanswered_missed,
      l.unanswered_skipped,
      if (amount) l.unanswered_value,
    ];
    final periodic = (negative || amount) && _goalPeriod != GoalPeriod.day;
    final answer = _unanswered.index.clamp(0, unanswered.length - 1);
    Future<void> pick(
      String title,
      List<String> options,
      int index,
      ValueChanged<int> onSelected,
    ) => _pickOption(title, options, index, onSelected);

    Future<void> askValue() async {
      final v = await showNumberKeypadDialog(
        context,
        title: l.unanswered_value,
        value: _unansweredValue,
        decimals: true,
      );
      if (v != null && mounted) setState(() => _unansweredValue = v);
    }

    return [
      if (amount && _scale) ...[
        const SizedBox(height: 10),
        HabitOptionRow(
          icon: LucideIcons.calendarRange,
          title: l.goal_period,
          subtitle: _goalPeriod == GoalPeriod.day
              ? l.goal_period_sub_day
              : l.goal_period_sub_scale,
          value: periods[_goalPeriod.index],
          color: _color,
          onTap: () => pick(
            l.goal_period,
            periods,
            _goalPeriod.index,
            (i) => _goalPeriod = GoalPeriod.values[i],
          ),
        ),
      ],
      const SizedBox(height: 10),
      HabitOptionRow(
        icon: LucideIcons.layoutList,
        title: l.today_section,
        subtitle: l.today_section_sub,
        value: sections[_section.index],
        color: _color,
        onTap: () => pick(
          l.today_section,
          sections,
          _section.index,
          (i) => _section = HabitSection.values[i],
        ),
      ),
      if (!negative && !periodic) ...[
        const SizedBox(height: 10),
        HabitOptionRow(
          icon: LucideIcons.circleHelp,
          title: l.unanswered,
          subtitle: _unanswered == Unanswered.value && amount
              ? l.unanswered_value_is(formatAmount(_unansweredValue))
              : l.unanswered_sub,
          value: unanswered[answer],
          color: _color,
          onTap: () async {
            await pick(l.unanswered, unanswered, answer, (i) {
              _unanswered = Unanswered.values[i];
            });
            if (_unanswered == Unanswered.value && mounted) await askValue();
          },
        ),
      ],
    ];
  }

  /// "What's the goal?" plus the habit it is stacked on.
  Widget _goalCards() {
    final l = context.l10n;
    final others = [
      for (final h in context.read<HabitsController>().habits)
        if (h.id != widget.habit?.id && h.kind != HabitKind.negative) h,
    ];
    Habit? after;
    for (final h in others) {
      if (h.id == _stackAfter) after = h;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HabitGoalCards(
          kind: _kind,
          atMost: _atMost,
          locked: _kindLocked,
          color: _color,
          target: _quantTarget,
          minimum: _minimumAmount,
          unit: _quantUnit,
          noGoal: _noGoal || _scale,
          onChanged: (kind, most) => setState(() {
            _kind = kind;
            _atMost = most;
            if (most) _anyAmount = false;
          }),
        ),
        if (_kind != HabitKind.negative && others.isNotEmpty) ...[
          const SizedBox(height: 10),
          HabitOptionRow(
            icon: LucideIcons.link,
            title: l.stack_after,
            subtitle: after == null ? l.stack_after_sub : l.stack_after_hint(after.name),
            value: after?.name ?? l.stack_after_none,
            color: _color,
            onTap: () async {
              final picked = await showHabitPickerSheet(
                context,
                title: l.stack_after,
                none: l.stack_after_none,
                habits: others,
                selected: _stackAfter,
              );
              if (picked != null) setState(() => _stackAfter = picked);
            },
          ),
        ],
      ],
    );
  }

  /// Minimum on bad days and the long-press amount for amount habits.
  List<Widget> _amountExtras() {
    if (_kind != HabitKind.quantitative || _scale) return const [];
    final l = context.l10n;
    String amount(double v) =>
        _quantUnit.isEmpty ? formatAmount(v) : '${formatAmount(v)} $_quantUnit';
    Future<double?> ask(String title, double value) => showNumberKeypadDialog(
          context,
          title: title,
          value: value,
          unit: _quantUnit,
          decimals: true,
          clock: _quantKind == QuantKind.time,
          accent: _color,
        );
    final showMinimum = !_atMost && !_noGoal && !_anyAmount;
    return [
      const SizedBox(height: 10),
      if (showMinimum) ...[
        HabitOptionRow(
          icon: LucideIcons.batteryLow,
          title: l.minimum_amount,
          subtitle: l.minimum_amount_sub,
          value: _minimumAmount > 0 && _minimumAmount < _quantTarget
              ? amount(_minimumAmount)
              : l.off,
          color: _color,
          onTap: () async {
            final v = await ask(l.minimum_amount,
                _minimumAmount > 0 ? _minimumAmount : _quantTarget / 2);
            if (v != null) {
              setState(() => _minimumAmount = v >= _quantTarget ? 0 : v);
            }
          },
        ),
        const SizedBox(height: 8),
      ],
      HabitOptionRow(
        icon: LucideIcons.pointer,
        title: l.hold_amount,
        subtitle: _holdAmount > 0 ? null : l.hold_amount_sub,
        value: _holdAmount > 0 ? '+${amount(_holdAmount)}' : l.off,
        color: _color,
        onTap: () async {
          final v = await ask(l.hold_amount,
              _holdAmount > 0 ? _holdAmount : _quantIncrement * 5);
          if (v != null) setState(() => _holdAmount = v);
        },
      ),
    ];
  }

  String _snapshot() => jsonEncode([
        _goalPeriod.name,
        _rolling,
        _allowance,
        _section.name,
        _askIn.name,
        _unanswered.name,
        _unansweredValue,
        _name.text,
        _description.text,
        _unitLabel.text,
        _dailyCost.text,
        _icon,
        _category,
        _color.toARGB32(),
        _interval.name,
        _frequency,
        _scheduleWeekdays,
        _scheduleEvery,
        _scheduleStart?.toIso8601String(),
        _avoidSince?.toIso8601String(),
        _fromLastDone,
        _monthWeekday,
        _scheduleUnit.name,
        _cover,
        _coverClarity,
        [for (final reminder in _reminders) reminder.toMap()],
        _sound.uri,
        _kind.name,
        _quantKind.name,
        _quantTarget,
        _noGoal,
        _quantIncrement,
        _bookCover,
        _bookPages,
        _focusOnly,
        _tracking,
        _anyAmount,
        _atMost,
        _minimumAmount,
        _holdAmount,
        _stackAfter,
        _healthSteps,
        _todoLink,
        _keepReminding,
        _trackSpent,
        _cleanGoal,
        _totalGoal,
        _anySteps,
        _stepsNeeded,
        _difficulty,
        _focusMinutes,
        _pomodoro,
        _breakMinutes,
        _startMinute,
        _durationMinutes,
        [for (final (start, minutes) in _moreTimes) '$start-$minutes'],
        [for (final step in _substeps) step.toMap()],
      ]);

  Future<void> _close() async {
    if (_snapshot() != _opened) {
      final discard = await showAppConfirmDialog(
        context,
        title: context.l10n.discard_changes,
        message: context.l10n.discard_changes_body,
        confirmLabel: context.l10n.discard,
        cancelLabel: context.l10n.keep_editing,
        icon: LucideIcons.undo2,
      );
      if (discard != true || !mounted) return;
    }
    AppNavigator.pop();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _unitLabel.dispose();
    _dailyCost.dispose();
    _scroll.dispose();
    _nameFocus.dispose();
    _unitFocus.dispose();
    super.dispose();
  }

  void _pickUnit(ScheduleUnit unit) {
    setState(() {
      _scheduleUnit = unit;
      _scheduleEvery = _scheduleEvery.clamp(
        scheduleEveryMin(unit),
        scheduleEveryMax(unit),
      );
    });
  }

  bool _sheetOpen = false;

  bool get _remindersFollowHabit =>
      _kind != HabitKind.negative && _interval == HabitInterval.everyXDays;

  bool get _scale =>
      _kind == HabitKind.quantitative && _quantKind == QuantKind.scale;

  void _applyQuantPreset(QuantKind preset) {
    setState(() {
      if (_quantKind == QuantKind.scale && preset != QuantKind.scale) {
        _noGoal = false;
      }
      _quantKind = preset;
      _healthSteps = false;
      switch (preset) {
        case QuantKind.water:
          _unitLabel.text = context.l10n.quant_unit_ml;
          _quantTarget = 2000;
          _quantIncrement = 250;
          break;
        case QuantKind.reading:
          _unitLabel.text = context.l10n.quant_unit_pages;
          _quantTarget = 20;
          _quantIncrement = 1;
          break;
        case QuantKind.time:
          _unitLabel.text = context.l10n.unit_min_short;
          _quantTarget = 30;
          _quantIncrement = 5;
          break;
        case QuantKind.generic:
          break;
        case QuantKind.scale:
          _unitLabel.clear();
          _noGoal = true;
          _atMost = false;
          _anyAmount = false;
          _quantIncrement = 1;
          break;
      }
    });
  }

  void _pickSteps() {
    setState(() {
      _quantKind = QuantKind.generic;
      _healthSteps = true;
      _unitLabel.text = context.l10n.health_unit_steps;
      _quantTarget = 10000;
      _quantIncrement = 1000;
    });
  }

  Future<void> _submit() async {
    final controller = context.read<HabitsController>();
    final name = _name.text.trim();
    final description = _description.text.trim();
    final quantitative = _kind == HabitKind.quantitative;
    final negative = _kind == HabitKind.negative;
    final dailyCost = negative
        ? double.tryParse(_dailyCost.text.trim().replaceAll(',', '.')) ?? 0
        : 0.0;
    // A weekly or monthly goal replaces the schedule: every day counts.
    final interval =
        negative || _periodGoal ? HabitInterval.daily : _interval;
    final frequency = negative || _periodGoal ? 1 : _frequency;
    final fromLastDone =
        interval == HabitInterval.everyXDays && _fromLastDone;
    final monthWeekday = interval == HabitInterval.everyXDays &&
        _scheduleUnit == ScheduleUnit.months &&
        !fromLastDone &&
        _monthWeekday;
    final focusOnly = (_kind == HabitKind.positive ||
            quantitative && _quantKind == QuantKind.time) &&
        _focusOnly;
    final healthSteps =
        quantitative && _quantKind == QuantKind.generic && _healthSteps;
    final substeps = _kind == HabitKind.positive && !focusOnly
        ? _substeps.where((s) => s.title.trim().isNotEmpty).toList()
        : <Substep>[];

    if (widget.isEditing) {
      await controller.update(
        widget.habit!.copyWith(
          name: name,
          kind: _kind,
          icon: _icon,
          category: _category,
          description: description,
          color: _color,
          interval: interval,
          targetFrequency: frequency,
          scheduleWeekdays: negative ? const [] : _scheduleWeekdays,
          scheduleEvery: negative ? 2 : _scheduleEvery,
          scheduleUnit: negative ? ScheduleUnit.days : _scheduleUnit,
          scheduleStart: _scheduleStart,
          clearScheduleStart: _scheduleStart == null,
          fromLastDone: fromLastDone,
          monthWeekday: monthWeekday,
          reminders: _reminders,
          soundUri: _sound.uri,
          soundName: _sound.title,
          coverPath: _cover,
          coverClarity: _coverClarity,
          dailyCost: dailyCost,
          trackSpent: negative && _trackSpent,
          cleanGoal: negative ? _cleanGoal : 0,
          totalGoal: negative ? 0 : _totalGoal,
          perDayTarget: quantitative ? (_noGoal ? 0 : _quantTarget) : widget.habit!.perDayTarget,
          unitLabel: quantitative ? _quantUnit : widget.habit!.unitLabel,
          incrementAmount:
              quantitative ? _quantIncrement : widget.habit!.incrementAmount,
          quantKind: quantitative ? _quantKind : widget.habit!.quantKind,
          bookCoverPath: quantitative ? _bookCover : widget.habit!.bookCoverPath,
          bookPages: _readsBook ? _bookPages : 0,
          focusOnly: focusOnly,
          tracking: _tracking || _scale,
          healthSteps: healthSteps,
          todoLink: _linksTodos ? _todoLink : '',
          keepReminding: _keepsReminding && _keepReminding,
          anyAmount: quantitative && _anyAmount && !_atMost,
          atMost: quantitative && _atMost,
          minimumAmount: quantitative && !_atMost && !_noGoal ? _minimumAmount : 0,
          holdAmount: quantitative ? _holdAmount : 0,
          stackAfter: negative ? '' : _stackAfter,
          goalPeriod: negative || quantitative ? _goalPeriod : GoalPeriod.day,
          rollingWindow: _rolling,
          allowance: negative ? _allowance : 0,
          section: _section,
          askIn: _askIn,
          unanswered: negative ? Unanswered.missed : _unanswered,
          unansweredValue: _unansweredValue,
          anySteps: substeps.isNotEmpty && _anySteps,
          stepsNeeded: _stepsNeeded.clamp(1, substeps.isEmpty ? 1 : substeps.length),
          difficulty: _difficulty,
          focusMinutes: _focusMinutes,
          focusBreakMinutes: _pomodoro ? _breakMinutes : 0,
          startMinute: negative ? -1 : _startMinute,
          durationMinutes: negative ? 0 : _durationMinutes,
          moreTimes: negative || _startMinute < 0 ? const [] : _moreTimes,
          substeps: substeps,
          createdAt: negative &&
                  _avoidSince != null &&
                  _avoidSince != widget.habit!.createdAt.atMidnight
              ? _avoidSince
              : null,
        ).rememberGoal(widget.habit!).keepBook(widget.habit!),
      );
    } else {
      final template = widget.template;
      final cover = template != null && _cover == template.coverPath
          ? await CoverStorage.clone(_cover)
          : _cover;
      final bookCover = template != null && _bookCover == template.bookCoverPath
          ? await CoverStorage.clone(_bookCover)
          : _bookCover;
      await controller.create(
        name: name,
        icon: _icon,
        category: _category,
        description: description,
        color: _color.toARGB32(),
        interval: interval,
        targetFrequency: frequency,
        scheduleWeekdays: negative ? const [] : _scheduleWeekdays,
        scheduleEvery: negative ? 2 : _scheduleEvery,
        scheduleUnit: negative ? ScheduleUnit.days : _scheduleUnit,
        scheduleStart: _scheduleStart,
        fromLastDone: fromLastDone,
        monthWeekday: monthWeekday,
        reminders: _reminders,
        soundUri: _sound.uri,
        soundName: _sound.title,
        coverPath: cover,
        coverClarity: _coverClarity,
        kind: _kind,
        dailyCost: dailyCost,
        trackSpent: negative && _trackSpent,
        cleanGoal: negative ? _cleanGoal : 0,
        totalGoal: negative ? 0 : _totalGoal,
        perDayTarget: quantitative ? (_noGoal ? 0 : _quantTarget) : 1,
        unitLabel: quantitative ? _quantUnit : '',
        incrementAmount: quantitative ? _quantIncrement : 1,
        quantKind: quantitative ? _quantKind : QuantKind.generic,
        bookCoverPath: quantitative ? bookCover : '',
        bookPages: _readsBook ? _bookPages : 0,
        focusOnly: focusOnly,
        tracking: _tracking || _scale,
        healthSteps: healthSteps,
        todoLink: _linksTodos ? _todoLink : '',
        keepReminding: _keepsReminding && _keepReminding,
        anyAmount: quantitative && _anyAmount && !_atMost,
        atMost: quantitative && _atMost,
        minimumAmount: quantitative && !_atMost && !_noGoal ? _minimumAmount : 0,
        holdAmount: quantitative ? _holdAmount : 0,
        stackAfter: negative ? '' : _stackAfter,
        special: template?.special ?? '',
        goalPeriod: negative || quantitative ? _goalPeriod : GoalPeriod.day,
        rollingWindow: _rolling,
        allowance: negative ? _allowance : 0,
        section: _section,
        askIn: _askIn,
        unanswered: negative ? Unanswered.missed : _unanswered,
        unansweredValue: _unansweredValue,
        anySteps: substeps.isNotEmpty && _anySteps,
        stepsNeeded: _stepsNeeded.clamp(1, substeps.isEmpty ? 1 : substeps.length),
        difficulty: _difficulty,
        focusMinutes: _focusMinutes,
        focusBreakMinutes: _pomodoro ? _breakMinutes : 0,
        startMinute: negative ? -1 : _startMinute,
        durationMinutes: negative ? 0 : _durationMinutes,
        moreTimes: negative || _startMinute < 0 ? const [] : _moreTimes,
        substeps: substeps,
        restDays: template?.restDays ?? const [],
        createdAt: negative ? _avoidSince : null,
      );
    }
    if (healthSteps) unawaited(HealthSteps.sync(controller));
    AppNavigator.pop();
  }

  Future<void> _pickCover() async {
    final dest = await CoverStorage.pick();
    if (dest != null && mounted) setState(() => _cover = dest);
  }

  Future<void> _pickBookCover() async {
    final dest = await CoverStorage.pick();
    if (dest != null && mounted) setState(() => _bookCover = dest);
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.archive_habit,
      message: context.l10n.archive_habit_body(widget.habit!.name),
      confirmLabel: context.l10n.archive,
      icon: LucideIcons.archive,
      extraLabel: context.l10n.delete_forever,
      onExtra: () async {
        if (await deleteHabitForever(context, widget.habit!) && mounted) {
          AppNavigator.pop(true);
        }
      },
    );
    if (confirmed == true && mounted) {
      await context.read<HabitsController>().archive(widget.habit!.id);
      AppNavigator.pop(true);
    }
  }

  Future<void> _addReminder() async {
    final granted = await NotificationService().requestPermissions();
    if (!granted) {
      if (mounted) AppSnackbar.error(context, context.l10n.permission_required);
      return;
    }
    if (!mounted) return;
    final reminder = await _reminderSheet(null);
    if (reminder != null) setState(() => _reminders.add(reminder));
  }

  Future<Reminder?> _reminderSheet(Reminder? initial) async {
    setState(() => _sheetOpen = true);
    try {
      return await showModalBottomSheet<Reminder>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => ReminderEditorSheet(
          initial: initial,
          followsHabit: _remindersFollowHabit,
          canFollowMisses:
              Habit.missFollowable(_kind, _interval, tracking: _tracking),
        ),
      );
    } finally {
      if (mounted) setState(() => _sheetOpen = false);
    }
  }

  Future<void> _editReminder(Reminder reminder) async {
    final updated = await _reminderSheet(reminder);
    if (updated == null) return;
    setState(() {
      final index = _reminders.indexWhere((r) => r.id == reminder.id);
      if (index == -1) {
        _reminders.add(updated);
      } else {
        _reminders[index] = updated;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = context.watch<SettingsController>();
    final form = GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      excludeFromSemantics: true,
      child: style.isMinimalStyle
          ? _buildMinimal(context)
          : style.isExpressStyle
              ? _buildExpress(context)
              : _buildClassic(context),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: form,
    );
  }

  void _revealLook() {
    final target = _lookAnchor.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: Express.normal,
      curve: Express.emphasized,
      alignment: 0.1,
    );
  }

  /// Ask about the habit in the pinned "Start my day" or "End my day" card.
  List<Widget> _askRow({bool compact = false}) {
    final l = context.l10n;
    final options = [l.ask_in_none, l.ask_in_start, l.ask_in_end];
    return [
      SizedBox(height: compact ? 7 : 10),
      HabitOptionRow(
        icon: LucideIcons.sunrise,
        title: l.ask_in,
        subtitle: l.ask_in_sub,
        value: options[_askIn.index],
        color: _color,
        onTap: () => _pickOption(
          l.ask_in,
          options,
          _askIn.index,
          (i) => _askIn = DayCardAsk.values[i],
        ),
      ),
    ];
  }

  List<Widget> _soundRow({bool compact = false}) => [
        if (ReminderSounds.supported && _reminders.isNotEmpty) ...[
          SizedBox(height: compact ? 7 : 8),
          ReminderSoundRow(
            name: _sound.title,
            compact: compact,
            onTap: () => pickReminderSound(
              context,
              uri: _sound.uri,
              onChanged: (sound) => setState(() => _sound = sound),
            ),
          ),
        ],
      ];

  bool get _keepsReminding =>
      _kind != HabitKind.negative &&
      _reminders.isNotEmpty &&
      context.read<SettingsController>().quietWhenDone;

  List<Widget> _keepRow({bool compact = false}) => [
        if (_keepsReminding) ...[
          SizedBox(height: compact ? 7 : 8),
          HabitFlagToggle(
            icon: LucideIcons.bellRing,
            title: context.l10n.keep_reminding,
            hint: context.l10n.keep_reminding_sub,
            value: _keepReminding,
            color: _color,
            compact: compact,
            onChanged: (v) => setState(() => _keepReminding = v),
          ),
        ],
      ];

  Widget _buildExpress(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        leadingWidth: 68,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Center(child: ExpressIconButton(
            icon: LucideIcons.x,
            tooltip: context.l10n.cancel,
            onPressed: _close,
          )),
        ),
        actions: [
          if (widget.isEditing)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: ExpressIconButton(
                icon: LucideIcons.archive,
                tint: context.tokens.danger,
                background: context.tokens.danger.withValues(alpha: 0.14),
                onPressed: _confirmDelete,
              )),
            ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _sheetOpen
          ? null
          : ExpressSaveBar(
              label: context.l10n.save,
              onPressed: _save,
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: TopFade(controller: _scroll, child: ListView(
            controller: _scroll,
            padding: context.pagePadding(18, 8, 18, 140),
            children: _expressFields(context),
          )),
        ),
      ),
    );
  }

  List<Widget> _expressFields(BuildContext context) {
    final title =
        widget.isEditing ? context.l10n.edit_habit : context.l10n.new_habit;

    return [
      ExpressHeadline(title: title),
      const SizedBox(height: 20),
      ..._templateEntry(),
      ExpressFormHero(
        icon: _icon,
        color: _color,
        cover: _cover,
        clarity: _coverClarity,
        controller: _name,
        focusNode: _nameFocus,
        autofocus: _copying,
        onChanged: () => setState(() {}),
        onShuffleIcon: _revealLook,
      ),
      const SizedBox(height: 26),
      SectionLabel(context.l10n.description),
      AppTextField(
        hint: context.l10n.description_hint,
        controller: _description,
      ),
      const SizedBox(height: 26),
      SectionLabel(context.l10n.habit_kind),
      _goalCards(),
      ..._trackingOptions(),
      if (_kindLocked) ...[
        const SizedBox(height: 10),
        NegativeHint(color: _color),
      ],
      if (_kind == HabitKind.quantitative) ...[
        const SizedBox(height: 12),
        QuantitativeFields(
          quantKind: _quantKind,
          unitController: _unitLabel,
          unitFocus: _unitFocus,
          target: _quantTarget,
          increment: _quantIncrement,
          steps: _healthSteps,
          color: _color,
          onPresetSelected: _applyQuantPreset,
          onSteps: _pickSteps,
          onUnitChanged: () => setState(() {}),
          onTargetChanged: (v) => setState(() => _quantTarget = v),
          onIncrementChanged: (v) => setState(() => _quantIncrement = v),
          showGoal: !_noGoal,
          goalLabel: _goalLabel,
          step: _quantStep,
        ),
        ..._periodOptions(),
        const SizedBox(height: 12),
        if (!_scale) FlagGroup(children: [
        NoGoalToggle(
          value: _noGoal,
          color: _color,
          onChanged: (v) => setState(() => _noGoal = v),
        ),
        if (!_noGoal && !_atMost) AnyAmountToggle(
          value: _anyAmount,
          color: _color,
          onChanged: (v) => setState(() => _anyAmount = v),
        ),
        ]),
        ..._amountExtras(),
        if (_quantKind == QuantKind.reading) ...[
          const SizedBox(height: 20),
          SectionLabel(context.l10n.book_cover),
          CoverPicker(
            path: _bookCover,
            color: _color,
            onPick: _pickBookCover,
            onRemove: () => setState(() => _bookCover = ''),
          ),
          const SizedBox(height: 12),
          _bookPagesField(),
        ],
      ],
      if (_kind == HabitKind.negative) ...[
        const SizedBox(height: 12),
        _avoidSinceRow(),
        ..._periodOptions(),
        const SizedBox(height: 12),
        if (_goalPeriod == GoalPeriod.day) AvoidExtras(
          trackSpent: _trackSpent,
          cleanGoal: _cleanGoal,
          color: _color,
          onTrackSpent: (v) => setState(() => _trackSpent = v),
          onCleanGoal: (v) => setState(() => _cleanGoal = v),
        ),
      ],
      if (_kind != HabitKind.negative && !_scale) ...[
        const SizedBox(height: 12),
        FlagGroup(children: [
        _totalGoalField(),
        if (_kind == HabitKind.positive) FocusOnlyToggle(
          value: _focusOnly,
          color: _color,
          onChanged: (v) => setState(() => _focusOnly = v),
        ),
        if (_showsTodoLink) _todoLinkField(),
        ]),
      ],
      if (_kind == HabitKind.positive) ...[
        if (_focusOnly) ...[
          const SizedBox(height: 20),
          SectionLabel(context.l10n.focus_duration),
          FocusDurationChips(
            minutes: _focusMinutes,
            onChanged: (v) => setState(() => _focusMinutes = v),
          ),
          if (_focusMinutes > 0) ...[
            const SizedBox(height: 12),
            FocusPomodoroCard(
              enabled: _pomodoro,
              breakMinutes: _breakMinutes,
              onToggle: (v) => setState(() => _pomodoro = v),
              onBreakChanged: (v) => setState(() => _breakMinutes = v),
            ),
          ],
        ],
      ],
      if (_focusTimeHabit) ...[
        const SizedBox(height: 20),
        ..._focusTimerFields(),
      ],
      if (_kind != HabitKind.negative && !_periodGoal) ...[
        const SizedBox(height: 26),
        SectionLabel(context.l10n.streak_rule),
        IntervalSelector(
          interval: _interval,
          frequency: _frequency,
          weekdays: _scheduleWeekdays,
          every: _scheduleEvery,
          unit: _scheduleUnit,
          onIntervalChanged: (interval) => setState(() {
            _interval = interval;
            _frequency = switch (interval) {
              HabitInterval.weekly => 3,
              HabitInterval.monthly => 10,
              _ => 1,
            };
          }),
          onFrequencyChanged: (value) => setState(() => _frequency = value),
          onWeekdaysChanged: (days) => setState(() => _scheduleWeekdays = days),
          onEveryChanged: (v) => setState(() => _scheduleEvery = v),
          onUnitChanged: _pickUnit,
          start: _startShown,
          onStartChanged: (day) => setState(() => _scheduleStart = day),
        ),
        ..._frequencyWindow(),
        if (_interval == HabitInterval.everyXDays) ...[
          const SizedBox(height: 8),
          FlagGroup(children: [
          FromLastDoneToggle(
            value: _fromLastDone,
            color: _color,
            onChanged: (v) => setState(() => _fromLastDone = v),
          ),
          if (_monthly) MonthWeekdayToggle(
              value: _monthWeekday,
              start: _startShown,
              color: _color,
              onChanged: (v) => setState(() => _monthWeekday = v),
            ),
          ]),
        ],
        if (_noDays) _NoDaysHint(key: _noDaysKey),
      ],
      if (_kind != HabitKind.negative && _planning) ...[
        const SizedBox(height: 26),
        SectionLabel(context.l10n.habit_time),
        HabitTimeFields(
          startMinute: _startMinute,
          durationMinutes: _durationMinutes,
          color: _color,
          onChanged: (start, duration) => setState(() {
            _startMinute = start;
            _durationMinutes = duration;
          }),
          more: _moreTimes,
          onMore: (times) => setState(() => _moreTimes = times),
        ),
      ],
      const SizedBox(height: 26),
      SectionLabel(context.l10n.reminders),
      for (final reminder in _reminders)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ReminderTile(
            reminder: reminder,
            followsHabit: _remindersFollowHabit,
            onEdit: () => _editReminder(reminder),
            onDelete: () => setState(() => _reminders.remove(reminder)),
          ),
        ),
      AddReminderButton(onTap: _addReminder),
      ..._askRow(),
      ..._soundRow(),
      ..._keepRow(),
      if (_kind == HabitKind.positive && !_focusOnly) ...[
        const SizedBox(height: 26),
        SectionLabel(context.l10n.checklist),
        SubstepsEditor(
          substeps: _substeps,
          color: _color,
          onChanged: (list) => setState(() => _substeps = list),
        ),
        const SizedBox(height: 12),
        AnyStepsToggle(
          value: _anySteps,
          color: _color,
          onChanged: (v) => setState(() => _anySteps = v),
          needed: _stepsNeeded,
          total: _substeps.length,
          onNeeded: (n) => setState(() => _stepsNeeded = n),
        ),
      ],
      if (_offersTracking || _offersDifficulty) ...[
        const SizedBox(height: 12),
        FlagGroup(children: [
        if (_offersTracking && !_scale) TrackingToggle(
          value: _tracking,
          color: _color,
          onChanged: (v) => setState(() => _tracking = v),
        ),
        if (_offersDifficulty) DifficultyPicker(
          value: _difficulty,
          color: _color,
          onChanged: (v) => setState(() => _difficulty = v),
        ),
        ]),
      ],
      const SizedBox(height: 26),
      SectionLabel(context.l10n.category),
      CategoryPicker(
        selected: _category,
        onSelected: (c) => setState(() => _category = c),
      ),
      const SizedBox(height: 26),
      SectionLabel(context.l10n.icon, key: _lookAnchor),
      IconPicker(
        selected: _icon,
        color: _color.shownIn(context),
        onSelected: (icon) => setState(() => _icon = icon),
      ),
      const SizedBox(height: 26),
      SectionLabel(context.l10n.color),
      ExpressCard(
        padding: const EdgeInsets.all(16),
        child: ColorPicker(
          selected: _color,
          onSelected: (c) => setState(() => _color = c),
        ),
      ),
      const SizedBox(height: 26),
      SectionLabel(context.l10n.cover_image),
      CoverPicker(
        path: _cover,
        color: _color,
        clarity: _coverClarity,
        onPick: _pickCover,
        onRemove: () => setState(() => _cover = ''),
      ),
      if (_cover.isNotEmpty)
        CoverClarity(
          value: _coverClarity,
          color: _color,
          onChanged: (value) => setState(() => _coverClarity = value),
        ),
    ];
  }

  Widget _buildMinimal(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        leading: IconButton(
          icon: const Icon(LucideIcons.x),
          onPressed: _close,
        ),
        actions: [
          if (widget.isEditing)
            IconButton(
              icon: Icon(LucideIcons.archive, color: context.tokens.danger),
              onPressed: _confirmDelete,
            ),
          TextButton(
            onPressed: _save,
            child: Text(
              context.l10n.save,
              style: sheetActionStyle(context, size: 16),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: TopFade(controller: _scroll, child: ListView(
        controller: _scroll,
        padding: context.pagePadding(20, 0, 20, 32),
        children: [
          MinimalTitle(
            title: widget.isEditing
                ? context.l10n.edit_habit
                : context.l10n.new_habit,
          ),
          ..._minimalFields(context),
        ],
      )),
    );
  }

  List<Widget> _minimalFields(BuildContext context) {
    return [
      ..._templateEntry(),
      CompactPreview(icon: _icon, color: _color, name: _name.text.trim()),
      const SizedBox(height: 18),
      SectionLabel(context.l10n.name),
      AppTextField(
        hint: context.l10n.name_hint,
        controller: _name,
        focusNode: _nameFocus,
        autofocus: _copying,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      SectionLabel(context.l10n.description),
      AppTextField(
        hint: context.l10n.description_hint,
        controller: _description,
      ),
      const SizedBox(height: 16),
      SectionLabel(context.l10n.habit_kind),
      _goalCards(),
      ..._trackingOptions(),
      if (_kindLocked) ...[
        const SizedBox(height: 8),
        FlagGroup(children: [
          CompactNote(text: context.l10n.kind_locked_hint, color: _color),
        ]),
      ],
      if (_kind == HabitKind.quantitative) ...[
        const SizedBox(height: 10),
        CompactCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QuantPresetGrid(
                quantKind: _quantKind,
                steps: _healthSteps,
                color: _color,
                plain: true,
                onSelected: _applyQuantPreset,
                onSteps: _pickSteps,
              ),
              if (_quantKind != QuantKind.time && !_scale) ...[
                const SizedBox(height: 14),
                AppTextField(
                  hint: context.l10n.quant_unit_hint,
                  controller: _unitLabel,
                  focusNode: _unitFocus,
                  onChanged: (_) => setState(() {}),
                ),
              ],
              if (!_noGoal) const SizedBox(height: 10),
              if (!_noGoal && !_scale) CompactStepperRow(
                label: _goalLabel,
                value: _quantTarget,
                unit: _quantUnit,
                step: _quantStep,
                min: 0.01,
                editable: true,
                decimals: true,
                clock: _quantKind == QuantKind.time,
                onChanged: (v) => setState(() => _quantTarget = v),
              ),
              if (!_scale) const SizedBox(height: 8),
              if (!_scale) CompactStepperRow(
                label: context.l10n.quant_tap_amount,
                value: _quantIncrement,
                unit: _quantUnit,
                step: _quantStep,
                min: 0.01,
                editable: true,
                decimals: true,
                clock: _quantKind == QuantKind.time,
                onChanged: (v) => setState(() => _quantIncrement = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (!_scale) FlagGroup(children: [
        NoGoalToggle(
          value: _noGoal,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _noGoal = v),
        ),
        if (!_noGoal && !_atMost) AnyAmountToggle(
          value: _anyAmount,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _anyAmount = v),
        ),
        ]),
        ..._periodOptions(),
        ..._amountExtras(),
        if (_quantKind == QuantKind.reading) ...[
          const SizedBox(height: 16),
          SectionLabel(context.l10n.book_cover),
          CompactCover(
            path: _bookCover,
            onPick: _pickBookCover,
            onRemove: () => setState(() => _bookCover = ''),
          ),
          const SizedBox(height: 10),
          _bookPagesField(compact: true),
        ],
      ],
      if (_kind == HabitKind.negative) ...[
        const SizedBox(height: 10),
        NegativeHint(color: _color),
        const SizedBox(height: 10),
        _avoidSinceRow(),
        ..._periodOptions(),
        const SizedBox(height: 10),
        if (_goalPeriod == GoalPeriod.day) AvoidExtras(
          trackSpent: _trackSpent,
          cleanGoal: _cleanGoal,
          color: _color,
          compact: true,
          onTrackSpent: (v) => setState(() => _trackSpent = v),
          onCleanGoal: (v) => setState(() => _cleanGoal = v),
        ),
      ],
      if (_kind != HabitKind.negative && !_scale) ...[
        const SizedBox(height: 10),
        FlagGroup(children: [
        _totalGoalField(compact: true),
        if (_kind == HabitKind.positive) FocusOnlyToggle(
          value: _focusOnly,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _focusOnly = v),
        ),
        if (_showsTodoLink) _todoLinkField(compact: true),
        ]),
      ],
      if (_kind == HabitKind.positive) ...[
        if (_focusOnly) ...[
          const SizedBox(height: 16),
          SectionLabel(context.l10n.focus_duration),
          FocusDurationChips(
            minutes: _focusMinutes,
            onChanged: (v) => setState(() => _focusMinutes = v),
          ),
          if (_focusMinutes > 0) ...[
            const SizedBox(height: 12),
            FocusPomodoroCard(
              enabled: _pomodoro,
              breakMinutes: _breakMinutes,
              onToggle: (v) => setState(() => _pomodoro = v),
              onBreakChanged: (v) => setState(() => _breakMinutes = v),
            ),
          ],
        ],
      ],
      if (_focusTimeHabit) ...[
        const SizedBox(height: 16),
        ..._focusTimerFields(),
      ],
      if (_kind != HabitKind.negative && !_periodGoal) ...[
        const SizedBox(height: 16),
        SectionLabel(context.l10n.streak_rule),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final option in HabitInterval.values)
              CompactPill(
                label: _intervalLabel(context, option),
                selected: option == _interval,
                onTap: () => setState(() {
                  _interval = option;
                  _frequency = switch (option) {
                    HabitInterval.weekly => 3,
                    HabitInterval.monthly => 10,
                    _ => 1,
                  };
                }),
              ),
          ],
        ),
        if (_interval == HabitInterval.weekly ||
            _interval == HabitInterval.monthly) ...[
          const SizedBox(height: 10),
          CompactStepperRow(
            label: _interval == HabitInterval.weekly
                ? context.l10n.times_per_week('$_frequency')
                : context.l10n.times_per_month('$_frequency'),
            value: _frequency.toDouble(),
            min: 1,
            max: _interval == HabitInterval.weekly ? 6 : 25,
            onChanged: (v) => setState(() => _frequency = v.round()),
          ),
          if (_interval == HabitInterval.monthly) const MonthFixedDayHint(),
          ..._frequencyWindow(),
        ] else if (_interval == HabitInterval.everyXDays) ...[
          const SizedBox(height: 10),
          ScheduleUnitRow(selected: _scheduleUnit, onChanged: _pickUnit),
          const SizedBox(height: 8),
          CompactStepperRow(
            label: scheduleEveryLabel(context, _scheduleEvery, _scheduleUnit),
            value: _scheduleEvery.toDouble(),
            min: scheduleEveryMin(_scheduleUnit).toDouble(),
            max: scheduleEveryMax(_scheduleUnit).toDouble(),
            onChanged: (v) => setState(() => _scheduleEvery = v.round()),
          ),
          const SizedBox(height: 8),
          ScheduleStartRow(
            start: _startShown,
            onChanged: (day) => setState(() => _scheduleStart = day),
          ),
          const SizedBox(height: 8),
          FlagGroup(children: [
          FromLastDoneToggle(
            value: _fromLastDone,
            color: _color,
            compact: true,
            onChanged: (v) => setState(() => _fromLastDone = v),
          ),
          if (_monthly) MonthWeekdayToggle(
              value: _monthWeekday,
              start: _startShown,
              color: _color,
              compact: true,
              onChanged: (v) => setState(() => _monthWeekday = v),
            ),
          ]),
        ] else if (_interval == HabitInterval.weekdays) ...[
          const SizedBox(height: 12),
          CompactWeekdays(
            selected: _scheduleWeekdays,
            onChanged: (days) => setState(() => _scheduleWeekdays = days),
          ),
          if (_noDays) _NoDaysHint(key: _noDaysKey),
        ],
      ],
      if (_kind != HabitKind.negative && _planning) ...[
        const SizedBox(height: 16),
        SectionLabel(context.l10n.habit_time),
        HabitTimeFields(
          startMinute: _startMinute,
          durationMinutes: _durationMinutes,
          color: _color,
          compact: true,
          onChanged: (start, duration) => setState(() {
            _startMinute = start;
            _durationMinutes = duration;
          }),
          more: _moreTimes,
          onMore: (times) => setState(() => _moreTimes = times),
        ),
      ],
      const SizedBox(height: 16),
      SectionLabel(context.l10n.reminders),
      for (final reminder in _reminders)
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: CompactReminderRow(
            reminder: reminder,
            followsHabit: _remindersFollowHabit,
            onEdit: () => _editReminder(reminder),
            onDelete: () => setState(() => _reminders.remove(reminder)),
          ),
        ),
      CompactAddButton(label: context.l10n.add_reminder, onTap: _addReminder),
      ..._askRow(compact: true),
      ..._soundRow(compact: true),
      ..._keepRow(compact: true),
      if (_kind == HabitKind.positive && !_focusOnly) ...[
        const SizedBox(height: 16),
        SectionLabel(context.l10n.checklist),
        CompactSubstepsEditor(
          substeps: _substeps,
          color: _color,
          onChanged: (list) => setState(() => _substeps = list),
        ),
        const SizedBox(height: 16),
        AnyStepsToggle(
          value: _anySteps,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _anySteps = v),
          needed: _stepsNeeded,
          total: _substeps.length,
          onNeeded: (n) => setState(() => _stepsNeeded = n),
        ),
      ],
      if (_offersTracking || _offersDifficulty) ...[
        const SizedBox(height: 16),
        FlagGroup(children: [
        if (_offersTracking && !_scale) TrackingToggle(
          value: _tracking,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _tracking = v),
        ),
        if (_offersDifficulty) DifficultyPicker(
          value: _difficulty,
          color: _color,
          compact: true,
          onChanged: (v) => setState(() => _difficulty = v),
        ),
        ]),
      ],
      const SizedBox(height: 16),
      SectionLabel(context.l10n.category),
      CompactCategoryPicker(
        selected: _category,
        onSelected: (c) => setState(() => _category = c),
      ),
      const SizedBox(height: 16),
      SectionLabel(context.l10n.icon),
      CompactIconPicker(
        selected: _icon,
        color: _color.shownIn(context),
        onSelected: (icon) => setState(() => _icon = icon),
      ),
      const SizedBox(height: 16),
      SectionLabel(context.l10n.color),
      CompactColorPicker(
        selected: _color,
        onSelected: (c) => setState(() => _color = c),
      ),
      const SizedBox(height: 16),
      SectionLabel(context.l10n.cover_image),
      CompactCover(
        path: _cover,
        clarity: _coverClarity,
        onPick: _pickCover,
        onRemove: () => setState(() => _cover = ''),
      ),
      if (_cover.isNotEmpty)
        CoverClarity(
          value: _coverClarity,
          color: _color,
          onChanged: (value) => setState(() => _coverClarity = value),
        ),
    ];
  }

  List<Widget> _focusTimerFields() => [
    SectionLabel(context.l10n.focus),
    FocusOnlyToggle(
      value: _focusOnly,
      color: _color,
      onChanged: (v) => setState(() => _focusOnly = v),
    ),
    const SizedBox(height: 12),
    FocusDurationChips(
      minutes: _focusMinutes,
      onChanged: (v) => setState(() => _focusMinutes = v),
    ),
    if (_focusMinutes > 0) ...[
      const SizedBox(height: 12),
      FocusPomodoroCard(
        enabled: _pomodoro,
        breakMinutes: _breakMinutes,
        onToggle: (v) => setState(() => _pomodoro = v),
        onBreakChanged: (v) => setState(() => _breakMinutes = v),
      ),
    ],
    const SizedBox(height: 8),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        context.l10n.focus_time_habit_hint,
        style: sheetBodyStyle(context, size: 12.5, color: context.tokens.muted),
      ),
    ),
  ];

  Widget _avoidSinceRow() => ScheduleStartRow(
        start: _avoidSince ?? AppClock.today(),
        since: true,
        onChanged: (day) => setState(() => _avoidSince = day),
      );

  bool get _linksTodos =>
      !_tracking &&
      switch (_kind) {
        HabitKind.positive => !_focusOnly,
        HabitKind.quantitative =>
          _quantKind != QuantKind.time &&
          _quantKind != QuantKind.scale &&
          !(_quantKind == QuantKind.generic && _healthSteps),
        HabitKind.negative => false,
      };

  bool get _showsTodoLink =>
      _linksTodos &&
      (_todoLink.isNotEmpty || !context.watch<TodoTagsController>().isEmpty);

  Widget _todoLinkField({bool compact = false}) => TodoLinkField(
        link: _todoLink,
        color: _color,
        compact: compact,
        onChanged: (value) => setState(() => _todoLink = value),
      );

  Widget _totalGoalField({bool compact = false}) => TotalGoalField(
        goal: _totalGoal,
        compact: compact,
        unit: _kind == HabitKind.quantitative ? _quantUnit : '',
        label: (value) => goalAmount(
          context,
          kind: _kind,
          time: _quantKind == QuantKind.time,
          unit: _quantUnit,
          value: value,
        ),
        color: _color,
        onChanged: (value) => setState(() => _totalGoal = value),
      );

  bool get _readsBook =>
      _kind == HabitKind.quantitative && _quantKind == QuantKind.reading;

  Widget _bookPagesField({bool compact = false}) => BookPagesField(
        pages: _bookPages,
        unit: _quantUnit,
        compact: compact,
        color: _color,
        onChanged: (value) => setState(() => _bookPages = value),
      );

  String get _quantUnit => _quantKind == QuantKind.time
      ? context.l10n.unit_min_short
      : _unitLabel.text.trim();

  double get _quantStep => switch (_quantKind) {
        QuantKind.water => 50,
        QuantKind.time => 5,
        QuantKind.generic when _healthSteps => 500,
        _ => 1,
      };

  String _intervalLabel(BuildContext context, HabitInterval option) =>
      switch (option) {
        HabitInterval.daily => context.l10n.daily,
        HabitInterval.weekly => context.l10n.weekly,
        HabitInterval.monthly => context.l10n.monthly,
        HabitInterval.weekdays => context.l10n.sched_days,
        HabitInterval.everyXDays => context.l10n.sched_interval,
      };

  Widget _buildClassic(BuildContext context) {
    final title =
        widget.isEditing ? context.l10n.edit_habit : context.l10n.new_habit;
    return Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: IconButton(
            icon: const Icon(LucideIcons.x),
            onPressed: _close,
          ),
          actions: [
            if (widget.isEditing)
              IconButton(
                icon: Icon(LucideIcons.archive, color: context.tokens.danger),
                onPressed: _confirmDelete,
              ),
            TextButton(
              onPressed: _save,
              child: Text(
                context.l10n.save,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: TopFade(controller: _scroll, child: ListView(
          controller: _scroll,
          padding: context.pagePadding(16, 16, 16, 16),
          children: [
            ..._templateEntry(),
            HabitPreview(
              icon: _icon,
              color: _color,
              name: _name.text.trim(),
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.name),
            AppTextField(
              hint: context.l10n.name_hint,
              controller: _name,
              focusNode: _nameFocus,
              autofocus: _copying,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.description),
            AppTextField(
              hint: context.l10n.description_hint,
              controller: _description,
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.habit_kind),
            _goalCards(),
            ..._trackingOptions(),
            if (_kind == HabitKind.quantitative) ...[
              const SizedBox(height: 12),
              QuantitativeFields(
                quantKind: _quantKind,
                unitController: _unitLabel,
                unitFocus: _unitFocus,
                target: _quantTarget,
                increment: _quantIncrement,
                steps: _healthSteps,
                color: _color,
                onPresetSelected: _applyQuantPreset,
                onSteps: _pickSteps,
                onUnitChanged: () => setState(() {}),
                onTargetChanged: (v) => setState(() => _quantTarget = v),
                onIncrementChanged: (v) => setState(() => _quantIncrement = v),
                showGoal: !_noGoal,
                goalLabel: _goalLabel,
                step: _quantStep,
              ),
              ..._periodOptions(),
              const SizedBox(height: 12),
              if (!_scale) FlagGroup(children: [
              NoGoalToggle(
                value: _noGoal,
                color: _color,
                onChanged: (v) => setState(() => _noGoal = v),
              ),
              if (!_noGoal && !_atMost) AnyAmountToggle(
                value: _anyAmount,
                color: _color,
                onChanged: (v) => setState(() => _anyAmount = v),
              ),
              ]),
              ..._amountExtras(),
              if (_quantKind == QuantKind.reading) ...[
                const SizedBox(height: 20),
                SectionLabel(context.l10n.book_cover),
                CoverPicker(
                  path: _bookCover,
                  color: _color,
                  onPick: _pickBookCover,
                  onRemove: () => setState(() => _bookCover = ''),
                ),
                const SizedBox(height: 12),
                _bookPagesField(),
              ],
            ],
            if (_kind == HabitKind.negative) ...[
              const SizedBox(height: 12),
              NegativeHint(color: _color),
              const SizedBox(height: 12),
              _avoidSinceRow(),
              ..._periodOptions(),
              const SizedBox(height: 12),
              if (_goalPeriod == GoalPeriod.day) AvoidExtras(
                trackSpent: _trackSpent,
                cleanGoal: _cleanGoal,
                color: _color,
                onTrackSpent: (v) => setState(() => _trackSpent = v),
                onCleanGoal: (v) => setState(() => _cleanGoal = v),
              ),
            ],
            if (_kind != HabitKind.negative && !_scale) ...[
              const SizedBox(height: 12),
              FlagGroup(children: [
              _totalGoalField(),
              if (_kind == HabitKind.positive) FocusOnlyToggle(
                value: _focusOnly,
                color: _color,
                onChanged: (v) => setState(() => _focusOnly = v),
              ),
              if (_showsTodoLink) _todoLinkField(),
              ]),
            ],
            if (_kind == HabitKind.positive) ...[
              if (_focusOnly) ...[
                const SizedBox(height: 20),
                SectionLabel(context.l10n.focus_duration),
                FocusDurationChips(
                  minutes: _focusMinutes,
                  onChanged: (v) => setState(() => _focusMinutes = v),
                ),
                if (_focusMinutes > 0) ...[
                  const SizedBox(height: 12),
                  FocusPomodoroCard(
                    enabled: _pomodoro,
                    breakMinutes: _breakMinutes,
                    onToggle: (v) => setState(() => _pomodoro = v),
                    onBreakChanged: (v) => setState(() => _breakMinutes = v),
                  ),
                ],
              ],
            ],
            if (_focusTimeHabit) ...[
              const SizedBox(height: 20),
              ..._focusTimerFields(),
            ],
            if (_kind != HabitKind.negative && !_periodGoal) ...[
              const SizedBox(height: 20),
              SectionLabel(context.l10n.streak_rule),
              IntervalSelector(
                interval: _interval,
                frequency: _frequency,
                weekdays: _scheduleWeekdays,
                every: _scheduleEvery,
                unit: _scheduleUnit,
                onIntervalChanged: (interval) => setState(() {
                  _interval = interval;
                  _frequency = switch (interval) {
                    HabitInterval.weekly => 3,
                    HabitInterval.monthly => 10,
                    _ => 1,
                  };
                }),
                onFrequencyChanged: (value) =>
                    setState(() => _frequency = value),
                onWeekdaysChanged: (days) =>
                    setState(() => _scheduleWeekdays = days),
                onEveryChanged: (v) => setState(() => _scheduleEvery = v),
                onUnitChanged: _pickUnit,
                start: _startShown,
                onStartChanged: (day) => setState(() => _scheduleStart = day),
              ),
              ..._frequencyWindow(),
              if (_interval == HabitInterval.everyXDays) ...[
                const SizedBox(height: 8),
                FlagGroup(children: [
                FromLastDoneToggle(
                  value: _fromLastDone,
                  color: _color,
                  onChanged: (v) => setState(() => _fromLastDone = v),
                ),
                if (_monthly) MonthWeekdayToggle(
                    value: _monthWeekday,
                    start: _startShown,
                    color: _color,
                    onChanged: (v) => setState(() => _monthWeekday = v),
                  ),
                ]),
              ],
              if (_noDays) _NoDaysHint(key: _noDaysKey),
            ],
            if (_kind != HabitKind.negative && _planning) ...[
              const SizedBox(height: 20),
              SectionLabel(context.l10n.habit_time),
              HabitTimeFields(
                startMinute: _startMinute,
                durationMinutes: _durationMinutes,
                color: _color,
                onChanged: (start, duration) => setState(() {
                  _startMinute = start;
                  _durationMinutes = duration;
                }),
                more: _moreTimes,
                onMore: (times) => setState(() => _moreTimes = times),
              ),
            ],
            const SizedBox(height: 20),
            SectionLabel(context.l10n.reminders),
            for (final reminder in _reminders)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ReminderTile(
                  reminder: reminder,
                  followsHabit: _remindersFollowHabit,
                  onEdit: () => _editReminder(reminder),
                  onDelete: () =>
                      setState(() => _reminders.remove(reminder)),
                ),
              ),
            AddReminderButton(onTap: _addReminder),
            ..._askRow(),
            ..._soundRow(),
            ..._keepRow(),
            if (_kind == HabitKind.positive && !_focusOnly) ...[
              const SizedBox(height: 20),
              SectionLabel(context.l10n.checklist),
              SubstepsEditor(
                substeps: _substeps,
                color: _color,
                onChanged: (list) => setState(() => _substeps = list),
              ),
              const SizedBox(height: 12),
              AnyStepsToggle(
                value: _anySteps,
                color: _color,
                onChanged: (v) => setState(() => _anySteps = v),
                needed: _stepsNeeded,
                total: _substeps.length,
                onNeeded: (n) => setState(() => _stepsNeeded = n),
              ),
            ],
            if (_offersTracking || _offersDifficulty) ...[
              const SizedBox(height: 20),
              FlagGroup(children: [
              if (_offersTracking && !_scale) TrackingToggle(
                value: _tracking,
                color: _color,
                onChanged: (v) => setState(() => _tracking = v),
              ),
              if (_offersDifficulty) DifficultyPicker(
                value: _difficulty,
                color: _color,
                onChanged: (v) => setState(() => _difficulty = v),
              ),
              ]),
            ],
            const SizedBox(height: 20),
            SectionLabel(context.l10n.category),
            CategoryPicker(
              selected: _category,
              onSelected: (c) => setState(() => _category = c),
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.icon),
            IconPicker(
              selected: _icon,
              color: _color.shownIn(context),
              onSelected: (icon) => setState(() => _icon = icon),
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.color),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ColorPicker(
                  selected: _color,
                  onSelected: (c) => setState(() => _color = c),
                ),
              ),
            ),
            const SizedBox(height: 20),
            SectionLabel(context.l10n.cover_image),
            CoverPicker(
              path: _cover,
              color: _color,
              clarity: _coverClarity,
              onPick: _pickCover,
              onRemove: () => setState(() => _cover = ''),
            ),
            if (_cover.isNotEmpty)
              CoverClarity(
                value: _coverClarity,
                color: _color,
                onChanged: (value) => setState(() => _coverClarity = value),
              ),
            const SizedBox(height: 24),
          ],
        )),
    );
  }
}

class _NoDaysHint extends StatelessWidget {
  const _NoDaysHint({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.tokens.danger;
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 4),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.l10n.pick_one_day,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
