import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';

/// Settings, Plugin Ecosystem Manager, FTS5 Search, Content Filtering, Favorites, and History.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _searchQuery = '';
  final TextEditingController _muteCtrl = TextEditingController();

  @override
  void dispose() {
    _muteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(pluginRegistryProvider);
    final plugins = registry.allPluginMetadata;
    final db = ref.watch(databaseProvider);
    final favorites = ref.watch(favoritesListProvider);
    final muted = ref.watch(mutedKeywordsProvider);
    final history = db.getHistory(limit: 20);
    final hits = _searchQuery.trim().isEmpty
        ? const []
        : db.searchPosts(_searchQuery, limit: 25);

    return ListView(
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
                title: const Text('Incognito Mode (Pause History)'),
                subtitle: const Text(
                  'Do not record threads to browsing history or search index.',
                ),
                value: ref.watch(incognitoModeProvider),
                onChanged: (v) =>
                    ref.read(incognitoModeProvider.notifier).state = v,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Mask Spoilers & NSFW Thumbnails'),
                subtitle: const Text(
                  'Obscure spoiler attachments until tapped.',
                ),
                value: ref.watch(maskSpoilersAndNsfwProvider),
                onChanged: (v) =>
                    ref.read(maskSpoilersAndNsfwProvider.notifier).state = v,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Clear History & Search Index'),
                onTap: () {
                  db.clearHistoryAndSearch();
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Cleared browsing history and FTS5 index'),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Clear Disk Media Cache'),
                onTap: () async {
                  await ref.read(diskMediaCacheProvider).clear();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Cleared disk media cache')),
                    );
                  }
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
          decoration: const InputDecoration(
            hintText: 'Search indexed posts, subjects, authors...',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        if (hits.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...hits.map(
            (h) => ListTile(
              dense: true,
              title: Text('/${h.boardId}/ #${h.threadId} • ${h.author}'),
              subtitle: Text(h.snippet),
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
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () {
                final kw = _muteCtrl.text.trim();
                if (kw.isEmpty) return;
                ref.read(mutedKeywordsProvider.notifier).state = {
                  ...muted,
                  kw,
                }.toList();
                _muteCtrl.clear();
              },
              child: const Text('Mute'),
            ),
          ],
        ),
        if (muted.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: muted
                .map(
                  (kw) => InputChip(
                    label: Text(kw),
                    onDeleted: () {
                      ref.read(mutedKeywordsProvider.notifier).state = muted
                          .where((k) => k != kw)
                          .toList();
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
              leading: const Icon(Icons.bookmark_rounded),
              title: Text(f.title),
              subtitle: Text(f.subtitle),
              trailing: IconButton(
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
              dense: true,
              leading: const Icon(Icons.history_rounded),
              title: Text(h.title),
              subtitle: Text('/${h.boardId}/ #${h.threadId}'),
            ),
          ),
      ],
    );
  }
}
