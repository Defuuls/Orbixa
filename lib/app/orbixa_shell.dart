import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../features/archives/archives_screen.dart';
import '../features/boards/boards_pane.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/media_library_pane.dart';
import '../features/media/thread_reels_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/threads/thread_pane.dart';
import 'providers.dart';

/// Responsive shell supporting Phone 4-tab navigation and Tablet 3-panel layout.
class OrbixaShell extends ConsumerStatefulWidget {
  const OrbixaShell({super.key});

  @override
  ConsumerState<OrbixaShell> createState() => _OrbixaShellState();
}

class _OrbixaShellState extends ConsumerState<OrbixaShell> {
  // Phone tabs: 0 = Browse, 1 = Reels, 2 = Media, 3 = Settings
  int _phoneTabIndex = 0;
  // Sub-step within the Browse tab: 0 = Boards, 1 = Catalog, 2 = Thread
  int _browseStep = 0;
  // Sub-step within the Media tab: 0 = Library, 1 = Archives, 2 = Downloads
  int _mediaSubTab = 0;

  int _tabletSection =
      0; // 0 = Browse, 1 = Media, 2 = Archives, 3 = Downloads, 4 = Settings
  double _leftPanelWidth = 280;
  double _centerPanelWidth = 360;
  bool _leftCollapsed = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 900;
        if (isTablet) {
          return _buildTabletScaffold(context, constraints.maxWidth);
        }
        return _buildPhoneScaffold(context);
      },
    );
  }

  Widget _buildPhoneScaffold(BuildContext context) {
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.explore_outlined),
        selectedIcon: Icon(Icons.explore),
        label: 'Browse',
      ),
      NavigationDestination(
        icon: Icon(Icons.amp_stories_outlined),
        selectedIcon: Icon(Icons.amp_stories_rounded),
        label: 'Reels',
      ),
      NavigationDestination(
        icon: Icon(Icons.photo_library_outlined),
        selectedIcon: Icon(Icons.photo_library),
        label: 'Media',
      ),
      NavigationDestination(
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings),
        label: 'Settings',
      ),
    ];

    final pages = [
      _buildPhoneBrowse(context),
      _PhoneReelsTab(
        isActive: _phoneTabIndex == 1,
        onChooseBoard: () => setState(() {
          _phoneTabIndex = 0;
          _browseStep = 0;
        }),
        onOpenThread: (thread) {
          ref.read(selectedThreadSummaryProvider.notifier).state = thread;
          setState(() {
            _phoneTabIndex = 0;
            _browseStep = 2;
          });
        },
      ),
      _buildPhoneMedia(context),
      SettingsScreen(
        onNavigateToCatalog: () => setState(() {
          _phoneTabIndex = 0;
          _browseStep = 1;
        }),
        onNavigateToThread: () => setState(() {
          _phoneTabIndex = 0;
          _browseStep = 2;
        }),
      ),
    ];

    final showOuterAppBar =
        !(_phoneTabIndex == 1 && ref.watch(selectedBoardProvider) != null);

    return PopScope(
      canPop: _phoneTabIndex == 0 && _browseStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_phoneTabIndex != 0) {
            _phoneTabIndex = 0;
          } else if (_browseStep > 0) {
            _browseStep -= 1;
          }
        });
      },
      child: Scaffold(
        appBar: showOuterAppBar
            ? AppBar(
                title: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.asset(
                        'assets/icons/orbixa_compass_icon.png',
                        width: 28,
                        height: 28,
                        errorBuilder: (_, _, _) => const Icon(Icons.explore),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text('Orbixa'),
                  ],
                ),
              )
            : null,
        body: IndexedStack(index: _phoneTabIndex, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _phoneTabIndex,
          onDestinationSelected: (idx) => setState(() => _phoneTabIndex = idx),
          destinations: destinations,
        ),
      ),
    );
  }

  Widget _buildPhoneBrowse(BuildContext context) {
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: 0, label: Text('Boards')),
                    ButtonSegment(
                      value: 1,
                      label: Text(
                        board == null ? 'Catalog' : '/${board.boardId}/',
                      ),
                    ),
                    ButtonSegment(
                      value: 2,
                      label: Text(
                        thread == null ? 'Thread' : '#${thread.threadId}',
                      ),
                    ),
                  ],
                  selected: {_browseStep},
                  onSelectionChanged: (s) =>
                      setState(() => _browseStep = s.first),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _browseStep,
            children: [
              BoardsPane(
                onBoardSelected: () => setState(() => _browseStep = 1),
              ),
              CatalogPane(
                onThreadSelected: () => setState(() => _browseStep = 2),
              ),
              const ThreadPane(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneMedia(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Library')),
                    ButtonSegment(value: 1, label: Text('Archives')),
                    ButtonSegment(value: 2, label: Text('Downloads')),
                  ],
                  selected: {_mediaSubTab},
                  onSelectionChanged: (s) =>
                      setState(() => _mediaSubTab = s.first),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _mediaSubTab,
            children: const [
              MediaLibraryPane(),
              ArchivesScreen(),
              DownloadsScreen(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabletScaffold(BuildContext context, double viewportWidth) {
    const minThreadWidth = 260.0;
    const dividerWidth = 6.0;
    final leftMax = (viewportWidth - minThreadWidth - 280.0 - dividerWidth * 2)
        .clamp(220.0, 420.0);
    final effectiveLeftWidth = _leftCollapsed
        ? 0.0
        : _leftPanelWidth.clamp(220.0, leftMax);
    final centerMax =
        (viewportWidth -
                effectiveLeftWidth -
                minThreadWidth -
                (_leftCollapsed ? dividerWidth : dividerWidth * 2))
            .clamp(260.0, 560.0);
    final effectiveCenterWidth = _centerPanelWidth.clamp(260.0, centerMax);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            setState(() => _leftCollapsed = !_leftCollapsed),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                IconButton(
                  icon: Icon(_leftCollapsed ? Icons.menu_open : Icons.menu),
                  tooltip: 'Toggle Boards Panel (Ctrl+B)',
                  onPressed: () =>
                      setState(() => _leftCollapsed = !_leftCollapsed),
                ),
                const SizedBox(width: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset(
                    'assets/icons/orbixa_compass_icon.png',
                    width: 28,
                    height: 28,
                    errorBuilder: (_, _, _) => const Icon(Icons.explore),
                  ),
                ),
                const SizedBox(width: 10),
                const Text('Orbixa'),
              ],
            ),
            actions: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: viewportWidth * 0.65),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        icon: Icon(Icons.view_column_rounded),
                        label: Text('Browse'),
                      ),
                      ButtonSegment(
                        value: 1,
                        icon: Icon(Icons.photo_library_outlined),
                        label: Text('Media'),
                      ),
                      ButtonSegment(
                        value: 2,
                        icon: Icon(Icons.inventory_2_outlined),
                        label: Text('Archives'),
                      ),
                      ButtonSegment(
                        value: 3,
                        icon: Icon(Icons.download_outlined),
                        label: Text('Downloads'),
                      ),
                      ButtonSegment(
                        value: 4,
                        icon: Icon(Icons.settings_outlined),
                        label: Text('Settings'),
                      ),
                    ],
                    selected: {_tabletSection},
                    onSelectionChanged: (s) =>
                        setState(() => _tabletSection = s.first),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: _tabletSection == 0
              ? Row(
                  children: [
                    if (!_leftCollapsed) ...[
                      SizedBox(
                        width: effectiveLeftWidth,
                        child: const BoardsPane(),
                      ),
                      _ResizeDivider(
                        onDrag: (dx) => setState(() {
                          _leftPanelWidth = (_leftPanelWidth + dx).clamp(
                            220.0,
                            leftMax,
                          );
                        }),
                      ),
                    ],
                    SizedBox(
                      width: effectiveCenterWidth,
                      child: const CatalogPane(),
                    ),
                    _ResizeDivider(
                      onDrag: (dx) => setState(() {
                        _centerPanelWidth = (_centerPanelWidth + dx).clamp(
                          260.0,
                          centerMax,
                        );
                      }),
                    ),
                    const Expanded(child: ThreadPane()),
                  ],
                )
              : switch (_tabletSection) {
                  1 => const MediaLibraryPane(),
                  2 => const ArchivesScreen(),
                  3 => const DownloadsScreen(),
                  _ => SettingsScreen(
                    onNavigateToCatalog: () =>
                        setState(() => _tabletSection = 0),
                    onNavigateToThread: () =>
                        setState(() => _tabletSection = 0),
                  ),
                },
        ),
      ),
    );
  }
}

class _PhoneReelsTab extends ConsumerWidget {
  const _PhoneReelsTab({
    required this.isActive,
    required this.onChooseBoard,
    required this.onOpenThread,
  });

  final bool isActive;
  final VoidCallback onChooseBoard;
  final void Function(Thread thread) onOpenThread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(selectedBoardProvider);
    if (board == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.amp_stories_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Select a board first to scroll its threads in Reels.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: onChooseBoard,
                child: const Text('Choose a Board'),
              ),
            ],
          ),
        ),
      );
    }

    final catalogAsync = ref.watch(catalogProvider);
    return catalogAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Text('Failed to load Reels for /${board.boardId}/: $err'),
      ),
      data: (threads) => ThreadReelsScreen(
        key: ValueKey(board.scopedId),
        board: board,
        threads: threads,
        embedded: true,
        isActive: isActive,
        onOpenThread: onOpenThread,
      ),
    );
  }
}

class _ResizeDivider extends StatelessWidget {
  const _ResizeDivider({required this.onDrag});

  final void Function(double deltaX) onDrag;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: Container(
          width: 6,
          color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}
