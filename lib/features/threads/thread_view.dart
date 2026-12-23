import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Largest difference between two image hashes that still counts as the same
/// picture.
const int _samePictureDistance = 6;

/// Identifies one attachment of one post. An image can appear in many posts.
String attachmentKey(Attachment attachment) =>
    '${attachment.postId}:${attachment.attachmentId}';

/// True when a muted word fits the post's author, subject, text or poster id.
bool isPostMuted(Post post, List<String> muted) {
  if (muted.isEmpty) return false;
  final posterId = post.posterId?.toLowerCase() ?? '';
  final searched = [
    post.author.toLowerCase(),
    post.tripcode?.toLowerCase() ?? '',
    post.subject?.toLowerCase() ?? '',
    post.commentText.toLowerCase(),
  ];
  for (final raw in muted) {
    final keyword = raw.trim().toLowerCase();
    if (keyword.isEmpty) continue;
    if (posterId == keyword || searched.any((s) => s.contains(keyword))) {
      return true;
    }
  }
  return false;
}

/// True when [rule] applies to [post]. An invalid pattern never applies.
bool matchesFilterRule(
  Post post,
  FilterRuleRecord rule,
  String? Function(Attachment attachment) hashOf,
) {
  final pattern = rule.pattern.trim();
  if (!rule.enabled || pattern.isEmpty) return false;
  final lower = pattern.toLowerCase();
  switch (rule.kind) {
    case 'regex':
      try {
        final regex = RegExp(pattern, caseSensitive: false);
        return regex.hasMatch(post.commentText) ||
            (post.subject != null && regex.hasMatch(post.subject!));
      } on FormatException {
        return false;
      }
    case 'filename':
      return post.attachments.any(
        (a) => a.fullFilename.toLowerCase().contains(lower),
      );
    case 'phash':
      return post.attachments.any((a) {
        final hash = hashOf(a);
        return hash != null && _samePicture(hash.toLowerCase(), lower);
      });
    default:
      return post.commentText.toLowerCase().contains(lower) ||
          (post.subject?.toLowerCase().contains(lower) ?? false);
  }
}

bool _samePicture(String a, String b) =>
    OrbixaDatabase.hammingDistanceHex64(a, b) <= _samePictureDistance;

/// Everything the thread page works out from a thread before drawing it:
/// who replied to whom, and which posts and images to hide or dim.
class ThreadView {
  factory ThreadView({
    required Thread thread,
    required List<String> mutedKeywords,
    required List<FilterRuleRecord> filterRules,
    required bool dimDuplicates,
    required String? Function(Attachment attachment) hashOf,
  }) {
    final repliesTo = <String, List<String>>{};
    for (final post in thread.posts) {
      for (final target in post.replyToIds) {
        repliesTo.putIfAbsent(target, () => []).add(post.postId);
      }
    }

    final hidden = <String>{};
    final dimmed = <String>{};
    var hiddenByRule = false;
    for (final post in thread.posts) {
      if (isPostMuted(post, mutedKeywords)) {
        hidden.add(post.postId);
        continue;
      }
      for (final rule in filterRules) {
        if (!matchesFilterRule(post, rule, hashOf)) continue;
        if (rule.dimOnly) {
          dimmed.add(post.postId);
        } else {
          hidden.add(post.postId);
          hiddenByRule = true;
          break;
        }
      }
    }

    return ThreadView._(
      thread: thread,
      postById: {for (final post in thread.posts) post.postId: post},
      repliesTo: repliesTo,
      hiddenPostIds: hidden,
      dimmedPostIds: dimmed,
      hiddenByRule: hiddenByRule,
      duplicateKeys: dimDuplicates
          ? _findDuplicates(thread.posts, hashOf)
          : const {},
    );
  }

  const ThreadView._({
    required this.thread,
    required this.postById,
    required this.repliesTo,
    required this.hiddenPostIds,
    required this.dimmedPostIds,
    required this.hiddenByRule,
    required Set<String> duplicateKeys,
  }) : _duplicateKeys = duplicateKeys;

  static Set<String> _findDuplicates(
    List<Post> posts,
    String? Function(Attachment attachment) hashOf,
  ) {
    final seen = <String>{};
    final duplicates = <String>{};
    for (final post in posts) {
      for (final attachment in post.attachments) {
        final hash = hashOf(attachment);
        if (hash == null || hash.isEmpty) continue;
        if (seen.any((other) => _samePicture(other, hash))) {
          duplicates.add(attachmentKey(attachment));
        } else {
          seen.add(hash);
        }
      }
    }
    return duplicates;
  }

  final Thread thread;
  final Map<String, Post> postById;

  /// Ids of the posts that quote a post, by the id of the quoted post.
  final Map<String, List<String>> repliesTo;

  /// Posts hidden by a muted word or a filter rule.
  final Set<String> hiddenPostIds;
  final Set<String> dimmedPostIds;

  /// True when a filter rule, and not only a muted word, hid a post.
  final bool hiddenByRule;
  final Set<String> _duplicateKeys;

  /// True when an earlier post in the thread already had this picture.
  bool isDuplicate(Attachment attachment) =>
      _duplicateKeys.contains(attachmentKey(attachment));

  /// [rootPostId], the replies to it, the replies to those, and so on.
  Set<String> replyChain(String rootPostId) {
    final chain = <String>{rootPostId};
    final queue = <String>[rootPostId];
    while (queue.isNotEmpty) {
      for (final reply in repliesTo[queue.removeLast()] ?? const <String>[]) {
        if (chain.add(reply)) queue.add(reply);
      }
    }
    return chain;
  }

  /// The posts to list, in thread order.
  List<Post> visiblePosts({
    bool showHidden = false,
    String? chainRootPostId,
    bool mediaOnly = false,
  }) {
    final hidden = showHidden ? const <String>{} : hiddenPostIds;
    final chain = chainRootPostId == null ? null : replyChain(chainRootPostId);
    return [
      for (final post in thread.posts)
        if (!hidden.contains(post.postId) &&
            (chain == null || chain.contains(post.postId)) &&
            (!mediaOnly || post.attachments.isNotEmpty))
          post,
    ];
  }
}
