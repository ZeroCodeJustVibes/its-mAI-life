// its mAI life: a small info icon that shows an explanation in a bubble
// next to it. Any tap elsewhere closes it.
// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:its_mai_life/app/theme/app_tokens.dart';

class InfoTip extends StatefulWidget {
  const InfoTip({super.key, required this.message, this.size = 15});

  final String message;
  final double size;

  @override
  State<InfoTip> createState() => _InfoTipState();
}

class _InfoTipState extends State<InfoTip> {
  final _link = LayerLink();
  OverlayEntry? _entry;

  void _close() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _open() {
    if (_entry != null) return _close();
    final box = context.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context);
    final screen = MediaQuery.sizeOf(context);
    final at = box.localToGlobal(Offset.zero);
    const width = 260.0;
    // Keep the bubble on screen: start it left of the icon when needed.
    final dx = (at.dx + width > screen.width - 16)
        ? screen.width - 16 - width - at.dx
        : -8.0;
    final below = at.dy < screen.height * 0.6;
    final theme = Theme.of(context);
    _entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _close,
              onPanDown: (_) => _close(),
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: below ? Alignment.bottomLeft : Alignment.topLeft,
            followerAnchor: below ? Alignment.topLeft : Alignment.bottomLeft,
            offset: Offset(dx, below ? 6 : -6),
            child: TapRegion(
              onTapOutside: (_) => _close(),
              child: Material(
                elevation: 6,
                color: theme.colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: width),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: theme.colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
        link: _link,
        child: Semantics(
          button: true,
          label: widget.message,
          child: InkResponse(
            onTap: _open,
            radius: 18,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                LucideIcons.info,
                size: widget.size,
                color: context.tokens.muted,
              ),
            ),
          ),
        ),
      );
}
