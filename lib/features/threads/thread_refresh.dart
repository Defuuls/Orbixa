import 'package:imageboard_models/imageboard_models.dart';

/// Difference between the thread currently on screen and a freshly fetched thread.
class ThreadRefreshDiff {
  const ThreadRefreshDiff({required this.newPosts});

  /// Posts present in the fetch that were not already on screen.
  /// Imageboard threads append, so this keeps fetched order.
  final List<Post> newPosts;

  int get newReplyCount => newPosts.length;

  bool get shouldHold => newPosts.isNotEmpty;

  String get pillLabel {
    if (newReplyCount <= 0) return '';
    return newRepliesLabel(newReplyCount);
  }
}

/// Counts replies that a refresh would append to the open thread.
ThreadRefreshDiff diffThreadRefresh(Thread onScreen, Thread fetched) {
  final known = {for (final post in onScreen.posts) post.postId};
  final newPosts = [
    for (final post in fetched.posts)
      if (!known.contains(post.postId)) post,
  ];
  return ThreadRefreshDiff(newPosts: newPosts);
}

/// First post after [lastReadPostId], or null when that id is missing or last.
String? firstPostIdAfter(List<Post> posts, String? lastReadPostId) {
  if (lastReadPostId == null || lastReadPostId.isEmpty) return null;
  final index = posts.indexWhere((post) => post.postId == lastReadPostId);
  if (index < 0 || index >= posts.length - 1) return null;
  return posts[index + 1].postId;
}

/// Last-visit marker stored in `browsing_history.last_read_post_id`.
String? lastReadPostIdFromHistory(
  Iterable<BrowsingHistory> history,
  String scopedId,
) {
  for (final entry in history) {
    if (entry.id == scopedId) return entry.lastReadPostId;
  }
  return null;
}

/// Label of the button that shows held replies.
String newRepliesLabel(int count) =>
    count == 1 ? '1 new reply' : '$count new replies';
