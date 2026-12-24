import 'package:flutter/material.dart';

import '../../app/orbixa_icons.dart';

/// Discoverable retry chrome shared by remote and local image failure UIs.
///
/// Always shows a refresh badge plus “Tap to retry” tooltip / long-press, even
/// when [child] is a custom broken-image placeholder.
class OrbixaImageRetryAffordance extends StatelessWidget {
  const OrbixaImageRetryAffordance({
    super.key,
    required this.onRetry,
    required this.child,
    this.width,
    this.height,
  });

  final VoidCallback onRetry;
  final Widget child;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Retry loading image',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Tooltip(
            message: 'Tap to retry',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRetry,
              onLongPress: onRetry,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(width: width, height: height, child: child),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: colors.outline.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              OrbixaIcons.refresh,
                              size: 13,
                              color: colors.onSurface,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Retry',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
