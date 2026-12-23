import 'package:collection/collection.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Difference between the catalog currently on screen and a freshly fetched catalog.
class CatalogRefreshDiff {
  const CatalogRefreshDiff({
    required this.newThreadCount,
    required this.bumpedThreadCount,
    required this.droppedThreadCount,
  });

  final int newThreadCount;
  final int bumpedThreadCount;
  final int droppedThreadCount;

  /// New thread ids plus threads whose bump index changed.
  int get changeCount => newThreadCount + bumpedThreadCount;

  /// Hold the on-screen catalog whenever refresh would insert, reorder, or drop cards.
  bool get shouldHold => changeCount > 0 || droppedThreadCount > 0;

  /// Pill count shown to the reader. Drops are included so a removal still offers apply.
  int get pillCount {
    if (changeCount > 0) return changeCount;
    return droppedThreadCount;
  }

  String get pillLabel {
    final count = pillCount;
    if (count <= 0) return '';
    if (changeCount == 0) return 'Catalog updated';
    if (count == 1) return '1 new thread';
    return '$count new threads';
  }
}

/// Counts new thread ids and threads that moved past others. A thread that only
/// shifts because others came in above it hasn't moved.
CatalogRefreshDiff diffCatalogRefresh(
  List<Thread> onScreen,
  List<Thread> fetched,
) {
  final previousIndex = <String, int>{
    for (var i = 0; i < onScreen.length; i++) onScreen[i].scopedId: i,
  };
  var newThreadCount = 0;
  final seen = <String>{};
  final keptIndexes = <int>[];
  for (final thread in fetched) {
    final id = thread.scopedId;
    if (!seen.add(id)) continue;
    final oldIndex = previousIndex[id];
    if (oldIndex == null) {
      newThreadCount += 1;
    } else {
      keptIndexes.add(oldIndex);
    }
  }
  final bumpedThreadCount = keptIndexes.length - _longestRise(keptIndexes);
  var droppedThreadCount = 0;
  for (final thread in onScreen) {
    if (!seen.contains(thread.scopedId)) droppedThreadCount += 1;
  }
  return CatalogRefreshDiff(
    newThreadCount: newThreadCount,
    bumpedThreadCount: bumpedThreadCount,
    droppedThreadCount: droppedThreadCount,
  );
}

/// Length of the longest increasing run in [values], gaps allowed: the most
/// threads that can have kept their order.
int _longestRise(List<int> values) {
  // tails[n] is the lowest value that a run of n + 1 values can end with.
  final tails = <int>[];
  for (final value in values) {
    final at = lowerBound(tails, value);
    if (at == tails.length) {
      tails.add(value);
    } else {
      tails[at] = value;
    }
  }
  return tails.length;
}

String catalogRefreshViewKey({
  required bool showAllStarred,
  required String? boardScopedId,
  required bool usePaged,
  required int pageNum,
}) {
  if (showAllStarred) return 'starred';
  final id = boardScopedId ?? 'none';
  if (usePaged) return '$id:page:$pageNum';
  return id;
}
