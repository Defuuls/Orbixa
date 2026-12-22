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

/// Counts new thread ids and threads whose bump position changed.
CatalogRefreshDiff diffCatalogRefresh(
  List<Thread> onScreen,
  List<Thread> fetched,
) {
  final previousIndex = <String, int>{
    for (var i = 0; i < onScreen.length; i++) onScreen[i].scopedId: i,
  };
  var newThreadCount = 0;
  var bumpedThreadCount = 0;
  final seen = <String>{};
  for (var i = 0; i < fetched.length; i++) {
    final id = fetched[i].scopedId;
    seen.add(id);
    final oldIndex = previousIndex[id];
    if (oldIndex == null) {
      newThreadCount += 1;
    } else if (oldIndex != i) {
      bumpedThreadCount += 1;
    }
  }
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
