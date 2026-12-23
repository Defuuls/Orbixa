import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/errors/orbixa_error.dart';
import '../../platform/platform_bridge.dart';
import '../../services/vault_service.dart';
import '../browser/orbixa_browser_screen.dart';
import '../discovery/discovery_service.dart';
import '../discovery/source_management_actions.dart';
import '../browser/us_blocklists.dart';
import '../media/clear_media_cache.dart';
import '../onboarding/onboarding_controller.dart';
import '../onboarding/whats_new_sheet.dart';
import 'filter_rules_screen.dart';

T _knownValue<T>(T value, List<T> allowed, T fallback) {
  return allowed.contains(value) ? value : fallback;
}

/// Top-level Settings destinations (hub → detail). Search on the hub still
/// surfaces matching controls from every destination.
enum SettingsDestination {
  privacy,
  network,
  sources,
  playback,
  about,
  archives,
}

extension on SettingsDestination {
  String get title => switch (this) {
    SettingsDestination.privacy => 'Privacy',
    SettingsDestination.network => 'Network',
    SettingsDestination.sources => 'Sources',
    SettingsDestination.playback => 'Playback',
    SettingsDestination.about => 'About',
    SettingsDestination.archives => 'Archives & Backup',
  };

  String get subtitle => switch (this) {
    SettingsDestination.privacy =>
      'Safety, stealth, filters, cache, storage, and archive switch',
    SettingsDestination.network =>
      'DoH, proxy, downloads, cellular, and archive fallbacks',
    SettingsDestination.sources =>
      'Plugins, manual HTTPS sources, and imageboards.net sync',
    SettingsDestination.playback =>
      'Video, keybindings, and catalog swipe gestures',
    SettingsDestination.about =>
      'Appearance, favorites, history, version, and onboarding',
    SettingsDestination.archives =>
      'Auto-archive, quota, filename template, and Portable Vault',
  };

  IconData get icon => switch (this) {
    SettingsDestination.privacy => Icons.shield_outlined,
    SettingsDestination.network => Icons.dns_outlined,
    SettingsDestination.sources => Icons.extension_outlined,
    SettingsDestination.playback => Icons.play_circle_outline,
    SettingsDestination.about => Icons.info_outline,
    SettingsDestination.archives => Icons.inventory_2_outlined,
  };
}

