import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';

/// Initial 4-page welcome and onboarding experience for Orbixa.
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
                  Text(
                    'Read-Only Universal Browser',
                    style: TextStyle(
                      color: OrbixaTheme.celestialGold,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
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
                    borderRadius: BorderRadius.circular(14),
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
                borderRadius: BorderRadius.circular(14),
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
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? OrbixaTheme.celestialGold
                  : const Color(0xFF352452),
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

class _PrivacySafetyPage extends ConsumerWidget {
  const _PrivacySafetyPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maskSpoilers = ref.watch(maskSpoilersAndNsfwProvider);
    final showNsfw = ref.watch(showNsfwBoardsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeader(
            icon: Icons.shield_outlined,
            title: 'Privacy & Safety',
            subtitle:
                'Configure content masking and board visibility before you start browsing.',
          ),
          const SizedBox(height: 18),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Mask Spoilers & NSFW Thumbnails',
                    style: TextStyle(
                      color: OrbixaTheme.starlightText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Obscure spoiler and sensitive media until tapped.',
                    style: TextStyle(color: OrbixaTheme.lavenderMuted),
                  ),
                  activeThumbColor: OrbixaTheme.celestialGold,
                  value: maskSpoilers,
                  onChanged: (value) {
                    ref.read(maskSpoilersAndNsfwProvider.notifier).state =
                        value;
                  },
                ),
                const Divider(height: 1, color: Color(0xFF352452)),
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
                  activeThumbColor: OrbixaTheme.celestialGold,
                  value: showNsfw,
                  onChanged: (value) {
                    ref.read(showNsfwBoardsProvider.notifier).state = value;
                  },
                ),
              ],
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
                  borderRadius: BorderRadius.circular(14),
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF352452)),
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
                  ? TextButton.icon(
                      onPressed: onBack,
                      style: TextButton.styleFrom(
                        foregroundColor: OrbixaTheme.lavenderMuted,
                      ),
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Back'),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(pageCount, (index) {
              final active = index == currentPage;
              return GestureDetector(
                onTap: () => onDotTap(index),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: active ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active
                          ? OrbixaTheme.celestialGold
                          : OrbixaTheme.lavenderMuted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(999),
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
                  foregroundColor: OrbixaTheme.celestialGold,
                  textStyle: const TextStyle(fontWeight: FontWeight.w600),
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
            ),
          ),
        ],
      ),
    );
  }
}
