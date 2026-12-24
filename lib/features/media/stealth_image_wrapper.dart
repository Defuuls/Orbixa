import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';

/// Blurs [child] in Stealth Privacy Mode until it is hovered or revealed.
///
/// The app's image widgets use this themselves, so a thumbnail on a new screen
/// is covered without extra work. It takes the size of [child].
class StealthImageWrapper extends ConsumerStatefulWidget {
  const StealthImageWrapper({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<StealthImageWrapper> createState() =>
      _StealthImageWrapperState();
}

class _StealthImageWrapperState extends ConsumerState<StealthImageWrapper> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    // Turning the mode on again covers what was revealed before.
    ref.listen<bool>(stealthPrivacyModeProvider, (_, _) => _revealed = false);
    if (!ref.watch(stealthPrivacyModeProvider)) return widget.child;

    return MouseRegion(
      onEnter: (_) => setState(() => _revealed = true),
      onExit: (_) => setState(() => _revealed = false),
      child: GestureDetector(
        onLongPress: () => setState(() => _revealed = !_revealed),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            ClipRect(
              child: ImageFiltered(
                enabled: !_revealed,
                imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: widget.child,
              ),
            ),
            if (!_revealed)
              Positioned.fill(
                child: Center(
                  child: IconButton(
                    tooltip: 'Reveal blurred media',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.55),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(OrbixaIcons.visibilityOff, size: 18),
                    onPressed: () => setState(() => _revealed = true),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