/// Settings, Plugin Ecosystem Manager, FTS5 Search, Content Filtering, Favorites, and History.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.destination,
    this.onNavigateToCatalog,
    this.onNavigateToThread,
  });

  /// When null, shows the Settings hub (destinations + search). When set, shows
  /// that destination's controls (typically pushed from the hub).
  final SettingsDestination? destination;

  final VoidCallback? onNavigateToCatalog;
  final VoidCallback? onNavigateToThread;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _searchQuery = '';
  String _settingsFilter = '';
  bool _isClearingHistory = false;
  bool _isClearingCache = false;
  bool _isPruningMedia = false;
  bool _isSyncingSources = false;
  bool _isRegisteringSource = false;
  int _storageRefreshTick = 0;
  final TextEditingController _settingsSearchCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _muteCtrl = TextEditingController();
  final TextEditingController _highlightCtrl = TextEditingController();

  @override
  void dispose() {
    _settingsSearchCtrl.dispose();
    _searchCtrl.dispose();
    _muteCtrl.dispose();
    _highlightCtrl.dispose();
    super.dispose();
  }

  bool get _isHub => widget.destination == null;

  bool _showsDestination(SettingsDestination destination) {
    if (widget.destination != null) {
      return widget.destination == destination;
    }
    // Hub: only expand destination bodies while searching.
    return _settingsFilter.isNotEmpty;
  }

  void _openDestination(SettingsDestination destination) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          destination: destination,
          onNavigateToCatalog: widget.onNavigateToCatalog,
          onNavigateToThread: widget.onNavigateToThread,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(pluginRegistryProvider);
    final plugins = registry.allPluginMetadata;
    final sources = ref.watch(sourcesProvider);
    final db = ref.watch(databaseProvider);
    final favorites = ref.watch(favoritesListProvider);
    final muted = ref.watch(mutedKeywordsProvider);
    final highlighted = ref.watch(highlightedKeywordsProvider);
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final downloadLocation = ref.watch(downloadLocationProvider);
    final history = db.getHistory(limit: 20);
    final trimmedQuery = _searchQuery.trim();
    final hits = trimmedQuery.isEmpty
        ? const []
        : db.searchPosts(trimmedQuery, limit: 25);

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        if (_isHub) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset(
                    'assets/icons/orbixa_compass_icon.png',
                    width: 48,
                    height: 48,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.explore_rounded, size: 40),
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
                      Text(
                        'Universal Read-Only Imageboard Browser & Media Archiver',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _settingsSearchCtrl,
            decoration: InputDecoration(
              hintText:
                  'Search settings (proxy, playback, keybindings, fallback...)',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _settingsFilter.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear settings search',
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _settingsSearchCtrl.clear();
                        setState(() => _settingsFilter = '');
                      },
                    )
                  : null,
              isDense: true,
            ),
            onChanged: (v) =>
                setState(() => _settingsFilter = v.trim().toLowerCase()),
          ),
          if (_settingsFilter.isEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Destinations',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Column(
              children: [
                for (final entry in [
                  SettingsDestination.privacy,
                  SettingsDestination.network,
                  SettingsDestination.sources,
                  SettingsDestination.playback,
                  SettingsDestination.about,
                  if (archivesEnabled) SettingsDestination.archives,
                ].indexed) ...[
                  if (entry.$1 > 0)
                    Divider(
                      height: 1,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 0),
                    leading: Icon(entry.$2.icon),
                    title: Text(entry.$2.title),
                    subtitle: Text(entry.$2.subtitle),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _openDestination(entry.$2),
                  ),
                ],
              ],
            ),
            if (!archivesEnabled) ...[
              const SizedBox(height: 8),
              Text(
                'Enable Archive Feature under Privacy to unlock Archives & Backup.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection(
              'privacy safety archive adblock easylist easyprivacy browser cache history download retention folder',
            )) ...[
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
                  subtitle: Text(
                    'Blocks ads and trackers in the in-app browser with ${UsBlocklistCatalog.summary}.',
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
                    value: _knownValue(
                      ref.watch(cacheRetentionDaysProvider),
                      const [7, 30, 90, 0],
                      30,
                    ),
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
                        db.pruneOldCachedData(retention: Duration(days: days));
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
                  title: const Text('Device folder'),
                  subtitle: Text(
                    downloadLocation != null
                        ? 'Optional copies go to ${downloadLocation.label}. Downloads stay in the app.'
                        : 'Downloads stay in the app.',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (downloadLocation != null)
                        IconButton(
                          tooltip: 'Clear device folder',
                          icon: const Icon(Icons.restart_alt_rounded),
                          onPressed: () async {
                            await ref
                                .read(downloadLocationProvider.notifier)
                                .resetToDefault();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Device folder cleared. Downloads stay in the app.',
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
                                'Folder set to "${picked.label}". Downloads stay in the app until you save a copy.',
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
              ],
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.about) &&
            _showSection(
              'appearance theme dark light black white reading',
            )) ...[
          const SizedBox(height: 16),
          Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reading Theme',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose a curated palette for catalog browsing and thread reading.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: OrbixaThemeMode.values.map((mode) {
                      final activeTheme = ref.watch(themeModeProvider);
                      final isSelected = activeTheme == mode;
                      final swatchColor = switch (mode) {
                        OrbixaThemeMode.dark => OrbixaTheme.amoled,
                        OrbixaThemeMode.light => OrbixaTheme.lightCanvas,
                      };
                      return ChoiceChip(
                        selected: isSelected,
                        avatar: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: swatchColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                          ),
                        ),
                        label: Text('${mode.label} • ${mode.subtitle}'),
                        onSelected: (_) {
                          ref.read(themeModeProvider.notifier).state = mode;
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection('storage dashboard prune sqlite quota files')) ...[
          const SizedBox(height: 16),
          Text(
            'Storage Dashboard',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _StorageDashboardCard(
            dbPath: ref.watch(databaseFilePathProvider),
            downloadsDir: ref.watch(downloadsDirectoryProvider),
            cacheDir: ref.watch(cacheDirectoryProvider),
            refreshTick: _storageRefreshTick,
            isPruning: _isPruningMedia,
            onPruneUnstarred: () async {
              final estimate = db.estimatePruneUnstarredMedia(
                olderThan: const Duration(days: 30),
              );
              if (estimate.count == 0) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No unstarred media older than 30 days.'),
                  ),
                );
                return;
              }
              final estMb = (estimate.totalBytes / (1024 * 1024))
                  .toStringAsFixed(1);
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Prune Unstarred Media?'),
                  content: Text(
                    'Removes ${estimate.count} unstarred media items • Frees $estMb MB',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Prune'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;

              setState(() => _isPruningMedia = true);
              try {
                final removedPaths = db.pruneUnstarredMediaFiles(
                  olderThan: const Duration(days: 30),
                );
                var deletedFiles = 0;
                for (final path in removedPaths) {
                  final f = File(path);
                  if (await f.exists()) {
                    await f.delete();
                    deletedFiles += 1;
                  }
                }
                ref.read(mediaFilesProvider.notifier).state = db
                    .getMediaFiles();
                if (!context.mounted) return;
                setState(() => _storageRefreshTick += 1);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Pruned ${removedPaths.length} unstarred media records ($deletedFiles files deleted).',
                    ),
                  ),
                );
              } finally {
                if (mounted) {
                  setState(() => _isPruningMedia = false);
                }
              }
            },
          ),
        ],
        if (archivesEnabled &&
            _showsDestination(SettingsDestination.archives) &&
            _showSection(
              'archives filename quota vault lru auto-archive video backup',
            )) ...[
          const SizedBox(height: 16),
          Text('Archives', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('Auto-Archive Watched Threads'),
                  subtitle: const Text(
                    'Automatically preserve favorited threads near bump limit.',
                  ),
                  value: ref.watch(autoArchiveWatchedProvider),
                  onChanged: (val) {
                    ref.read(autoArchiveWatchedProvider.notifier).state = val;
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.videocam_off_outlined),
                  title: const Text('Skip Heavy Videos (> 5 MB)'),
                  subtitle: const Text(
                    'Archive high-res images only and skip heavy WebM/MP4 files.',
                  ),
                  value: ref.watch(archiveSkipHeavyVideosProvider),
                  onChanged: (val) {
                    ref.read(archiveSkipHeavyVideosProvider.notifier).state =
                        val;
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline),
                  title: const Text('Archive Filename Template'),
                  subtitle: Text(
                    ref.watch(archiveFilenameTemplateProvider),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton(
                    onPressed: () => _editFilenameTemplate(context),
                    child: const Text('Edit'),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.data_usage_outlined),
                  title: const Text('Smart Storage Quota (LRU)'),
                  subtitle: const Text(
                    'Protects starred threads; prunes oldest unstarred media.',
                  ),
                  trailing: DropdownButton<int>(
                    value: _knownValue(
                      ref.watch(storageQuotaMbProvider),
                      const [1024, 2048, 5120, 10240, 0],
                      5120,
                    ),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 1024, child: Text('1 GB')),
                      DropdownMenuItem(value: 2048, child: Text('2 GB')),
                      DropdownMenuItem(value: 5120, child: Text('5 GB')),
                      DropdownMenuItem(value: 10240, child: Text('10 GB')),
                      DropdownMenuItem(value: 0, child: Text('Unlimited')),
                    ],
                    onChanged: (mb) {
                      if (mb == null) return;
                      ref.read(storageQuotaMbProvider.notifier).state = mb;
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_rounded),
                  title: const Text('Run LRU Quota Cleanup'),
                  trailing: TextButton(
                    onPressed: () => _runLruQuotaCleanup(db),
                    child: const Text('Run'),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.import_export_rounded),
                  title: const Text('Portable Vault Backup'),
                  subtitle: Text(
                    PlatformBridge.prefersSaveDialogForTextExport
                        ? 'Save or import a Vault JSON file (favorites, snapshots, preferences).'
                        : 'Share or import a Vault JSON file (favorites, snapshots, preferences).',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => _exportVault(db),
                        child: Text(
                          PlatformBridge.prefersSaveDialogForTextExport
                              ? 'Save'
                              : 'Share',
                        ),
                      ),
                      TextButton(
                        onPressed: () => _importVault(db),
                        child: const Text('Import'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection('search saved posts index titles filenames')) ...[
          const SizedBox(height: 16),
          Text(
            'Search saved posts',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search archived titles, posts, filenames...',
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
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection(
              'stealth ephemeral offline pin filter blur privacy discretion',
            )) ...[
          const SizedBox(height: 20),
          Text(
            'Discretion & Filtering',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Stealth Privacy Mode'),
                  subtitle: const Text(
                    'Blur thumbnails until hovered/tapped & mask app switcher',
                  ),
                  value: ref.watch(stealthPrivacyModeProvider),
                  onChanged: (v) =>
                      ref.read(stealthPrivacyModeProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Offline Mode'),
                  subtitle: const Text(
                    'Read saved boards, threads, and media without opening a connection',
                  ),
                  value: ref.watch(offlineOnlyProvider),
                  onChanged: (v) =>
                      ref.read(offlineOnlyProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Zero-Trace Ephemeral Mode'),
                  subtitle: const Text(
                    'Bypass SQLite history/cache writes & clear temp cache on exit',
                  ),
                  value: ref.watch(ephemeralModeProvider),
                  onChanged: (v) async {
                    ref.read(ephemeralModeProvider.notifier).state = v;
                    if (!v) {
                      ref.read(databaseProvider).clearHistoryAndSearch();
                      await clearOrbixaMediaCache(ref);
                    }
                  },
                ),
                SwitchListTile(
                  title: const Text('Auto-Dim Duplicate Thread Images'),
                  subtitle: const Text(
                    'Dim repeated reaction images using 64-bit dHash',
                  ),
                  value: ref.watch(dimDuplicatesInThreadProvider),
                  onChanged: (v) =>
                      ref.read(dimDuplicatesInThreadProvider.notifier).state =
                          v,
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: Text(
                    ref.watch(stealthPinHashProvider) != null
                        ? 'Privacy PIN Enabled'
                        : 'Set Privacy PIN Lock',
                  ),
                  subtitle: const Text('Require a PIN before revealing Orbixa'),
                  trailing: ref.watch(stealthPinHashProvider) != null
                      ? TextButton(
                          onPressed: () {
                            ref.read(stealthPinHashProvider.notifier).state =
                                null;
                          },
                          child: const Text('Clear PIN'),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final ctrl = TextEditingController();
                    final pin = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Set Privacy PIN'),
                        content: TextField(
                          controller: ctrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Enter PIN',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                Navigator.of(ctx).pop(ctrl.text.trim()),
                            child: const Text('Save PIN'),
                          ),
                        ],
                      ),
                    );
                    if (pin != null && pin.isNotEmpty) {
                      final digest = sha256
                          .convert(utf8.encode(pin))
                          .toString();
                      ref.read(stealthPinHashProvider.notifier).state = digest;
                      ref
                              .read(stealthLockAuthenticatedProvider.notifier)
                              .state =
                          true;
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.filter_alt_outlined),
                  title: const Text('Regex & Hash Filter Manager'),
                  subtitle: Text(
                    '${ref.watch(filterRulesProvider).length} rule(s) configured',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FilterRulesScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.network) &&
            (_settingsFilter.isEmpty ||
                'network proxy dns doh encrypted fallback archives downloads bandwidth wifi cellular'
                    .contains(_settingsFilter))) ...[
          const SizedBox(height: 20),
          _SectionHeaderWithReset(
            title: 'Network, Proxy & Fallback Archives',
            isModified:
                ref.watch(maxConcurrentDownloadsProvider) != 3 ||
                ref.watch(wifiOnlyArchivingProvider) ||
                ref.watch(thumbnailsOnlyOnCellularProvider) ||
                ref.watch(proxyEnabledProvider) ||
                !ref.watch(encryptedDnsEnabledProvider) ||
                ref.watch(encryptedDnsProviderIdProvider) != 'cloudflare' ||
                !ref.watch(encryptedDnsFallbackProvider),
            onReset: () {
              ref.read(archiveFallbackChainProvider.notifier).state = const [
                'https://desuarchive.org',
                'https://archive.4plebs.org',
                'https://warosu.org',
              ];
              ref.read(maxConcurrentDownloadsProvider.notifier).state = 3;
              ref.read(wifiOnlyArchivingProvider.notifier).state = false;
              ref.read(thumbnailsOnlyOnCellularProvider.notifier).state = false;
              ref.read(proxyEnabledProvider.notifier).state = false;
              ref.read(proxyTypeProvider.notifier).state = 'http';
              ref.read(proxyHostProvider.notifier).state = '';
              ref.read(proxyPortProvider.notifier).state = 8080;
              ref.read(encryptedDnsEnabledProvider.notifier).state = true;
              ref.read(encryptedDnsProviderIdProvider.notifier).state =
                  'cloudflare';
              ref.read(encryptedDnsFallbackProvider.notifier).state = true;
            },
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: const Text('Dead-Thread Archive Fallback Chain'),
                  subtitle: Text(
                    ref.watch(archiveFallbackChainProvider).join(' → '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () async {
                    final ctrl = TextEditingController(
                      text: ref.read(archiveFallbackChainProvider).join(', '),
                    );
                    final updated = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Archive Fallback Chain'),
                        content: TextField(
                          controller: ctrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Comma-separated base URLs',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    if (updated != null) {
                      ref
                          .read(archiveFallbackChainProvider.notifier)
                          .state = updated
                          .split(',')
                          .map((s) => s.trim())
                          .where((s) => s.isNotEmpty)
                          .toList();
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.dns_outlined),
                  title: const Text('Encrypted DNS (DoH)'),
                  subtitle: Text(
                    ref.watch(encryptedDnsEnabledProvider)
                        ? 'Lookups use ${ref.watch(encryptedDnsProviderIdProvider)} over HTTPS before IP pinning'
                        : 'Uses the OS DNS resolver (plaintext on most networks)',
                  ),
                  value: ref.watch(encryptedDnsEnabledProvider),
                  onChanged: (v) =>
                      ref.read(encryptedDnsEnabledProvider.notifier).state = v,
                ),
                if (ref.watch(encryptedDnsEnabledProvider)) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.cloud_outlined),
                    title: const Text('DoH Provider'),
                    trailing: DropdownButton<String>(
                      value: _knownValue(
                        ref.watch(encryptedDnsProviderIdProvider),
                        const ['cloudflare', 'quad9', 'google'],
                        'cloudflare',
                      ),
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(
                          value: 'cloudflare',
                          child: Text('Cloudflare'),
                        ),
                        DropdownMenuItem(value: 'quad9', child: Text('Quad9')),
                        DropdownMenuItem(
                          value: 'google',
                          child: Text('Google'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref
                                  .read(encryptedDnsProviderIdProvider.notifier)
                                  .state =
                              v;
                        }
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.restore_outlined),
                    title: const Text('Fall Back to System DNS'),
                    subtitle: const Text(
                      'If DoH fails, use the OS resolver so boards still load',
                    ),
                    value: ref.watch(encryptedDnsFallbackProvider),
                    onChanged: (v) =>
                        ref.read(encryptedDnsFallbackProvider.notifier).state =
                            v,
                  ),
                ],
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.speed_rounded),
                  title: const Text('Max Simultaneous Downloads'),
                  trailing: DropdownButton<int>(
                    value: _knownValue(
                      ref.watch(maxConcurrentDownloadsProvider),
                      const [1, 2, 3, 4, 5, 6],
                      3,
                    ),
                    underline: const SizedBox.shrink(),
                    items: [1, 2, 3, 4, 5, 6]
                        .map(
                          (n) => DropdownMenuItem(value: n, child: Text('$n')),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        ref
                                .read(maxConcurrentDownloadsProvider.notifier)
                                .state =
                            v;
                      }
                    },
                  ),
                ),
                SwitchListTile(
                  title: const Text('Wi-Fi-Only Background Archiving'),
                  value: ref.watch(wifiOnlyArchivingProvider),
                  onChanged: (v) =>
                      ref.read(wifiOnlyArchivingProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Thumbnails-Only on Cellular'),
                  value: ref.watch(thumbnailsOnlyOnCellularProvider),
                  onChanged: (v) =>
                      ref
                              .read(thumbnailsOnlyOnCellularProvider.notifier)
                              .state =
                          v,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Built-In HTTP / SOCKS5 Proxy'),
                  subtitle: Text(
                    ref.watch(proxyEnabledProvider)
                        ? '${ref.watch(proxyTypeProvider).toUpperCase()} • ${ref.watch(proxyHostProvider)}:${ref.watch(proxyPortProvider)} — DNS pinning skipped; this proxy is trusted'
                        : 'Direct connection (DNS-pinned; system proxies bypassed)',
                  ),
                  value: ref.watch(proxyEnabledProvider),
                  onChanged: (v) =>
                      ref.read(proxyEnabledProvider.notifier).state = v,
                ),
                if (ref.watch(proxyEnabledProvider)) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'API and downloads use this proxy instead of DNS-pinned sockets. DoH still goes direct to resolver IPs; WebView and video resolve outside Dart DoH after preflight.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.settings_ethernet_rounded),
                    title: const Text('Configure Proxy Host & Port'),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final hostCtrl = TextEditingController(
                        text: ref.read(proxyHostProvider),
                      );
                      final portCtrl = TextEditingController(
                        text: '${ref.read(proxyPortProvider)}',
                      );
                      var type = _knownValue(
                        ref.read(proxyTypeProvider),
                        const ['http', 'socks5'],
                        'http',
                      );
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => StatefulBuilder(
                          builder: (ctx, setDialogState) => AlertDialog(
                            title: const Text('Proxy Configuration'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DropdownButtonFormField<String>(
                                  value: type,
                                  decoration: const InputDecoration(
                                    labelText: 'Proxy Type',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'http',
                                      child: Text('HTTP'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'socks5',
                                      child: Text('SOCKS5'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setDialogState(() => type = v);
                                    }
                                  },
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: hostCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Host (e.g. 127.0.0.1)',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: portCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Port (e.g. 8080)',
                                  ),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: const Text('Save'),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (saved == true) {
                        ref.read(proxyTypeProvider.notifier).state = type;
                        ref.read(proxyHostProvider.notifier).state = hostCtrl
                            .text
                            .trim();
                        ref.read(proxyPortProvider.notifier).state =
                            int.tryParse(portCtrl.text.trim()) ?? 8080;
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.playback) &&
            (_settingsFilter.isEmpty ||
                'playback decoding loop hardware splooge keybindings shortcuts swipe gestures'
                    .contains(_settingsFilter))) ...[
          const SizedBox(height: 20),
          _SectionHeaderWithReset(
            title: 'Playback, Keybindings & Swipe Gestures',
            isModified:
                !ref.watch(videoAutoLoopProvider) ||
                ref.watch(sploogeModeProvider) ||
                !ref.watch(videoHardwareDecodeProvider) ||
                !ref.watch(animatedCatalogThumbnailsProvider) ||
                ref.watch(catalogSwipeLeftActionProvider) != 'archive' ||
                ref.watch(catalogSwipeRightActionProvider) != 'hide',
            onReset: () {
              ref.read(videoAutoLoopProvider.notifier).state = true;
              ref.read(sploogeModeProvider.notifier).state = false;
              ref.read(videoHardwareDecodeProvider.notifier).state = true;
              ref.read(animatedCatalogThumbnailsProvider.notifier).state = true;
              ref.read(customKeybindingsProvider.notifier).state =
                  kDefaultKeybindings;
              ref.read(catalogSwipeLeftActionProvider.notifier).state =
                  'archive';
              ref.read(catalogSwipeRightActionProvider.notifier).state = 'hide';
            },
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Auto-Loop Videos'),
                  value: ref.watch(videoAutoLoopProvider),
                  onChanged: (v) =>
                      ref.read(videoAutoLoopProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Splooge Mode'),
                  subtitle: const Text(
                    'When a video finishes, scroll to the next video.',
                  ),
                  value: ref.watch(sploogeModeProvider),
                  onChanged: (v) =>
                      ref.read(sploogeModeProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Hardware Video Decoding'),
                  value: ref.watch(videoHardwareDecodeProvider),
                  onChanged: (v) =>
                      ref.read(videoHardwareDecodeProvider.notifier).state = v,
                ),
                SwitchListTile(
                  title: const Text('Animated Catalog Thumbnails'),
                  value: ref.watch(animatedCatalogThumbnailsProvider),
                  onChanged: (v) =>
                      ref
                              .read(animatedCatalogThumbnailsProvider.notifier)
                              .state =
                          v,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.keyboard_outlined),
                  title: const Text('Custom Desktop Keybindings'),
                  subtitle: Text(
                    ref
                        .watch(customKeybindingsProvider)
                        .entries
                        .map((e) => '${e.key}: ${e.value}')
                        .join(' • '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () async {
                    final current = ref.read(customKeybindingsProvider);
                    final ctrls = {
                      for (final e in current.entries)
                        e.key: TextEditingController(text: e.value),
                    };
                    final saved = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Remap Keyboard Shortcuts'),
                        content: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: ctrls.entries.map((entry) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: TextField(
                                  controller: entry.value,
                                  decoration: InputDecoration(
                                    labelText: entry.key,
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    if (saved == true) {
                      ref.read(customKeybindingsProvider.notifier).state = {
                        for (final e in ctrls.entries)
                          e.key: e.value.text.trim().isEmpty
                              ? (kDefaultKeybindings[e.key] ?? 'j')
                              : e.value.text.trim().toLowerCase(),
                      };
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.swipe_left_outlined),
                  title: const Text('Swipe Left on Catalog Card'),
                  trailing: DropdownButton<String>(
                    value: _knownValue(
                      ref.watch(catalogSwipeLeftActionProvider),
                      const ['archive', 'hide', 'favorite', 'none'],
                      'archive',
                    ),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                        value: 'archive',
                        child: Text('Archive'),
                      ),
                      DropdownMenuItem(value: 'hide', child: Text('Hide')),
                      DropdownMenuItem(
                        value: 'favorite',
                        child: Text('Favorite'),
                      ),
                      DropdownMenuItem(value: 'none', child: Text('None')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        ref
                                .read(catalogSwipeLeftActionProvider.notifier)
                                .state =
                            v;
                      }
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.swipe_right_outlined),
                  title: const Text('Swipe Right on Catalog Card'),
                  trailing: DropdownButton<String>(
                    value: _knownValue(
                      ref.watch(catalogSwipeRightActionProvider),
                      const ['hide', 'archive', 'favorite', 'none'],
                      'hide',
                    ),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'hide', child: Text('Hide')),
                      DropdownMenuItem(
                        value: 'archive',
                        child: Text('Archive'),
                      ),
                      DropdownMenuItem(
                        value: 'favorite',
                        child: Text('Favorite'),
                      ),
                      DropdownMenuItem(value: 'none', child: Text('None')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        ref
                                .read(catalogSwipeRightActionProvider.notifier)
                                .state =
                            v;
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection('mute highlight keyword filter')) ...[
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
        ],
        if (_showsDestination(SettingsDestination.sources) &&
            _showSection(
              'plugin source adapter sources imageboards sync add manual https ${sources.map((s) => '${s.name} ${s.baseUrl}').join(' ')} 420chan desuarchive',
            )) ...[
          const SizedBox(height: 20),
          Text('Sources', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _isRegisteringSource
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_link_rounded),
                  title: const Text('Add Manual HTTPS Source'),
                  subtitle: const Text(
                    'Verify and register a custom imageboard base URL',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _isRegisteringSource
                      ? null
                      : () => showRegisterManualSourceDialog(
                          context: context,
                          ref: ref,
                          onBusy: (busy) {
                            if (mounted) {
                              setState(() => _isRegisteringSource = busy);
                            }
                          },
                        ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: _isSyncingSources
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded),
                  title: const Text('Sync from imageboards.net'),
                  subtitle: Text(
                    '${sources.length} registered source${sources.length == 1 ? '' : 's'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _isSyncingSources
                      ? null
                      : () async {
                          setState(() => _isSyncingSources = true);
                          try {
                            await syncSourcesFromImageboardsNet(
                              context: context,
                              ref: ref,
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _isSyncingSources = false);
                            }
                          }
                        },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Installed Plugins (${plugins.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ...plugins.map((p) {
            final sites = DiscoveryService.conformingSources(
              pluginId: p.id,
              registered: sources,
            );
            return Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: Text('${p.name} (v${p.version})'),
                    subtitle: Text(p.description),
                    value: p.isEnabled,
                    onChanged: (val) => _setPluginEnabled(p.id, val),
                  ),
                  if (sites.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'No sites use this adapter yet.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            TextButton(
                              onPressed: _isRegisteringSource
                                  ? null
                                  : () => showRegisterManualSourceDialog(
                                      context: context,
                                      ref: ref,
                                      onBusy: (busy) {
                                        if (mounted) {
                                          setState(
                                            () => _isRegisteringSource = busy,
                                          );
                                        }
                                      },
                                    ),
                              child: const Text('Add source'),
                            ),
                            TextButton(
                              onPressed: _isSyncingSources
                                  ? null
                                  : () async {
                                      setState(() => _isSyncingSources = true);
                                      try {
                                        await syncSourcesFromImageboardsNet(
                                          context: context,
                                          ref: ref,
                                        );
                                      } finally {
                                        if (mounted) {
                                          setState(
                                            () => _isSyncingSources = false,
                                          );
                                        }
                                      }
                                    },
                              child: const Text('Sync directory'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ExpansionTile(
                      title: Text('Sites (${sites.length})'),
                      children: [
                        for (final site in sites)
                          SwitchListTile(
                            title: Text(site.name),
                            subtitle: Text(
                              Uri.tryParse(site.baseUrl)?.host ?? site.baseUrl,
                            ),
                            value: site.isEnabled,
                            onChanged: p.isEnabled
                                ? (val) => _setSiteEnabled(db, site, val)
                                : null,
                          ),
                      ],
                    ),
                ],
              ),
            );
          }),
        ],
        if (_showsDestination(SettingsDestination.about) &&
            _showSection('favorites saved bookmark star')) ...[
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
        ],
        if (_showsDestination(SettingsDestination.about) &&
            _showSection('history recent visited')) ...[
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
        if (_showsDestination(SettingsDestination.about) &&
            _showSection(
              'about version release testflight android onboarding welcome replay what\'s new changelog notes',
            )) ...[
          const SizedBox(height: 20),
          Text('About', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text('Orbixa ${ref.watch(appVersionProvider)}'),
                  subtitle: const Text(
                    'Light is white. Dark is black. Both use the reader palette on iOS and Android. Android installs from the signed GitHub Release APK and its SHA-256 file. iOS installs from TestFlight.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text("What's New"),
                  subtitle: const Text(
                    'Release notes from CHANGELOG for this version',
                  ),
                  onTap: () => showWhatsNewSheet(context, ref: ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.rocket_launch_outlined),
                  title: const Text('Replay Welcome & Onboarding'),
                  subtitle: const Text(
                    'Walk through the first-run setup again',
                  ),
                  onTap: () {
                    ref
                        .read(onboardingCompletedProvider.notifier)
                        .resetOnboarding();
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );

    final capped = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: list,
      ),
    );

    if (widget.destination != null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.destination!.title)),
        body: SafeArea(top: false, child: capped),
      );
    }

    return SafeArea(top: false, child: capped);
  }

  void _setPluginEnabled(String pluginId, bool enabled) {
    final disabled = {...ref.read(disabledPluginIdsProvider)};
    if (enabled) {
      disabled.remove(pluginId);
    } else {
      disabled.add(pluginId);
    }
    ref.read(disabledPluginIdsProvider.notifier).state = disabled.toList();
  }

  void _setSiteEnabled(OrbixaDatabase db, ImageboardSource site, bool enabled) {
    db.upsertSource(site.copyWith(isEnabled: enabled));
    final next = db.getSources();
    ref.read(sourcesProvider.notifier).state = next;
    final selected = ref.read(selectedSourceProvider);
    if (!enabled && selected?.id == site.id) {
      final registry = ref.read(pluginRegistryProvider);
      final fallback = next
          .where((s) => s.isEnabled && registry.isEnabled(s.pluginId))
          .firstOrNull;
      ref.read(selectedSourceProvider.notifier).state = fallback;
    }
  }

  bool _showSection(String keywords) {
    if (_settingsFilter.isEmpty) return true;
    return keywords.contains(_settingsFilter);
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

  Future<void> _editFilenameTemplate(BuildContext context) async {
    final ctrl = TextEditingController(
      text: ref.read(archiveFilenameTemplateProvider),
    );
    try {
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Archive Filename Template'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  hintText: kDefaultArchiveFilenameTemplate,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tokens: {source}, {board}, {thread_id}, {original_filename}, {ext}',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(ctx).pop(kDefaultArchiveFilenameTemplate),
              child: const Text('Reset'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (result != null && result.isNotEmpty) {
        ref.read(archiveFilenameTemplateProvider.notifier).state = result;
      }
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _runLruQuotaCleanup(OrbixaDatabase db) async {
    final quotaMb = ref.read(storageQuotaMbProvider);
    if (quotaMb <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Storage quota is set to Unlimited.')),
      );
      return;
    }
    final maxBytes = quotaMb * 1024 * 1024;
    final estimate = db.estimateMediaQuotaPruning(maxBytes: maxBytes);
    if (estimate.count == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Media storage is within the configured quota.'),
        ),
      );
      return;
    }
    final estMb = (estimate.totalBytes / (1024 * 1024)).toStringAsFixed(1);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enforce Storage Quota (LRU)?'),
        content: Text(
          'Removes ${estimate.count} unstarred media items • Frees $estMb MB',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clean Up'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final removed = db.enforceStorageQuotaLru(maxBytes: maxBytes);
    for (final path in removed) {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    }
    ref.read(mediaFilesProvider.notifier).state = db.getMediaFiles();
    if (!mounted) return;
    setState(() => _storageRefreshTick += 1);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Pruned ${removed.length} items to meet quota.')),
    );
  }

  Future<void> _exportVault(OrbixaDatabase db) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final jsonStr = const VaultService().exportVaultJson(
      database: db,
      prefs: prefs,
    );
    final bridge = ref.read(platformBridgeProvider);
    final outcome = await bridge.exportTextFile(
      filename: VaultService.suggestedExportFilename(),
      contents: jsonStr,
      mimeType: 'application/json',
    );
    if (!mounted) return;
    final message = switch (outcome) {
      TextFileExportResult.saved => 'Portable Vault saved to file.',
      TextFileExportResult.shared => 'Portable Vault ready to share.',
      TextFileExportResult.cancelled => null,
      TextFileExportResult.failed =>
        'Could not export Portable Vault to a file.',
    };
    if (message == null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _importVault(OrbixaDatabase db) async {
    try {
      final bridge = ref.read(platformBridgeProvider);
      final raw = await bridge.importTextFile();
      if (raw == null || raw.trim().isEmpty || !mounted) return;
      final prefs = ref.read(sharedPreferencesProvider);
      final res = await const VaultService().importVaultJson(
        raw,
        database: db,
        prefs: prefs,
      );
      ref.read(favoritesListProvider.notifier).state = db.getFavorites();
      ref.read(archiveSnapshotsProvider.notifier).state = db
          .getArchiveSnapshots();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${res.favoritesRestored} favorites, ${res.snapshotsRestored} snapshots, ${res.prefsRestored} settings.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Invalid Vault JSON: $e')));
    }
  }

  Future<void> _confirmAndClearHistory(OrbixaDatabase db) async {
    final impact = db.estimateClearHistoryAndSearch();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear History & Search Index?'),
        content: Text(
          'Removes ${impact.threadCount} cached threads & ${impact.postCount} indexed posts, plus browsing history and FTS5 index.',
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
          'Cached images, thumbnails, and videos will be deleted and re-fetched when viewed.',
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
      await clearOrbixaMediaCache(ref);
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

  void _leaveDestinationIfNeeded() {
    if (widget.destination == null) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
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
    _leaveDestinationIfNeeded();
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
    _leaveDestinationIfNeeded();
    widget.onNavigateToCatalog?.call();
  }
}

class _StorageDashboardCard extends StatefulWidget {
  const _StorageDashboardCard({
    required this.dbPath,
    required this.downloadsDir,
    required this.cacheDir,
    required this.refreshTick,
    required this.isPruning,
    required this.onPruneUnstarred,
  });

  final String dbPath;
  final String downloadsDir;
  final String cacheDir;
  final int refreshTick;
  final bool isPruning;
  final Future<void> Function() onPruneUnstarred;

  @override
  State<_StorageDashboardCard> createState() => _StorageDashboardCardState();
}

class _StorageDashboardCardState extends State<_StorageDashboardCard> {
  late Future<({int dbBytes, int mediaBytes})> _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = _computeStats();
  }

  @override
  void didUpdateWidget(covariant _StorageDashboardCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick ||
        oldWidget.dbPath != widget.dbPath ||
        oldWidget.downloadsDir != widget.downloadsDir ||
        oldWidget.cacheDir != widget.cacheDir) {
      _statsFuture = _computeStats();
    }
  }

  Future<({int dbBytes, int mediaBytes})> _computeStats() async {
    var dbBytes = 0;
    if (widget.dbPath.isNotEmpty) {
      for (final suffix in ['', '-wal', '-shm']) {
        final f = File('${widget.dbPath}$suffix');
        if (f.existsSync()) {
          dbBytes += f.lengthSync();
        }
      }
    }
    var mediaBytes = 0;
    for (final dirPath in {widget.downloadsDir, widget.cacheDir}) {
      final dir = Directory(dirPath);
      if (dir.existsSync()) {
        for (final entity in dir.listSync(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File) {
            mediaBytes += entity.lengthSync();
          }
        }
      }
    }
    return (dbBytes: dbBytes, mediaBytes: mediaBytes);
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: FutureBuilder<({int dbBytes, int mediaBytes})>(
          future: _statsFuture,
          builder: (context, snapshot) {
            final dbBytes = snapshot.data?.dbBytes ?? 0;
            final mediaBytes = snapshot.data?.mediaBytes ?? 0;
            final totalBytes = dbBytes + mediaBytes;
            final dbRatio = totalBytes > 0 ? dbBytes / totalBytes : 0.0;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _StorageMetricTile(
                        label: 'SQLite Database',
                        value: widget.dbPath.isEmpty && dbBytes == 0
                            ? 'In-Memory'
                            : _formatSize(dbBytes),
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StorageMetricTile(
                        label: 'Media & Cache',
                        value: _formatSize(mediaBytes),
                        color: colors.secondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: totalBytes > 0 ? dbRatio.clamp(0.02, 0.98) : 0.0,
                    minHeight: 8,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Cleanup rule: prune unstarred media older than 30 days.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: widget.isPruning
                          ? null
                          : () => widget.onPruneUnstarred(),
                      icon: widget.isPruning
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.cleaning_services_outlined,
                              size: 16,
                            ),
                      label: const Text('Prune 30d+'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StorageMetricTile extends StatelessWidget {
  const _StorageMetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _SectionHeaderWithReset extends StatelessWidget {
  const _SectionHeaderWithReset({
    required this.title,
    required this.isModified,
    required this.onReset,
  });

  final String title;
  final bool isModified;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        if (isModified)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Modified',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        TextButton(
          onPressed: onReset,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('Reset to Default'),
        ),
      ],
    );
  }
}
