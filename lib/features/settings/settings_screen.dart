import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/format.dart';
import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../app/widgets/orbixa_logo.dart';
import '../../app/widgets/orbixa_splash.dart';
import '../../app/widgets/orbixa_status_view.dart';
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
    SettingsDestination.about => 'Appearance, version, and onboarding',
    SettingsDestination.archives =>
      'Auto-archive, quota, filename template, and Portable Vault',
  };

  IconData get icon => switch (this) {
    SettingsDestination.privacy => OrbixaIcons.shield,
    SettingsDestination.network => OrbixaIcons.dns,
    SettingsDestination.sources => OrbixaIcons.extension,
    SettingsDestination.playback => OrbixaIcons.playCircle,
    SettingsDestination.about => OrbixaIcons.info,
    SettingsDestination.archives => OrbixaIcons.archive,
  };
}

/// Settings, sources, content filters, storage, and archives.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.destination});

  /// When null, shows the Settings hub (destinations + search). When set, shows
  /// that destination's controls (typically pushed from the hub).
  final SettingsDestination? destination;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  String _settingsFilter = '';
  bool _isClearingHistory = false;
  bool _isClearingCache = false;
  bool _isPruningMedia = false;
  bool _isSyncingSources = false;
  bool _isRegisteringSource = false;
  int _storageRefreshTick = 0;
  final TextEditingController _settingsSearchCtrl = TextEditingController();
  final TextEditingController _muteCtrl = TextEditingController();
  final TextEditingController _highlightCtrl = TextEditingController();

  @override
  void dispose() {
    _settingsSearchCtrl.dispose();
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
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(destination: destination),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(pluginRegistryProvider);
    final plugins = registry.allPluginMetadata;
    final sources = ref.watch(sourcesProvider);
    final db = ref.watch(databaseProvider);
    final muted = ref.watch(mutedKeywordsProvider);
    final highlighted = ref.watch(highlightedKeywordsProvider);
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final downloadLocation = ref.watch(downloadLocationProvider);
    final library = ref.watch(libraryServiceProvider);

    final list = ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 32),
      children: [
        if (_isHub) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const OrbixaLogo(size: 60),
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
                          'Read-only imageboard reader',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: _gutter,
            child: TextField(
              controller: _settingsSearchCtrl,
              decoration: InputDecoration(
                hintText: 'Search settings',
                prefixIcon: const Icon(OrbixaIcons.search),
                suffixIcon: _settingsFilter.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear settings search',
                        icon: const Icon(OrbixaIcons.close),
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
          ),
          if (_settingsFilter.isEmpty) ...[
            _SectionTitle('Destinations'),
            Card(
              child: Column(
                children: [
                  for (final entry in [
                    SettingsDestination.privacy,
                    SettingsDestination.network,
                    SettingsDestination.sources,
                    SettingsDestination.playback,
                    SettingsDestination.about,
                    if (archivesEnabled) SettingsDestination.archives,
                  ].indexed) ...[
                    if (entry.$1 > 0) const Divider(height: 1),
                    ListTile(
                      leading: Icon(entry.$2.icon),
                      title: Text(entry.$2.title),
                      subtitle: Text(entry.$2.subtitle),
                      trailing: const Icon(OrbixaIcons.chevronRight),
                      onTap: () => _openDestination(entry.$2),
                    ),
                  ],
                ],
              ),
            ),
            if (!archivesEnabled) ...[
              const SizedBox(height: 8),
              Padding(
                padding: _gutter,
                child: Text(
                  'Enable Archive Feature under Privacy to unlock Archives & Backup.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection(
              'privacy safety archive adblock easylist easyprivacy browser cache history download retention folder',
            )) ...[
          _SectionTitle('Safety'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(OrbixaIcons.archive),
                  title: const Text('Enable Archive Feature'),
                  subtitle: const Text(
                    'Show Archives tab, offline thread snapshots, and external archive lookup.',
                  ),
                  value: archivesEnabled,
                  onChanged: (val) {
                    ref.read(archivesEnabledProvider.notifier).state = val;
                  },
                ),
              ],
            ),
          ),
          _SectionTitle('Browser'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(OrbixaIcons.shield),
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
                  leading: const Icon(OrbixaIcons.globe),
                  title: const Text('Open Internal Browser'),
                  subtitle: Text(
                    ref.watch(browserLastUrlProvider) ??
                        'Resume last page, bookmarks, and history',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const OrbixaBrowserScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          _SectionTitle('Storage'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(OrbixaIcons.autoDelete),
                  title: const Text('Cache & Search Retention'),
                  subtitle: Text(
                    '${db.indexedPostCount} cached posts • Bookmarked threads & snapshots are kept',
                  ),
                  trailing: DropdownButton<int>(
                    icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                        setState(() => _storageRefreshTick++);
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text(
                            days == 0
                                ? 'Cache retention set to Never'
                                : 'Cache retention set to $days days',
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.deleteSweep),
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
                  leading: const Icon(OrbixaIcons.folderOpen),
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
                          icon: const Icon(OrbixaIcons.restart),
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
                  leading: const Icon(OrbixaIcons.clean),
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
              'appearance theme device system automatic dark light amoled black white reading opening animation splash glow',
            )) ...[
          _SectionTitle('Appearance'),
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
                    'Device switches between dark and light when your device does.',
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
                      return ChoiceChip(
                        selected: isSelected,
                        avatar: Icon(switch (mode) {
                          OrbixaThemeMode.system => OrbixaIcons.themeAuto,
                          OrbixaThemeMode.dark => OrbixaIcons.darkMode,
                          OrbixaThemeMode.light => OrbixaIcons.lightMode,
                        }, size: 16),
                        label: Text('${mode.label} • ${mode.subtitle}'),
                        onSelected: (_) {
                          ref.read(themeModeProvider.notifier).state = mode;
                        },
                      );
                    }).toList(),
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Reading Text Size',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        '${(ref.watch(readingTextScaleProvider) * 100).round()}%',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: ref
                        .watch(readingTextScaleProvider)
                        .clamp(0.85, 1.35),
                    min: 0.85,
                    max: 1.35,
                    divisions: 10,
                    label:
                        '${(ref.watch(readingTextScaleProvider) * 100).round()}%',
                    onChanged: (v) =>
                        ref.read(readingTextScaleProvider.notifier).state = v,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Post Spacing',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    selectedIcon: const Icon(OrbixaIcons.check),
                    segments: const [
                      ButtonSegment(
                        value: 'comfortable',
                        label: Text('Comfortable'),
                      ),
                      ButtonSegment(value: 'compact', label: Text('Compact')),
                    ],
                    selected: {ref.watch(postSpacingModeProvider)},
                    onSelectionChanged: (s) {
                      if (s.isNotEmpty) {
                        ref.read(postSpacingModeProvider.notifier).state =
                            s.first;
                      }
                    },
                  ),
                  const Divider(height: 24),
                  Text(
                    'Opening Glow',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pick Lighter if the opening animation stutters. Changes show the next time Orbixa starts.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<SplashGlow>(
                    selectedIcon: const Icon(OrbixaIcons.check),
                    segments: [
                      for (final glow in SplashGlow.values)
                        ButtonSegment(value: glow, label: Text(glow.label)),
                    ],
                    selected: {ref.watch(splashGlowProvider)},
                    onSelectionChanged: (s) =>
                        ref.read(splashGlowProvider.notifier).state = s.first,
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_showsDestination(SettingsDestination.privacy) &&
            _showSection('storage dashboard prune sqlite quota files')) ...[
          _SectionTitle('Storage Dashboard'),
          _StorageDashboardCard(
            dbPath: ref.watch(databaseFilePathProvider),
            downloadsDir: ref.watch(downloadsDirectoryProvider),
            cacheDir: ref.watch(cacheDirectoryProvider),
            retentionDays: ref.watch(cacheRetentionDaysProvider),
            refreshTick: _storageRefreshTick,
            isPruning: _isPruningMedia,
            onPruneUnstarred: () async {
              final rawDays = ref.read(cacheRetentionDaysProvider);
              final pruneDays = rawDays > 0 ? rawDays : 30;
              final estimate = db.estimatePruneUnstarredMedia(
                olderThan: Duration(days: pruneDays),
              );
              if (estimate.count == 0) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text(
                      'No unstarred media older than $pruneDays days.',
                    ),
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
                  olderThan: Duration(days: pruneDays),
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
          _SectionTitle('Archives'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(OrbixaIcons.sparkle),
                  title: const Text('Auto-Archive Watched Threads'),
                  subtitle: const Text(
                    'Automatically preserve bookmarked threads near bump limit.',
                  ),
                  value: ref.watch(autoArchiveWatchedProvider),
                  onChanged: (val) {
                    ref.read(autoArchiveWatchedProvider.notifier).state = val;
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(OrbixaIcons.videoOff),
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
                  leading: const Icon(OrbixaIcons.rename),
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
                  leading: const Icon(OrbixaIcons.dataUsage),
                  title: const Text('Smart Storage Quota (LRU)'),
                  subtitle: const Text(
                    'Protects starred threads; prunes oldest unstarred media.',
                  ),
                  trailing: DropdownButton<int>(
                    icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                  leading: const Icon(OrbixaIcons.clean),
                  title: const Text('Run LRU Quota Cleanup'),
                  trailing: TextButton(
                    onPressed: () => _runLruQuotaCleanup(db),
                    child: const Text('Run'),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.importExport),
                  title: const Text('Portable Vault Backup'),
                  subtitle: Text(
                    PlatformBridge.prefersSaveDialogForTextExport
                        ? 'Save or import a Vault JSON file (bookmarks, starred boards, snapshots, preferences).'
                        : 'Share or import a Vault JSON file (bookmarks, starred boards, snapshots, preferences).',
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
            _showSection(
              'stealth ephemeral offline pin filter blur privacy discretion',
            )) ...[
          _SectionTitle('Discretion & Filtering'),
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
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Zero-Trace Ephemeral Mode'),
                  subtitle: const Text(
                    'Bypass SQLite history/cache writes & clear temp cache on exit',
                  ),
                  value: ref.watch(ephemeralModeProvider),
                  onChanged: (v) async {
                    if (v) {
                      ref.read(ephemeralModeProvider.notifier).state = true;
                      return;
                    }
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('End Ephemeral Session?'),
                        content: const Text(
                          'Turning off Zero-Trace Ephemeral Mode clears temporary browsing history, search index, and disk media cache.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('End & Clear'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                    ref.read(ephemeralModeProvider.notifier).state = false;
                    library.clearHistoryAndSearch();
                    await clearOrbixaMediaCache(ref);
                    if (mounted) {
                      setState(() => _storageRefreshTick++);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text(
                            'Ephemeral session ended · Temporary cache cleared',
                          ),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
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
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.lock),
                  title: Text(
                    ref.watch(stealthPinHashProvider) != null
                        ? 'Privacy PIN Enabled'
                        : 'Set Privacy PIN Lock',
                  ),
                  subtitle: const Text('Require a PIN before revealing Orbixa'),
                  trailing: ref.watch(stealthPinHashProvider) != null
                      ? TextButton(
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Clear Privacy PIN?'),
                                content: const Text(
                                  'Orbixa will no longer require a PIN on launch.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('Clear PIN'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !context.mounted) return;
                            ref.read(stealthPinHashProvider.notifier).state =
                                null;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                behavior: SnackBarBehavior.floating,
                                content: Text('Privacy PIN cleared'),
                              ),
                            );
                          },
                          child: const Text('Clear PIN'),
                        )
                      : const Icon(OrbixaIcons.chevronRight),
                  onTap: () async {
                    final ctrl = TextEditingController();
                    final confirmCtrl = TextEditingController();
                    String? errorText;
                    final pin = await showDialog<String>(
                      context: context,
                      builder: (ctx) => _DialogControllerScope(
                        controllers: [ctrl, confirmCtrl],
                        builder: (ctx) => StatefulBuilder(
                          builder: (ctx, setDialogState) => AlertDialog(
                            title: Text(
                              ref.read(stealthPinHashProvider) != null
                                  ? 'Change Privacy PIN'
                                  : 'Set Privacy PIN',
                            ),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextField(
                                  controller: ctrl,
                                  obscureText: true,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Enter PIN (min 4 digits)',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: confirmCtrl,
                                  obscureText: true,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: 'Confirm PIN',
                                    errorText: errorText,
                                  ),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () {
                                  final first = ctrl.text.trim();
                                  final second = confirmCtrl.text.trim();
                                  if (first.length < 4) {
                                    setDialogState(() {
                                      errorText =
                                          'PIN must be at least 4 characters';
                                    });
                                    return;
                                  }
                                  if (first != second) {
                                    setDialogState(() {
                                      errorText = 'PINs do not match';
                                    });
                                    return;
                                  }
                                  Navigator.of(ctx).pop(first);
                                },
                                child: const Text('Save PIN'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (pin != null && pin.isNotEmpty && context.mounted) {
                      final digest = sha256
                          .convert(utf8.encode(pin))
                          .toString();
                      ref.read(stealthPinHashProvider.notifier).state = digest;
                      ref
                              .read(stealthLockAuthenticatedProvider.notifier)
                              .state =
                          true;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text('Privacy PIN saved'),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.filter),
                  title: const Text('Regex & Hash Filter Manager'),
                  subtitle: Text(switch (ref
                      .watch(filterRulesProvider)
                      .length) {
                    1 => '1 rule configured',
                    final count => '$count rules configured',
                  }),
                  trailing: const Icon(OrbixaIcons.chevronRight),
                  onTap: () {
                    Navigator.of(context, rootNavigator: true).push(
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
            onReset: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Reset Network Settings?'),
                  content: const Text(
                    'Restores default fallback archives, proxy, and encrypted DNS settings.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;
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
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text('Network settings reset to defaults'),
                ),
              );
            },
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(OrbixaIcons.archive),
                  title: const Text('Dead-Thread Archive Fallback Chain'),
                  subtitle: Text(
                    ref.watch(archiveFallbackChainProvider).join(' → '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(OrbixaIcons.edit),
                  onTap: () async {
                    final ctrl = TextEditingController(
                      text: ref.read(archiveFallbackChainProvider).join(', '),
                    );
                    final updated = await showDialog<String>(
                      context: context,
                      builder: (ctx) => _DialogControllerScope(
                        controllers: [ctrl],
                        builder: (ctx) => AlertDialog(
                          title: const Text('Archive Fallback Chain'),
                          content: TextField(
                            controller: ctrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Comma-separated base URLs',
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
                      ),
                    );
                    if (updated != null && context.mounted) {
                      final chain = updated
                          .split(',')
                          .map((s) => s.trim())
                          .where((s) => s.isNotEmpty)
                          .toList();
                      ref.read(archiveFallbackChainProvider.notifier).state =
                          chain;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text(
                            chain.length == 1
                                ? 'Saved 1 archive fallback URL'
                                : 'Saved ${chain.length} archive fallback URLs',
                          ),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(OrbixaIcons.dns),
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
                    leading: const Icon(OrbixaIcons.cloud),
                    title: const Text('DoH Provider'),
                    trailing: DropdownButton<String>(
                      icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                    secondary: const Icon(OrbixaIcons.restore),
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
                  leading: const Icon(OrbixaIcons.speed),
                  title: const Text('Max Simultaneous Downloads'),
                  trailing: DropdownButton<int>(
                    icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'API and downloads use this proxy instead of DNS-pinned sockets. DoH still goes direct to resolver IPs; WebView and video resolve outside Dart DoH after preflight.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(OrbixaIcons.ethernet),
                    title: const Text('Configure Proxy Host & Port'),
                    trailing: const Icon(OrbixaIcons.edit),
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
                      String? errorText;
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => _DialogControllerScope(
                          controllers: [hostCtrl, portCtrl],
                          builder: (ctx) => StatefulBuilder(
                            builder: (ctx, setDialogState) => AlertDialog(
                              title: const Text('Proxy Configuration'),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DropdownButtonFormField<String>(
                                    icon: const Icon(
                                      OrbixaIcons.chevronDown,
                                      size: 18,
                                    ),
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
                                    decoration: InputDecoration(
                                      labelText: 'Port (1–65535)',
                                      errorText: errorText,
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
                                  onPressed: () {
                                    final parsedPort = int.tryParse(
                                      portCtrl.text.trim(),
                                    );
                                    if (parsedPort == null ||
                                        parsedPort < 1 ||
                                        parsedPort > 65535) {
                                      setDialogState(() {
                                        errorText =
                                            'Enter a valid port (1–65535)';
                                      });
                                      return;
                                    }
                                    Navigator.of(ctx).pop(true);
                                  },
                                  child: const Text('Save'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      if (saved == true && context.mounted) {
                        final host = hostCtrl.text.trim();
                        final port = int.parse(portCtrl.text.trim());
                        ref.read(proxyTypeProvider.notifier).state = type;
                        ref.read(proxyHostProvider.notifier).state = host;
                        ref.read(proxyPortProvider.notifier).state = port;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            content: Text(
                              host.isEmpty
                                  ? 'Saved proxy type (${type.toUpperCase()})'
                                  : 'Saved ${type.toUpperCase()} proxy $host:$port',
                            ),
                          ),
                        );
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
                'playback decoding loop hardware splooge keybindings shortcuts swipe gestures pencil hover squeeze barrel roll holding hand ipad'
                    .contains(_settingsFilter))) ...[
          _SectionHeaderWithReset(
            title: 'Playback, Keybindings & Swipe Gestures',
            isModified:
                !ref.watch(videoAutoLoopProvider) ||
                ref.watch(sploogeModeProvider) ||
                !ref.watch(videoHardwareDecodeProvider) ||
                !ref.watch(animatedCatalogThumbnailsProvider) ||
                ref.watch(catalogSwipeLeftActionProvider) != 'archive' ||
                ref.watch(catalogSwipeRightActionProvider) != 'hide',
            onReset: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Reset Playback Settings?'),
                  content: const Text(
                    'Restores default video playback, keybindings, and swipe gestures.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;
              ref.read(videoAutoLoopProvider.notifier).state = true;
              ref.read(sploogeModeProvider.notifier).state = false;
              ref.read(videoHardwareDecodeProvider.notifier).state = true;
              ref.read(animatedCatalogThumbnailsProvider.notifier).state = true;
              ref.read(customKeybindingsProvider.notifier).state =
                  kDefaultKeybindings;
              ref.read(catalogSwipeLeftActionProvider.notifier).state =
                  'archive';
              ref.read(catalogSwipeRightActionProvider.notifier).state = 'hide';
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text('Playback settings reset to defaults'),
                ),
              );
            },
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Auto-Loop Videos'),
                  value: ref.watch(videoAutoLoopProvider),
                  onChanged: (v) =>
                      ref.read(videoAutoLoopProvider.notifier).state = v,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Splooge Mode'),
                  subtitle: const Text(
                    'When a video finishes, scroll to the next video.',
                  ),
                  value: ref.watch(sploogeModeProvider),
                  onChanged: (v) =>
                      ref.read(sploogeModeProvider.notifier).state = v,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Hardware Video Decoding'),
                  value: ref.watch(videoHardwareDecodeProvider),
                  onChanged: (v) =>
                      ref.read(videoHardwareDecodeProvider.notifier).state = v,
                ),
                const Divider(height: 1),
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
                  leading: const Icon(OrbixaIcons.keyboard),
                  title: const Text('Custom Desktop Keybindings'),
                  subtitle: Text(
                    ref
                        .watch(customKeybindingsProvider)
                        .entries
                        .map((e) => '${_keybindingLabel(e.key)}: ${e.value}')
                        .join(' • '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(OrbixaIcons.edit),
                  onTap: () async {
                    final current = ref.read(customKeybindingsProvider);
                    final ctrls = {
                      for (final e in current.entries)
                        e.key: TextEditingController(text: e.value),
                    };
                    String? errorText;
                    final saved = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => _DialogControllerScope(
                        controllers: ctrls.values.toList(),
                        builder: (ctx) => StatefulBuilder(
                          builder: (ctx, setDialogState) => AlertDialog(
                            title: const Text('Remap Keyboard Shortcuts'),
                            content: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (errorText != null)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Text(
                                        errorText!,
                                        style: TextStyle(
                                          color: Theme.of(
                                            ctx,
                                          ).colorScheme.error,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  for (final entry in ctrls.entries)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: TextField(
                                        controller: entry.value,
                                        decoration: InputDecoration(
                                          labelText: entry.key,
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () {
                                  final values = ctrls.entries
                                      .map(
                                        (e) => e.value.text.trim().isEmpty
                                            ? (kDefaultKeybindings[e.key] ??
                                                  'j')
                                            : e.value.text.trim().toLowerCase(),
                                      )
                                      .toList();
                                  if (values.toSet().length != values.length) {
                                    setDialogState(() {
                                      errorText =
                                          'Each shortcut must use a unique key.';
                                    });
                                    return;
                                  }
                                  Navigator.of(ctx).pop(true);
                                },
                                child: const Text('Save'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (saved == true && context.mounted) {
                      ref.read(customKeybindingsProvider.notifier).state = {
                        for (final e in ctrls.entries)
                          e.key: e.value.text.trim().isEmpty
                              ? (kDefaultKeybindings[e.key] ?? 'j')
                              : e.value.text.trim().toLowerCase(),
                      };
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text('Keyboard shortcuts saved'),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(OrbixaIcons.swipeLeft),
                  title: const Text('Swipe Left on Catalog Card'),
                  trailing: DropdownButton<String>(
                    icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                        child: Text('Bookmark'),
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
                if (OrbixaTheme.showsApplePencilSettings) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(OrbixaIcons.menu),
                    title: const Text('Holding Hand'),
                    subtitle: const Text(
                      'Puts the iPad menu and thumb actions on that side.',
                    ),
                    trailing: DropdownButton<String>(
                      icon: const Icon(OrbixaIcons.chevronDown, size: 18),
                      value: _knownValue(
                        ref.watch(tabletHoldingHandProvider),
                        const ['left', 'right'],
                        'right',
                      ),
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'right', child: Text('Right')),
                        DropdownMenuItem(value: 'left', child: Text('Left')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref.read(tabletHoldingHandProvider.notifier).state =
                              v;
                        }
                      },
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('Pencil Hover Previews'),
                    subtitle: const Text(
                      'Shows the thread under a hovering Apple Pencil.',
                    ),
                    value: ref.watch(pencilHoverPreviewProvider),
                    onChanged: (v) =>
                        ref.read(pencilHoverPreviewProvider.notifier).state = v,
                  ),
                  ListTile(
                    title: const Text('Pencil Squeeze'),
                    trailing: DropdownButton<String>(
                      icon: const Icon(OrbixaIcons.chevronDown, size: 18),
                      value: _knownValue(
                        ref.watch(pencilSqueezeActionProvider),
                        const ['palette', 'bookmark', 'mediaOnly', 'refresh'],
                        'palette',
                      ),
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(
                          value: 'palette',
                          child: Text('Palette'),
                        ),
                        DropdownMenuItem(
                          value: 'bookmark',
                          child: Text('Bookmark'),
                        ),
                        DropdownMenuItem(
                          value: 'mediaOnly',
                          child: Text('Media only'),
                        ),
                        DropdownMenuItem(
                          value: 'refresh',
                          child: Text('Refresh'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref.read(pencilSqueezeActionProvider.notifier).state =
                              v;
                        }
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('Pencil Double-Tap'),
                    trailing: DropdownButton<String>(
                      icon: const Icon(OrbixaIcons.chevronDown, size: 18),
                      value: _knownValue(
                        ref.watch(pencilDoubleTapActionProvider),
                        const ['mediaOnly', 'bookmark', 'nextMedia', 'jumpTop'],
                        'mediaOnly',
                      ),
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(
                          value: 'mediaOnly',
                          child: Text('Media only'),
                        ),
                        DropdownMenuItem(
                          value: 'bookmark',
                          child: Text('Bookmark'),
                        ),
                        DropdownMenuItem(
                          value: 'nextMedia',
                          child: Text('Open media'),
                        ),
                        DropdownMenuItem(
                          value: 'jumpTop',
                          child: Text('Jump to top'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref
                                  .read(pencilDoubleTapActionProvider.notifier)
                                  .state =
                              v;
                        }
                      },
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('Pencil Barrel Roll'),
                    subtitle: const Text(
                      'Roll the Pencil to turn the open image.',
                    ),
                    value: ref.watch(pencilBarrelRollProvider),
                    onChanged: (v) =>
                        ref.read(pencilBarrelRollProvider.notifier).state = v,
                  ),
                  SwitchListTile(
                    title: const Text('Pencil Haptics'),
                    value: ref.watch(pencilHapticsProvider),
                    onChanged: (v) =>
                        ref.read(pencilHapticsProvider.notifier).state = v,
                  ),
                ],
                ListTile(
                  leading: const Icon(OrbixaIcons.swipeRight),
                  title: const Text('Swipe Right on Catalog Card'),
                  trailing: DropdownButton<String>(
                    icon: const Icon(OrbixaIcons.chevronDown, size: 18),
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
                        child: Text('Bookmark'),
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
          _SectionTitle('Content Filtering (Muted Keywords)'),
          Padding(
            padding: _gutter,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _muteCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Hide matching threads',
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
          ),
          if (muted.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: _gutter,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: muted
                    .map(
                      (kw) => InputChip(
                        deleteIcon: const Icon(OrbixaIcons.close),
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
            ),
          ],
          _SectionTitle('Highlighted Keywords (${highlighted.length})'),
          Padding(
            padding: _gutter,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _highlightCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Highlight in posts',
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
          ),
          if (highlighted.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: _gutter,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: highlighted
                    .map(
                      (kw) => InputChip(
                        deleteIcon: const Icon(OrbixaIcons.close),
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
            ),
          ],
        ],
        if (_showsDestination(SettingsDestination.sources) &&
            _showSection(
              'plugin source adapter sources imageboards sync add manual https ${sources.map((s) => '${s.name} ${s.baseUrl}').join(' ')} 420chan desuarchive',
            )) ...[
          _SectionTitle('Sources'),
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
                      : const Icon(OrbixaIcons.addLink),
                  title: const Text('Add Manual HTTPS Source'),
                  subtitle: const Text(
                    'Verify and register a custom imageboard base URL',
                  ),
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
                      : const Icon(OrbixaIcons.sync),
                  title: const Text('Sync from imageboards.net'),
                  subtitle: Text(
                    '${sources.length} registered source${sources.length == 1 ? '' : 's'}',
                  ),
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
          _SectionTitle('Installed Plugins (${plugins.length})'),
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
            _showSection(
              'about version release testflight android onboarding welcome replay what\'s new changelog notes',
            )) ...[
          _SectionTitle('About'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(OrbixaIcons.info),
                  title: Text('Orbixa ${ref.watch(appVersionProvider)}'),
                  subtitle: const Text(
                    'Dark is true black. Light is white with cool gray, on iOS and Android. Android installs from the signed GitHub Release APK and its SHA-256 file. iOS installs from TestFlight.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.sparkle),
                  title: const Text("What's New"),
                  subtitle: const Text(
                    'Release notes from CHANGELOG for this version',
                  ),
                  onTap: () => showWhatsNewSheet(context, ref: ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(OrbixaIcons.rocket),
                  title: const Text('Replay Welcome & Onboarding'),
                  subtitle: const Text(
                    'Walk through the first-run setup again',
                  ),
                  onTap: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Replay Welcome & Onboarding?'),
                        content: const Text(
                          'Returns to the first-run setup walkthrough. Your bookmarks and settings stay intact.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Replay'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                    if (widget.destination != null &&
                        Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                    ref
                        .read(onboardingCompletedProvider.notifier)
                        .resetOnboarding();
                  },
                ),
              ],
            ),
          ),
        ],
        if (_isHub &&
            _settingsFilter.isNotEmpty &&
            !_hasAnySearchMatch(archivesEnabled: archivesEnabled))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: OrbixaStatusView(
              icon: OrbixaIcons.searchOff,
              title: 'No matching settings',
              message: 'No settings match "$_settingsFilter".',
              actionLabel: 'Clear search',
              onAction: () {
                _settingsSearchCtrl.clear();
                setState(() => _settingsFilter = '');
              },
            ),
          ),
      ],
    );

    final capped = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Theme(
          // Groups are flat hairline rows.
          data: Theme.of(context).copyWith(
            cardTheme: const CardThemeData(
              color: Colors.transparent,
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(),
            ),
          ),
          child: list,
        ),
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

  bool _hasAnySearchMatch({required bool archivesEnabled}) {
    const sections = [
      'privacy safety archive adblock easylist easyprivacy browser cache history download retention folder',
      'appearance theme dark light oled white reading text size scale spacing compact comfortable',
      'storage database media cache cleanup dashboard',
      'discretion privacy stealth offline ephemeral zero-trace duplicate dhash pin lock filter regex hash',
      'network proxy dns doh encrypted fallback archives downloads bandwidth wifi cellular',
      'playback decoding loop hardware splooge keybindings shortcuts swipe gestures',
      'muted keywords content filtering blocklist',
      'highlighted keywords watchlist alerts',
      'sources plugins sites adapters imageboards custom https',
      'about version release testflight android onboarding welcome replay what\'s new changelog notes',
    ];
    if (sections.any(_showSection)) return true;
    if (archivesEnabled &&
        _showSection(
          'archives vault backup quota lru limit size template naming import export share save',
        )) {
      return true;
    }
    return false;
  }

  String _keybindingLabel(String key) => switch (key) {
    'nextPost' => 'Next Post',
    'prevPost' => 'Previous Post',
    'previewMedia' => 'Open Media',
    'pinMedia' => 'Pin Media',
    'archiveThread' => 'Archive Thread',
    'bookmarkThread' => 'Bookmark Thread',
    'search' => 'Search',
    _ => key,
  };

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
      ref.read(libraryServiceProvider).reloadFavorites();
      ref.read(archiveSnapshotsProvider.notifier).state = db
          .getArchiveSnapshots();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${res.favoritesRestored} bookmarks and stars, ${res.snapshotsRestored} snapshots, ${res.prefsRestored} settings.',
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
      ref.read(libraryServiceProvider).clearHistoryAndSearch();
      ref.read(browserHistoryProvider.notifier).clear();
      ref.read(browserScrollPositionsProvider.notifier).clear();
      ref.read(browserLastUrlProvider.notifier).state = null;
      if (mounted) {
        setState(() => _storageRefreshTick++);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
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
            behavior: SnackBarBehavior.floating,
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
        setState(() => _storageRefreshTick++);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Cleared disk media cache'),
          ),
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
}

class _StorageDashboardCard extends StatefulWidget {
  const _StorageDashboardCard({
    required this.dbPath,
    required this.downloadsDir,
    required this.cacheDir,
    required this.retentionDays,
    required this.refreshTick,
    required this.isPruning,
    required this.onPruneUnstarred,
  });

  final String dbPath;
  final String downloadsDir;
  final String cacheDir;
  final int retentionDays;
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
                            : formatBytes(dbBytes),
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StorageMetricTile(
                        label: 'Media & Cache',
                        value: formatBytes(mediaBytes),
                        color: colors.tertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Semantics(
                  label: 'SQLite database vs media cache storage ratio',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: totalBytes > 0 ? dbRatio.clamp(0.02, 0.98) : 0.0,
                      minHeight: 8,
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      widget.retentionDays == 0
                          ? 'Cleanup rule: manual only (auto-prune off).'
                          : 'Cleanup rule: prune unstarred media older than ${widget.retentionDays} days.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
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
                          : const Icon(OrbixaIcons.clean, size: 16),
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

/// The space beside everything that is not a full-width row.
const _gutter = EdgeInsets.symmetric(horizontal: 16);

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          if (trailing.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: trailing),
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
    return _SectionTitle(
      title,
      trailing: [
        if (isModified)
          Container(
            margin: const EdgeInsets.only(right: 6),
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
        TextButton(onPressed: onReset, child: const Text('Reset to Default')),
      ],
    );
  }
}

class _DialogControllerScope extends StatefulWidget {
  const _DialogControllerScope({
    required this.controllers,
    required this.builder,
  });

  final List<TextEditingController> controllers;
  final WidgetBuilder builder;

  @override
  State<_DialogControllerScope> createState() => _DialogControllerScopeState();
}

class _DialogControllerScopeState extends State<_DialogControllerScope> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
