// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:its_mai_life/core/i18n/l10n.dart';

/// A one-field text dialog. Returns null when cancelled.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  int maxLines = 1,
  bool obscure = false,
  TextInputType? keyboard,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      initial: initial,
      hint: hint,
      maxLines: maxLines,
      obscure: obscure,
      keyboard: keyboard,
    ),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.maxLines,
    required this.obscure,
    required this.keyboard,
  });

  final String title;
  final String initial;
  final String? hint;
  final int maxLines;
  final bool obscure;
  final TextInputType? keyboard;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: widget.obscure,
        keyboardType: widget.keyboard,
        maxLines: widget.obscure ? 1 : widget.maxLines,
        minLines: 1,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: widget.maxLines == 1
            ? (v) => Navigator.of(context).pop(v)
            : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}

/// Picks a time of day and returns it as minutes after midnight.
Future<int?> pickMinuteOfDay(BuildContext context, int minute) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
  );
  return picked == null ? null : picked.hour * 60 + picked.minute;
}

String formatMinuteOfDay(BuildContext context, int minute) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: (minute ~/ 60) % 24, minute: minute % 60),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
