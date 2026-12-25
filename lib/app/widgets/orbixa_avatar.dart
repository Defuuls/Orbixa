import 'package:flutter/material.dart';

import '../orbixa_icons.dart';

/// The round picture beside a post. Imageboards have no accounts, so it stands
/// for what a post does have: its board, or its poster ID.
class OrbixaAvatar extends StatelessWidget {
  /// The board's name on a colour of its own, for feeds.
  OrbixaAvatar.board({
    super.key,
    required String sourceId,
    required String boardId,
  }) : _seed = '$sourceId:$boardId',
       _label = '/$boardId/';

  /// A colour that follows [posterId], for threads. An anonymous post has no
  /// ID, so the avatar shows the board name instead of a person.
  OrbixaAvatar.poster(
    String? posterId, {
    super.key,
    String? sourceId,
    String? boardId,
  }) : _seed = (posterId ?? '').isNotEmpty
           ? posterId
           : ((boardId ?? '').isEmpty ? null : '${sourceId ?? ''}:$boardId'),
       _label = (posterId ?? '').isEmpty && (boardId ?? '').isNotEmpty
           ? '/$boardId/'
           : null;

  static const double size = 40;

  final String? _seed;
  final String? _label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final seed = _seed;
    final label = _label;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: seed == null
            ? colors.surfaceContainerHighest
            : avatarColor(seed),
      ),
      child: label == null
          ? Icon(
              OrbixaIcons.person,
              size: 24,
              color: seed == null ? colors.onSurfaceVariant : Colors.white,
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
    );
  }
}

/// The same colour for the same [seed] on every device and after every update,
/// which `hashCode` doesn't promise. Dark enough for white text.
Color avatarColor(String seed) {
  // FNV-1a, 32 bits.
  var hash = 0x811c9dc5;
  for (final unit in seed.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.55, 0.30).toColor();
}
