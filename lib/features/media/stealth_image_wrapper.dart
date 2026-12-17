import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Blurs child media until hovered (desktop) or tapped (mobile) when
/// [blurred] is true (e.g. Stealth Privacy Mode or per-board NSFW blur).
class StealthImageWrapper extends StatefulWidget {
  const StealthImageWrapper({
    super.key,
    required this.blurred,
    required this.child,
  });

  final bool blurred;
  final Widget child;

  @override
  State<StealthImageWrapper> createState() => _StealthImageWrapperState();
}

class _StealthImageWrapperState extends State<StealthImageWrapper> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.blurred) {
      return widget.child;
    }

    final showClear = _revealed;
    return MouseRegion(
      onEnter: (_) => setState(() => _revealed = true),
      onExit: (_) => setState(() => _revealed = false),
      child: GestureDetector(
        onLongPress: () => setState(() => _revealed = !_revealed),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showClear)
              widget.child
            else
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: widget.child,
              ),
            if (!showClear)
              Center(
                child: IconButton(
                  tooltip: 'Reveal blurred media',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.55),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.visibility_off_outlined, size: 18),
                  onPressed: () => setState(() => _revealed = true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
