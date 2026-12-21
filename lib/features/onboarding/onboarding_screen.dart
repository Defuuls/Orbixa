import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';

/// Choice-only setup: source, reading, privacy, and the in-app browser.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.onCompleted});

  final VoidCallback? onCompleted;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _pageCount = 4;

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
      duration: const Duration(milliseconds: 220),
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
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: TextButton(
                      onPressed: () => widget.onCompleted?.call(),
                      child: Text('Skip'),
                    ),
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) {
                      setState(() => _currentPage = index);
                    },
                    children: const [
                      _SourcePage(),
                      _ReadingPage(),
                      _PrivacySafetyPage(),
                      _BrowserSetupPage(),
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

class _SourcePage extends ConsumerWidget {
  const _SourcePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registry = ref.watch(pluginRegistryProvider);
    final sources = ref
        .watch(sourcesProvider)
        .where((s) => registry.isEnabled(s.pluginId))
        .toList();
    final selectedSource = ref.watch(selectedSourceProvider);
    final archives = ref.watch(archivesEnabledProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            title: 'Sources',
            subtitle: 'Select every site to set up. They all stay available.',
          ),
          const SizedBox(height: 16),
          if (sources.isEmpty)
            Text(
              'No sources available.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...sources.map((source) {
              final isOpener = selectedSource?.id == source.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SourceOptionTile(
                  source: source,
                  isSelected: source.isEnabled,
                  opensFirst: isOpener && source.isEnabled,
                  onTap: () => _toggleSource(ref, source),
                ),
              );
            }),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Keep offline copies',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            value: archives,
            onChanged: (value) {
              ref.read(archivesEnabledProvider.notifier).state = value;
            },
          ),
        ],
      ),
    );
  }
}

void _toggleSource(WidgetRef ref, ImageboardSource source) {
  final db = ref.read(databaseProvider);
  final enabled = !source.isEnabled;
  db.upsertSource(source.copyWith(isEnabled: enabled));
  final next = db.getSources();
  ref.read(sourcesProvider.notifier).state = next;
  final registry = ref.read(pluginRegistryProvider);
  final usable = next
      .where((s) => s.isEnabled && registry.isEnabled(s.pluginId))
      .toList();
  final selected = ref.read(selectedSourceProvider);
  if (usable.isEmpty) {
    ref.read(selectedSourceProvider.notifier).state = null;
    return;
  }
  if (selected == null || !usable.any((s) => s.id == selected.id)) {
    ref.read(selectedSourceProvider.notifier).state = usable.first;
  }
}

class _SourceOptionTile extends StatelessWidget {
  const _SourceOptionTile({
    required this.source,
    required this.isSelected,
    required this.opensFirst,
    required this.onTap,
  });

  final ImageboardSource source;
  final bool isSelected;
  final bool opensFirst;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected
          ? Theme.of(context).colorScheme.surfaceContainerHigh
          : Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).dividerColor,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                color: isSelected
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      opensFirst
                          ? '${source.baseUrl} · Opens first'
                          : source.baseUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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

class _ReadingPage extends ConsumerWidget {
  const _ReadingPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeModeProvider);
    final layout = ref.watch(catalogViewModeProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            title: 'Reading',
            subtitle: 'Theme and catalog layout.',
          ),
          const SizedBox(height: 16),
          const _ChoiceLabel('Theme'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: OrbixaThemeMode.values.map((mode) {
              return ChoiceChip(
                label: Text(mode.label),
                selected: theme == mode,
                onSelected: (_) {
                  ref.read(themeModeProvider.notifier).state = mode;
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const _ChoiceLabel('Catalog'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text('Grid'),
                selected: layout == CatalogViewMode.masonryGrid,
                onSelected: (_) {
                  ref.read(catalogViewModeProvider.notifier).state =
                      CatalogViewMode.masonryGrid;
                },
              ),
              ChoiceChip(
                label: Text('List'),
                selected: layout == CatalogViewMode.compactList,
                onSelected: (_) {
                  ref.read(catalogViewModeProvider.notifier).state =
                      CatalogViewMode.compactList;
                },
              ),
            ],
          ),
        ],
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
    final highlighted = ref.watch(highlightedKeywordsProvider);
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final offline = ref.watch(offlineOnlyProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            title: 'Privacy & Safety',
            subtitle: 'Keywords, stealth, and offline.',
          ),
          const SizedBox(height: 16),
          const _ChoiceLabel('Highlighted Keywords'),
          const SizedBox(height: 8),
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
                child: Text('Add'),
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
                        .where((k) => k.toLowerCase() == kw.toLowerCase())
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
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Stealth',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text('Blur thumbnails until tapped'),
            value: stealth,
            onChanged: (value) {
              ref.read(stealthPrivacyModeProvider.notifier).state = value;
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Offline',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text('Saved boards and threads only'),
            value: offline,
            onChanged: (value) {
              ref.read(offlineOnlyProvider.notifier).state = value;
            },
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
    final normalized = trimmed.startsWith('https://')
        ? trimmed
        : trimmed.startsWith('http://')
        ? 'https://${trimmed.substring(7)}'
        : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null) {
      setState(() => _urlError = 'Enter a valid HTTPS URL.');
      return;
    }
    try {
      _guard.validateRemoteUri(uri);
    } on PluginSecurityException {
      setState(() => _urlError = 'Only public HTTPS URLs are allowed.');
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
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            title: 'Internal Browser',
            subtitle: 'Blocker and start page.',
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Ad & Tracker Blocker',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            value: adblockEnabled,
            onChanged: (value) {
              ref.read(browserAdblockEnabledProvider.notifier).state = value;
            },
          ),
          const SizedBox(height: 8),
          const _ChoiceLabel('Default Start Page'),
          const SizedBox(height: 8),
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
                child: Text('Set'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChoiceLabel extends StatelessWidget {
  const _ChoiceLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
            height: 1.3,
          ),
        ),
      ],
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF2B1C45))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: onBack != null
                  ? TextButton.icon(
                      onPressed: onBack,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: Text('Back'),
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
                    width: 28,
                    height: 36,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: active ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: active
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.35),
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
              child: TextButton(
                onPressed: onNext,
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.primary,
                  textStyle: TextStyle(fontWeight: FontWeight.w700),
                ),
                child: Text(isLastPage ? 'Done' : 'Next'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
