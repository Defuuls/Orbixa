import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';

/// Initial 6-page welcome and onboarding experience for Orbixa.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.onCompleted});

  final VoidCallback? onCompleted;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _pageCount = 6;

  late final PageController _pageController;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    final target = page.clamp(0, _pageCount - 1);
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _nextPage() {
    if (_currentPage < _pageCount - 1) {
      _goToPage(_currentPage + 1);
    } else {
      widget.onCompleted?.call();
    }
  }

  void _previousPage() {
    if (_currentPage > 0) {
      _goToPage(_currentPage - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OrbixaTheme.deepVoid,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                if (_currentPage > 0)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: TextButton(
                        onPressed: () => widget.onCompleted?.call(),
                        child: const Text('Skip'),
                      ),
                    ),
                  ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) {
                      setState(() {
                        _currentPage = index;
                      });
                    },
                    children: [
                      _WelcomePage(
                        onGetStarted: () => _goToPage(1),
                        onSkip: () => widget.onCompleted?.call(),
                      ),
                      const _UniversalSourcesPage(),
                      const _PrivacySafetyPage(),
                      const _BrowserSetupPage(),
                      const _IconGuidePage(),
                      _OfflineArchivingPage(
                        onStartBrowsing: () => widget.onCompleted?.call(),
                      ),
                    ],
                  ),
                ),
                _BottomNavigationBar(
                  currentPage: _currentPage,
                  pageCount: _pageCount,
                  onBack: _currentPage > 0 ? _previousPage : null,
                  onNext: _nextPage,
                  onDotTap: _goToPage,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.onGetStarted, required this.onSkip});

  final VoidCallback onGetStarted;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: OrbixaTheme.plumSurface,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: OrbixaTheme.celestialGold.withValues(alpha: 0.35),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: OrbixaTheme.celestialGold.withValues(alpha: 0.14),
                    blurRadius: 28,
                    spreadRadius: 2,
                  ),
                ],
              ),
              padding: const EdgeInsets.all(14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.asset(
                  'assets/icons/orbixa_compass_icon.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.explore,
                    size: 64,
                    color: OrbixaTheme.celestialGold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Orbixa',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: OrbixaTheme.starlightText,
                fontSize: 34,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Chart every board. Preserve every thread.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: OrbixaTheme.lavenderMuted,
                fontSize: 16,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: OrbixaTheme.plumCard,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: OrbixaTheme.celestialGold.withValues(alpha: 0.4),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.visibility_outlined,
                    size: 16,
                    color: OrbixaTheme.celestialGold,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Read-Only Universal Browser',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: OrbixaTheme.celestialGold,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onGetStarted,
                style: FilledButton.styleFrom(
                  backgroundColor: OrbixaTheme.celestialGold,
                  foregroundColor: OrbixaTheme.deepVoid,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Get Started'),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onSkip,
              style: TextButton.styleFrom(
                foregroundColor: OrbixaTheme.lavenderMuted,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
              ),
              child: const Text('Skip'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UniversalSourcesPage extends ConsumerWidget {
  const _UniversalSourcesPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourcesProvider);
    final selectedSource = ref.watch(selectedSourceProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            icon: Icons.hub_outlined,
            title: 'Universal Sources',
            subtitle:
                'Plugin-driven adapters connect cleanly to 4chan, Vichan, Lynxchan, Futaba, and Textboards.',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [
              _EngineChip(label: '4chan'),
              _EngineChip(label: 'Vichan'),
              _EngineChip(label: 'Lynxchan'),
              _EngineChip(label: 'Futaba'),
              _EngineChip(label: 'Textboards'),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Choose your starting source',
            style: TextStyle(
              color: OrbixaTheme.starlightText,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          if (sources.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: OrbixaTheme.plumCard,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'No sources configured yet. You can add custom sources anytime in Discovery.',
                style: TextStyle(color: OrbixaTheme.lavenderMuted),
              ),
            )
          else
            ...sources.map((source) {
              final isSelected = selectedSource?.id == source.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SourceOptionTile(
                  source: source,
                  isSelected: isSelected,
                  onTap: () {
                    ref.read(selectedSourceProvider.notifier).state = source;
                  },
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _SourceOptionTile extends StatelessWidget {
  const _SourceOptionTile({
    required this.source,
    required this.isSelected,
    required this.onTap,
  });

  final ImageboardSource source;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? OrbixaTheme.plumCard : OrbixaTheme.plumSurface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? OrbixaTheme.celestialGold
                  : Theme.of(context).dividerColor,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected
                    ? OrbixaTheme.celestialGold
                    : OrbixaTheme.lavenderMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      style: const TextStyle(
                        color: OrbixaTheme.starlightText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${source.softwareType.name} • ${source.baseUrl}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: OrbixaTheme.lavenderMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacySafetyPage extends ConsumerStatefulWidget {
  const _PrivacySafetyPage();

  @override
  ConsumerState<_PrivacySafetyPage> createState() => _PrivacySafetyPageState();
}

class _PrivacySafetyPageState extends ConsumerState<_PrivacySafetyPage> {
  static const List<String> _suggestedKeywords = [
    'release',
    'update',
    'guide',
    'source',
  ];

  late final TextEditingController _keywordCtrl;

  @override
  void initState() {
    super.initState();
    _keywordCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _keywordCtrl.dispose();
    super.dispose();
  }

  void _addKeyword(String raw) {
    final kw = raw.trim();
    if (kw.isEmpty) return;
    final current = ref.read(highlightedKeywordsProvider);
    final exists = current.any((k) => k.toLowerCase() == kw.toLowerCase());
    if (!exists) {
      ref.read(highlightedKeywordsProvider.notifier).add(kw);
    }
    _keywordCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final showNsfw = ref.watch(showNsfwBoardsProvider);
    final highlighted = ref.watch(highlightedKeywordsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            icon: Icons.shield_outlined,
            title: 'Privacy & Safety',
            subtitle:
                'Configure board visibility, highlighted keywords, and built-in privacy protections.',
          ),
          const SizedBox(height: 18),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Show NSFW Boards',
                    style: TextStyle(
                      color: OrbixaTheme.starlightText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Include adult boards in board lists and search.',
                    style: TextStyle(color: OrbixaTheme.lavenderMuted),
                  ),
                  value: showNsfw,
                  onChanged: (value) {
                    ref.read(showNsfwBoardsProvider.notifier).state = value;
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Highlighted Keywords',
                    style: TextStyle(
                      color: OrbixaTheme.starlightText,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Highlight matching words in threads and catalog previews.',
                    style: TextStyle(
                      color: OrbixaTheme.lavenderMuted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _keywordCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Add keyword to highlight...',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: _addKeyword,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () => _addKeyword(_keywordCtrl.text),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _suggestedKeywords.map((kw) {
                      final active = highlighted.any(
                        (k) => k.toLowerCase() == kw.toLowerCase(),
                      );
                      return FilterChip(
                        label: Text(kw),
                        selected: active,
                        onSelected: (selected) {
                          if (selected) {
                            _addKeyword(kw);
                          } else {
                            final match = highlighted
                                .where(
                                  (k) => k.toLowerCase() == kw.toLowerCase(),
                                )
                                .toList();
                            for (final item in match) {
                              ref
                                  .read(highlightedKeywordsProvider.notifier)
                                  .remove(item);
                            }
                          }
                        },
                      );
                    }).toList(),
                  ),
                  if (highlighted.isNotEmpty) ...[
                    const SizedBox(height: 10),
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
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _FeatureTile(
            icon: Icons.lock_outline,
            title: 'HTTPS-Only Transport',
            description:
                'All board, catalog, and media requests require encrypted TLS connections.',
          ),
          const SizedBox(height: 10),
          const _FeatureTile(
            icon: Icons.dns_outlined,
            title: 'DNS-Pinned SSRF Protection',
            description:
                'Resolves and validates public IPs before connecting to block private-network redirects.',
          ),
          const SizedBox(height: 10),
          const _FeatureTile(
            icon: Icons.visibility_off_outlined,
            title: 'Zero Telemetry',
            description:
                'No analytics, crash beacons, or third-party tracking. Your history stays local.',
          ),
        ],
      ),
    );
  }
}

class _BrowserSetupPage extends ConsumerStatefulWidget {
  const _BrowserSetupPage();

  @override
  ConsumerState<_BrowserSetupPage> createState() => _BrowserSetupPageState();
}

class _BrowserSetupPageState extends ConsumerState<_BrowserSetupPage> {
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const List<({String label, String url})> _presets = [
    (label: 'DuckDuckGo', url: 'https://duckduckgo.com'),
    (label: 'Wikipedia', url: 'https://en.wikipedia.org'),
    (label: '4chan', url: 'https://www.4chan.org'),
    (label: 'GitHub', url: 'https://github.com'),
  ];

  late final TextEditingController _urlController;
  String? _urlError;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(browserLastUrlProvider) ?? '',
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _selectStartUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      ref.read(browserLastUrlProvider.notifier).state = null;
      setState(() => _urlError = null);
      return;
    }
    final normalized =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null) {
      setState(() => _urlError = 'Enter a valid HTTP or HTTPS URL.');
      return;
    }
    try {
      _guard.validateRemoteUri(uri, allowHttp: true);
    } on PluginSecurityException {
      setState(() => _urlError = 'Only public HTTP/HTTPS URLs are allowed.');
      return;
    }
    ref.read(browserLastUrlProvider.notifier).state = uri.toString();
    _urlController.text = uri.toString();
    setState(() => _urlError = null);
  }

  @override
  Widget build(BuildContext context) {
    final adblockEnabled = ref.watch(browserAdblockEnabledProvider);
    final currentStartUrl = ref.watch(browserLastUrlProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            icon: Icons.public_outlined,
            title: 'Internal Browser',
            subtitle:
                'Configure Orbixa’s built-in browser with adblocking and persistent memory.',
          ),
          const SizedBox(height: 18),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              title: const Text(
                'Ad & Tracker Blocker',
                style: TextStyle(
                  color: OrbixaTheme.starlightText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Block ad, tracker, and telemetry requests in the in-app browser.',
                style: TextStyle(color: OrbixaTheme.lavenderMuted),
              ),
              value: adblockEnabled,
              onChanged: (value) {
                ref.read(browserAdblockEnabledProvider.notifier).state = value;
              },
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Default Start Page',
                    style: TextStyle(
                      color: OrbixaTheme.starlightText,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    currentStartUrl == null || currentStartUrl.isEmpty
                        ? 'Current: https://example.com (default)'
                        : 'Current: $currentStartUrl',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: OrbixaTheme.lavenderMuted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _presets.map((preset) {
                      final selected = currentStartUrl == preset.url;
                      return ChoiceChip(
                        label: Text(preset.label),
                        selected: selected,
                        onSelected: (_) => _selectStartUrl(preset.url),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _urlController,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'https://duckduckgo.com',
                            errorText: _urlError,
                            border: const OutlineInputBorder(),
                          ),
                          onSubmitted: _selectStartUrl,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => _selectStartUrl(_urlController.text),
                        child: const Text('Set'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const _FeatureTile(
            icon: Icons.history_rounded,
            title: 'Persistent Browser Memory',
            description:
                'Restores your last URL, scroll position, bookmarks, and history across restarts.',
          ),
          const SizedBox(height: 10),
          const _FeatureTile(
            icon: Icons.swipe_right_rounded,
            title: 'Universal Swipe-Back',
            description:
                'Swipe right from the edge or use the bottom bar to navigate back seamlessly.',
          ),
        ],
      ),
    );
  }
}

class _IconGuidePage extends StatelessWidget {
  const _IconGuidePage();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _PageHeader(
            icon: Icons.apps_rounded,
            title: 'Icon & Controls Guide',
            subtitle:
                'Quick reference for toolbar and action icons across Orbixa.',
          ),
          SizedBox(height: 16),
          _IconGuideSection(
            title: 'Navigation & Panes',
            items: [
              _IconGuideItem(
                icon: Icons.explore_outlined,
                label: 'Browse',
                description: 'Open Boards, Catalog, and Thread views.',
              ),
              _IconGuideItem(
                icon: Icons.photo_library_outlined,
                label: 'Media & Library',
                description: 'Access Local Media, Archives, and Downloads.',
              ),
              _IconGuideItem(
                icon: Icons.public_outlined,
                label: 'Internal Browser',
                description:
                    'Open detected links in-app with adblocking and memory.',
              ),
              _IconGuideItem(
                icon: Icons.inventory_2_outlined,
                label: 'Archives',
                description: 'Browse or capture offline thread snapshots.',
              ),
              _IconGuideItem(
                icon: Icons.download_outlined,
                label: 'Downloads',
                description: 'Monitor queued, active, and completed files.',
              ),
              _IconGuideItem(
                icon: Icons.settings_outlined,
                label: 'Settings',
                description: 'Manage sources, storage, and privacy options.',
              ),
              _IconGuideItem(
                icon: Icons.view_sidebar_rounded,
                label: 'Toggle Sidebars',
                description:
                    'Show or collapse Boards and Catalog panes on tablet.',
              ),
            ],
          ),
          SizedBox(height: 12),
          _IconGuideSection(
            title: 'Boards & Catalog',
            items: [
              _IconGuideItem(
                icon: Icons.sync_rounded,
                label: 'Refresh',
                description: 'Reload the board list or catalog threads.',
              ),
              _IconGuideItem(
                icon: Icons.add_link_rounded,
                label: 'Add Custom Source',
                description: 'Connect an external imageboard or archive URL.',
              ),
              _IconGuideItem(
                icon: Icons.star_rounded,
                label: 'Star Board',
                description: 'Pin a board to your Starred Catalog feed.',
              ),
              _IconGuideItem(
                icon: Icons.view_agenda_rounded,
                label: 'Card Height',
                description: 'Switch between compact and full-height cards.',
              ),
              _IconGuideItem(
                icon: Icons.grid_view_rounded,
                label: 'Grid / List View',
                description: 'Toggle between catalog grid and list layouts.',
              ),
              _IconGuideItem(
                icon: Icons.visibility_off_outlined,
                label: 'Hidden Threads',
                description: 'Hide a thread or restore hidden threads.',
              ),
              _IconGuideItem(
                icon: Icons.push_pin_rounded,
                label: 'Sticky / Locked',
                description:
                    'Pin badge (Sticky) or lock badge (Closed thread).',
              ),
            ],
          ),
          SizedBox(height: 12),
          _IconGuideSection(
            title: 'Threads & Posts',
            items: [
              _IconGuideItem(
                icon: Icons.vertical_align_top_rounded,
                label: 'Jump to Top / Bottom',
                description: 'Scroll to OP or the latest reply in a thread.',
              ),
              _IconGuideItem(
                icon: Icons.sync_disabled_rounded,
                label: 'Auto-Refresh',
                description: 'Toggle automatic polling for new replies.',
              ),
              _IconGuideItem(
                icon: Icons.bookmark_add_outlined,
                label: 'Bookmark Thread',
                description: 'Save or remove a thread from Favorites.',
              ),
              _IconGuideItem(
                icon: Icons.archive_outlined,
                label: 'Archive Snapshot',
                description: 'Save a permanent offline copy of the thread.',
              ),
              _IconGuideItem(
                icon: Icons.download_for_offline_outlined,
                label: 'Download All Media',
                description: 'Queue every image and video in the thread.',
              ),
              _IconGuideItem(
                icon: Icons.more_vert_rounded,
                label: 'More Actions',
                description: 'Open thread or post menu (hide, copy, filter).',
              ),
            ],
          ),
          SizedBox(height: 12),
          _IconGuideSection(
            title: 'Media, Video & Storage',
            items: [
              _IconGuideItem(
                icon: Icons.info_outline,
                label: 'Media Metadata',
                description: 'Inspect MIME type, dimensions, and file size.',
              ),
              _IconGuideItem(
                icon: Icons.ios_share_rounded,
                label: 'Export to Photos',
                description: 'Save a downloaded item to your device gallery.',
              ),
              _IconGuideItem(
                icon: Icons.download_rounded,
                label: 'Download File',
                description: 'Save the viewed image or video locally.',
              ),
              _IconGuideItem(
                icon: Icons.play_arrow_rounded,
                label: 'Play / Pause',
                description: 'Control video playback or download queue items.',
              ),
              _IconGuideItem(
                icon: Icons.volume_off_rounded,
                label: 'Mute / Loop',
                description: 'Toggle video audio or continuous repeat.',
              ),
              _IconGuideItem(
                icon: Icons.folder_open_outlined,
                label: 'Download Location',
                description:
                    'Pick a custom save folder or reset to App Storage.',
              ),
              _IconGuideItem(
                icon: Icons.delete_outline_rounded,
                label: 'Delete / Copy',
                description: 'Remove local files or copy archived post text.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IconGuideItem {
  const _IconGuideItem({
    required this.icon,
    required this.label,
    required this.description,
  });

  final IconData icon;
  final String label;
  final String description;
}

class _IconGuideSection extends StatelessWidget {
  const _IconGuideSection({required this.title, required this.items});

  final String title;
  final List<_IconGuideItem> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OrbixaTheme.plumSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: OrbixaTheme.celestialGold,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: OrbixaTheme.plumCard,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    items[i].icon,
                    size: 17,
                    color: OrbixaTheme.celestialGold,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        items[i].label,
                        style: const TextStyle(
                          color: OrbixaTheme.starlightText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        items[i].description,
                        style: const TextStyle(
                          color: OrbixaTheme.lavenderMuted,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OfflineArchivingPage extends StatelessWidget {
  const _OfflineArchivingPage({required this.onStartBrowsing});

  final VoidCallback onStartBrowsing;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            icon: Icons.archive_outlined,
            title: 'Offline Archiving & Media',
            subtitle:
                'Keep threads and media accessible long after they prune from live boards.',
          ),
          const SizedBox(height: 18),
          const _FeatureTile(
            icon: Icons.manage_search_rounded,
            title: 'SQLite FTS5 Full-Text Search',
            description:
                'Instantly search across archived posts, subjects, and local thread history.',
          ),
          const SizedBox(height: 12),
          const _FeatureTile(
            icon: Icons.inventory_2_outlined,
            title: 'Immutable Thread Snapshots',
            description:
                'Preserve complete thread trees and attachments locally with FoolFuuka archive support.',
          ),
          const SizedBox(height: 12),
          const _FeatureTile(
            icon: Icons.play_circle_outline_rounded,
            title: 'Native libmpv Video Playback',
            description:
                'Hardware-accelerated WebM and MP4 playback with seamless looping and scrubbing.',
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onStartBrowsing,
              style: FilledButton.styleFrom(
                backgroundColor: OrbixaTheme.celestialGold,
                foregroundColor: OrbixaTheme.deepVoid,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.explore),
              label: const Text('Start Browsing'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: OrbixaTheme.plumCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: OrbixaTheme.celestialGold.withValues(alpha: 0.35),
            ),
          ),
          child: Icon(icon, color: OrbixaTheme.celestialGold, size: 22),
        ),
        const SizedBox(height: 14),
        Text(
          title,
          style: const TextStyle(
            color: OrbixaTheme.starlightText,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(
            color: OrbixaTheme.lavenderMuted,
            fontSize: 14,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _EngineChip extends StatelessWidget {
  const _EngineChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: OrbixaTheme.plumSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFF3E2D5C)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: OrbixaTheme.celestialGold,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OrbixaTheme.plumSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: OrbixaTheme.celestialGold, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: OrbixaTheme.starlightText,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    color: OrbixaTheme.lavenderMuted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomNavigationBar extends StatelessWidget {
  const _BottomNavigationBar({
    required this.currentPage,
    required this.pageCount,
    required this.onBack,
    required this.onNext,
    required this.onDotTap,
  });

  final int currentPage;
  final int pageCount;
  final VoidCallback? onBack;
  final VoidCallback onNext;
  final ValueChanged<int> onDotTap;

  @override
  Widget build(BuildContext context) {
    final isLastPage = currentPage == pageCount - 1;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF2B1C45))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: onBack != null
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TextButton.icon(
                        onPressed: onBack,
                        style: TextButton.styleFrom(
                          foregroundColor: OrbixaTheme.lavenderMuted,
                        ),
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: const Text('Back'),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(pageCount, (index) {
              final active = index == currentPage;
              return Semantics(
                label: 'Page ${index + 1} of $pageCount',
                button: true,
                selected: active,
                child: GestureDetector(
                  onTap: () => onDotTap(index),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 34,
                    height: 48,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: active ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: active
                              ? OrbixaTheme.celestialGold
                              : OrbixaTheme.lavenderMuted.withValues(
                                  alpha: 0.35,
                                ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: currentPage > 0
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TextButton(
                        onPressed: onNext,
                        style: TextButton.styleFrom(
                          foregroundColor: OrbixaTheme.celestialGold,
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(isLastPage ? 'Done' : 'Next'),
                            const SizedBox(width: 4),
                            Icon(
                              isLastPage ? Icons.check : Icons.arrow_forward,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}
