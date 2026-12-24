import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Moves [controller] to row [target] of a list that builds only the rows near
/// the screen. Returns whether it got there.
///
/// The place of a row isn't known until the rows before it have been laid out,
/// so the search tries places, one a frame. A guess can lie past the end, which
/// is a blank screen, so the list must sit in a [SnapshotWidget] with [freeze].
/// It keeps showing where the reader was until the row is in place.
///
/// [contextOf] gives the context of a row, or null while it isn't built. The
/// search ends early once [isCancelled].
Future<bool> revealRow({
  required ScrollController controller,
  required SnapshotController freeze,
  required int rowCount,
  required int target,
  required BuildContext? Function(int index) contextOf,
  required bool Function() isCancelled,
  double alignment = 0.12,
}) async {
  final start = controller.offset;
  Future<bool> nextFrame() async {
    await WidgetsBinding.instance.endOfFrame;
    return !isCancelled() && controller.hasClients;
  }

  Future<bool> moveTo(double offset) async {
    final position = controller.position;
    position.jumpTo(
      offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    if (!await nextFrame()) return false;
    // The end was an estimate until now.
    final end = controller.position.maxScrollExtent;
    if (controller.offset <= end) return true;
    controller.jumpTo(end);
    return nextFrame();
  }

  double? offsetOf(int index, double alignment) {
    final row = contextOf(index)?.findRenderObject();
    if (row == null) return null;
    return RenderAbstractViewport.of(
      row,
    ).getOffsetToReveal(row, alignment).offset;
  }

  freeze.allowSnapshotting = true;
  try {
    if (!await nextFrame()) return false;
    // Places known to be before and after the row.
    var before = double.negativeInfinity;
    var after = double.infinity;
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      final found = offsetOf(target, alignment);
      if (found != null) return await moveTo(found);

      final built = [
        for (var i = 0; i < rowCount; i++)
          if (contextOf(i) != null) i,
      ];
      if (built.isEmpty) break;
      final first = built.first;
      final last = built.last;
      final top = offsetOf(first, 0)!;
      final bottom = offsetOf(last, 0)!;
      final rowExtent = last > first
          ? (bottom - top) / (last - first)
          : controller.position.viewportDimension;

      final isBelow = target > last;
      final boost = attempt >= 6 ? (attempt - 4).toDouble() : 1.0;
      double guess;
      if (isBelow) {
        before = bottom;
        final step =
            (target - last) * rowExtent * (after.isInfinite ? boost : 1.0);
        guess = bottom + step;
      } else {
        after = top;
        final step =
            (first - target) * rowExtent * (before.isInfinite ? boost : 1.0);
        guess = top - step;
      }
      // Rows can turn out taller than guessed, which moves the ones below.
      if (before >= after) {
        if (isBelow) {
          after = double.infinity;
        } else {
          before = double.negativeInfinity;
        }
      }
      if (guess <= before || guess >= after) guess = (before + after) / 2;
      if (!await moveTo(guess)) return false;
    }
    await moveTo(start);
    return false;
  } finally {
    if (!isCancelled()) freeze.allowSnapshotting = false;
  }
}

/// Halving the range finds a row among thousands well within this.
const int _maxAttempts = 40;
