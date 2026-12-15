import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../core/errors/orbixa_error.dart';
import '../browser/orbixa_browser_screen.dart';
import '../onboarding/onboarding_controller.dart';

/// Settings, Plugin Ecosystem Manager, FTS5 Search, Content Filtering, Favorites, and History.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.onNavigateToCatalog,
    this.onNavigateToThread,
  });

  final VoidCallback? onNavigateToCatalog;
  final VoidCallback? onNavigateToThread;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _searchQuery = '';
  bool _isClearingHistory = false;
  bool _isClearingCache = false;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _muteCtrl = TextEditingController();
  final TextEditingController _highlightCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _muteCtrl.dispose();
    _highlightCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(pluginRegistryProvider);
    final plugins = registry.allPluginMetadata;
    final db = ref.watch(databaseProvider);
    final favorites = ref.watch(favoritesListProvider);
    final muted = ref.watch(mutedKeywordsProvider);
    final highlighted = ref.watch(highlightedKeywordsProvider);
    final showNsfw = ref.watch(showNsfwBoardsProvider);
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final downloadLocation = ref.watch(downloadLocationProvider);
    final history = db.getHistory(limit: 20);
    final trimmedQuery = _searchQuery.trim();
    final hits = trimmedQuery.isEmpty
        ? const []
        : db.searchPosts(trimmedQuery, limit: 25);

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          'assets/icons/orbixa_compass_icon.png',
                          width: 60,
                          height: 60,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.explore_rounded, size: 48),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Orbixa',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const Text(
                              'Universal Read-Only Imageboard Browser & Media Archiver',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Privacy & Safety',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.visibility_outlined),
                      title: const Text('Show NSFW Boards'),
                      subtitle: const Text(
                        'Include adult boards in board lists and search.',
                      ),
                      value: showNsfw,
                      onChanged: (val) {
                        ref.read(showNsfwBoardsProvider.notifier).state = val;
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.inventory_2_outlined),
                      title: const Text('Enable Archive Feature'),
                      subtitle: const Text(
                        'Show Archives tab, offline thread snapshots, and external archive lookup.',
                      ),
                      value: archivesEnabled,
                      onChanged: (val) {
                        ref.read(archivesEnabledProvider.notifier).state = val;
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.shield_outlined),
                      title: const Text('Internal Browser Adblocker'),
                      subtitle: const Text(
                        'Block ads, trackers, and pop-unders when opening links inside Orbixa.',
                      ),
                      value: ref.watch(browserAdblockEnabledProvider),
                      onChanged: (val) {
                        ref.read(browserAdblockEnabledProvider.notifier).state =
                            val;
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.public_rounded),
                      title: const Text('Open Internal Browser'),
                      subtitle: Text(
                        ref.watch(browserLastUrlProvider) ??
                            'Resume last page, bookmarks, and history',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const OrbixaBrowserScreen(),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.auto_delete_outlined),
                      title: const Text('Cache & Search Retention'),
                      subtitle: Text(
                        '${db.indexedPostCount} cached posts • Favorited threads & snapshots are kept',
                      ),
                      trailing: DropdownButton<int>(
                        value: ref.watch(cacheRetentionDaysProvider),
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 7, child: Text('7 days')),
                          DropdownMenuItem(value: 30, child: Text('30 days')),
                          DropdownMenuItem(value: 90, child: Text('90 days')),
                          DropdownMenuItem(value: 0, child: Text('Never')),
                        ],
                        onChanged: (days) {
                          if (days == null) return;
                          ref.read(cacheRetentionDaysProvider.notifier).state =
                              days;
                          if (days > 0) {
                            db.pruneOldCachedData(
                              retention: Duration(days: days),
                            );
                            setState(() {});
                          }
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.delete_sweep_outlined),
                      title: const Text('Clear History & Search Index'),
                      trailing: _isClearingHistory
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                      onTap: _isClearingHistory
                          ? null
                          : () => _confirmAndClearHistory(db),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.folder_open_outlined),
                      title: const Text('Download Location'),
                      subtitle: Text(
                        downloadLocation != null
                            ? 'Custom folder: ${downloadLocation.label}'
                            : 'App Storage (Default)',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (downloadLocation != null)
                            IconButton(
                              tooltip: 'Reset to Default',
                              icon: const Icon(Icons.restart_alt_rounded),
                              onPressed: () async {
                                await ref
                                    .read(downloadLocationProvider.notifier)
                                    .resetToDefault();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Download location reset to App Storage.',
                                    ),
                                  ),
                                );
                              },
                            ),
                          TextButton(
                            onPressed: () async {
                              final picked = await ref
                                  .read(downloadLocationProvider.notifier)
                                  .pickLocation();
                              if (!context.mounted || picked == null) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Downloads will also save to "${picked.label}".',
                                  ),
                                ),
                              );
                            },
                            child: const Text('Choose'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_outlined),
                      title: const Text('Clear Disk Media Cache'),
                      trailing: _isClearingCache
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                      onTap: _isClearingCache ? null : _confirmAndClearCache,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.rocket_launch_outlined),
                      title: const Text('Replay Welcome & Onboarding'),
                      onTap: () {
                        ref
                            .read(onboardingCompletedProvider.notifier)
                            .resetOnboarding();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Full-Text Search (SQLite FTS5)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search indexed posts, subjects, authors...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              if (trimmedQuery.isNotEmpty && hits.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'No indexed posts matching "$trimmedQuery".',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else if (hits.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...hits.map(
                  (h) => ListTile(
                    title: Text(
                      '/${h.boardId}/ #${h.threadId} • ${h.author}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      h.snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _openThread(
                      sourceId: h.sourceId,
                      boardId: h.boardId,
                      threadId: h.threadId,
                      title: h.subject.isNotEmpty
                          ? h.subject
                          : '/${h.boardId}/ #${h.threadId}',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Content Filtering (Muted Keywords)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _muteCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Add keyword to hide matching threads...',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addMutedKeyword(muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => _addMutedKeyword(muted),
                    child: const Text('Mute'),
                  ),
                ],
              ),
              if (muted.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: muted
                      .map(
                        (kw) => InputChip(
                          label: Text(kw),
                          onDeleted: () {
                            ref.read(mutedKeywordsProvider.notifier).state =
                                muted.where((k) => k != kw).toList();
                          },
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Highlighted Keywords (${highlighted.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _highlightCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Add keyword to highlight in posts...',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addHighlightedKeyword(highlighted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () => _addHighlightedKeyword(highlighted),
                    child: const Text('Highlight'),
                  ),
                ],
              ),
              if (highlighted.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: highlighted
                      .map(
                        (kw) => InputChip(
                          label: Text(kw),
                          onDeleted: () {
                            ref
                                .read(highlightedKeywordsProvider.notifier)
                                .remove(kw);
                          },
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Installed Plugins (${plugins.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              ...plugins.map(
                (p) => Card(
                  child: SwitchListTile(
                    title: Text('${p.name} (v${p.version})'),
                    subtitle: Text(
                      '${p.description}\nCapabilities: ${p.capabilities.map((c) => c.name).join(', ')}',
                    ),
                    value: p.isEnabled,
                    onChanged: (val) {
                      setState(() {
                        registry.setEnabled(p.id, val);
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Favorites (${favorites.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (favorites.isEmpty)
                const Text('No favorites saved yet.')
              else
                ...favorites.map(
                  (f) => ListTile(
                    leading: Icon(
                      f.kind == FavoriteKind.board
                          ? Icons.star_rounded
                          : Icons.bookmark_rounded,
                    ),
                    title: Text(
                      f.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      f.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _openFavorite(f),
                    trailing: IconButton(
                      tooltip: 'Remove from Favorites',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        db.removeFavorite(f.id);
                        ref.read(favoritesListProvider.notifier).state = db
                            .getFavorites();
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              Text(
                'Recent History (${history.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (history.isEmpty)
                const Text('No browsing history yet.')
              else
                ...history.map(
                  (h) => ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: Text(
                      h.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '/${h.boardId}/ #${h.threadId}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _openThread(
                      sourceId: h.sourceId,
                      boardId: h.boardId,
                      threadId: h.threadId,
                      title: h.title,
                      timestamp: h.visitedAt,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _addMutedKeyword(List<String> muted) {
    final kw = _muteCtrl.text.trim();
    if (kw.isEmpty) return;
    ref.read(mutedKeywordsProvider.notifier).state = {...muted, kw}.toList();
    _muteCtrl.clear();
  }

  void _addHighlightedKeyword(List<String> highlighted) {
    final kw = _highlightCtrl.text.trim();
    if (kw.isEmpty) return;
    final exists = highlighted.any((k) => k.toLowerCase() == kw.toLowerCase());
    if (!exists) {
      ref.read(highlightedKeywordsProvider.notifier).add(kw);
    }
    _highlightCtrl.clear();
  }

  Future<void> _confirmAndClearHistory(dynamic db) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear History & Search Index?'),
        content: const Text(
          'This will permanently remove your local browsing history and FTS5 search index.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isClearingHistory = true);
    try {
      db.clearHistoryAndSearch();
      ref.read(browserHistoryProvider.notifier).clear();
      ref.read(browserScrollPositionsProvider.notifier).clear();
      ref.read(browserLastUrlProvider.notifier).state = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cleared browsing history and FTS5 index'),
          ),
        );
      }
    } catch (e, st) {
      logOrbixaError('SettingsScreen.clearHistory', e, st);
      if (mounted) {
        final userError = describeOrbixaError(e, resource: 'history');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to clear history: ${userError.message}'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isClearingHistory = false);
      }
    }
  }

  Future<void> _confirmAndClearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Disk Media Cache?'),
        content: const Text(
          'Cached images and videos will be deleted from disk and re-fetched when viewed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isClearingCache = true);
    try {
      await ref.read(diskMediaCacheProvider).clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cleared disk media cache')),
        );
      }
    } catch (e, st) {
      logOrbixaError('SettingsScreen.clearCache', e, st);
      if (mounted) {
        final userError = describeOrbixaError(e, resource: 'media cache');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to clear disk media cache: ${userError.message}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isClearingCache = false);
      }
    }
  }

  void _openThread({
    required String sourceId,
    required String boardId,
    required String threadId,
    required String title,
    DateTime? timestamp,
  }) {
    final sources = ref.read(sourcesProvider);
    final sourceMatch = sources.where((s) => s.id == sourceId);
    if (sourceMatch.isNotEmpty) {
      ref.read(selectedSourceProvider.notifier).state = sourceMatch.first;
    }

    final loadedBoards = ref.read(boardsProvider).value ?? const <Board>[];
    final board = loadedBoards.firstWhere(
      (b) => b.sourceId == sourceId && b.boardId == boardId,
      orElse: () => Board(sourceId: sourceId, boardId: boardId, title: boardId),
    );
    ref.read(selectedBoardProvider.notifier).state = board;
    ref.read(catalogFilterProvider.notifier).state = '';
    ref.read(boardPageNumberProvider.notifier).state = 1;
    ref.read(selectedThreadSummaryProvider.notifier).state = Thread(
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      subject: title,
      opPost: Post(
        sourceId: sourceId,
        boardId: boardId,
        threadId: threadId,
        postId: threadId,
        timestamp: timestamp ?? DateTime.now(),
        subject: title,
        isOp: true,
      ),
    );
    widget.onNavigateToThread?.call();
  }

  void _openFavorite(Favorite fav) {
    if (fav.kind == FavoriteKind.thread && fav.threadId != null) {
      _openThread(
        sourceId: fav.sourceId,
        boardId: fav.boardId,
        threadId: fav.threadId!,
        title: fav.title,
        timestamp: fav.createdAt,
      );
      return;
    }

    final sources = ref.read(sourcesProvider);
    final sourceMatch = sources.where((s) => s.id == fav.sourceId);
    if (sourceMatch.isNotEmpty) {
      ref.read(selectedSourceProvider.notifier).state = sourceMatch.first;
    }

    final loadedBoards = ref.read(boardsProvider).value ?? const <Board>[];
    final board = loadedBoards.firstWhere(
      (b) => b.sourceId == fav.sourceId && b.boardId == fav.boardId,
      orElse: () => Board(
        sourceId: fav.sourceId,
        boardId: fav.boardId,
        title: fav.kind == FavoriteKind.board ? fav.title : fav.boardId,
      ),
    );
    ref.read(selectedBoardProvider.notifier).state = board;
    ref.read(catalogFilterProvider.notifier).state = '';
    ref.read(boardPageNumberProvider.notifier).state = 1;
    ref.read(selectedThreadSummaryProvider.notifier).state = null;
    widget.onNavigateToCatalog?.call();
  }
}
