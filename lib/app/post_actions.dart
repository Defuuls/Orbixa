import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../plugins/registry/plugin_registry.dart';
import 'library_service.dart';
import 'providers.dart';

/// Web addresses of threads and posts, asked from each site's plugin.
class ThreadLinks {
  ThreadLinks(List<ImageboardSource> sources, this._registry)
    : _sources = {for (final source in sources) source.id: source};

  final Map<String, ImageboardSource> _sources;
  final PluginRegistry _registry;

  /// Null when the site is gone or its plugin doesn't know the address.
  Uri? of(Thread thread, {Post? post}) {
    final source = _sources[thread.sourceId];
    if (source == null) return null;
    return _registry
        .getAdapter(source.pluginId)
        ?.threadPageUrl(
          source,
          thread.boardId,
          thread.threadId,
          postId: post == null || post.isOp ? null : post.postId,
        );
  }
}

final threadLinksProvider = Provider<ThreadLinks>(
  (ref) => ThreadLinks(
    ref.watch(sourcesProvider),
    ref.watch(pluginRegistryProvider),
  ),
);

/// Opens the share sheet, or copies [link] on a device that has none.
Future<void> sharePostLink(
  BuildContext context,
  WidgetRef ref,
  Uri link,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await ref.read(platformBridgeProvider).shareLink(link)) return;
  await Clipboard.setData(ClipboardData(text: link.toString()));
  messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
}

/// Bookmarks [thread] or removes its bookmark, and says which.
void toggleBookmark(BuildContext context, WidgetRef ref, Thread thread) {
  final saved = ref
      .read(favoritesListProvider)
      .where((f) => f.id == thread.scopedId)
      .firstOrNull;
  if (saved != null) return removeBookmark(context, ref, saved);
  ref.read(libraryServiceProvider).toggleThread(thread);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Bookmarked')));
}

/// Removes [bookmark], and offers to put it back for a few seconds.
void removeBookmark(BuildContext context, WidgetRef ref, Favorite bookmark) {
  // The row that asked is gone by the time of an undo.
  final library = ref.read(libraryServiceProvider)..removeFavorite(bookmark.id);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Bookmark removed'),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => library.restoreFavorite(bookmark),
        ),
      ),
    );
}
