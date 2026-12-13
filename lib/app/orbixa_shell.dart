import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/archives/archives_screen.dart';
import '../features/boards/boards_pane.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/media_library_pane.dart';
import '../features/settings/settings_screen.dart';
import '../features/threads/thread_pane.dart';

/// Responsive shell supporting Phone 7-tab navigation and Tablet 3-panel layout.
class OrbixaShell extends ConsumerStatefulWidget {
  const OrbixaShell({super.key});

  @override
  ConsumerState<OrbixaShell> createState() => _OrbixaShellState();
}

class _OrbixaShellState extends ConsumerState<OrbixaShell> {
  int _phoneTabIndex = 0;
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
          return _buildTabletScaffold(context);
        }
        return _buildPhoneScaffold(context);
      },
    );
  }

  Widget _buildPhoneScaffold(BuildContext context) {
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.dashboard_outlined),
        selectedIcon: Icon(Icons.dashboard),
        label: 'Boards',
      ),
      NavigationDestination(
        icon: Icon(Icons.grid_view_outlined),
        selectedIcon: Icon(Icons.grid_view_rounded),
        label: 'Catalog',
      ),
      NavigationDestination(
        icon: Icon(Icons.forum_outlined),
        selectedIcon: Icon(Icons.forum_rounded),
        label: 'Thread',
      ),
      NavigationDestination(
        icon: Icon(Icons.photo_library_outlined),
        selectedIcon: Icon(Icons.photo_library),
        label: 'Media',
      ),
      NavigationDestination(
        icon: Icon(Icons.inventory_2_outlined),
        selectedIcon: Icon(Icons.inventory_2),
        label: 'Archives',
      ),
      NavigationDestination(
        icon: Icon(Icons.download_outlined),
        selectedIcon: Icon(Icons.download_rounded),
        label: 'Downloads',
      ),
      NavigationDestination(
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings),
        label: 'Settings',
      ),
    ];

    final pages = [
      BoardsPane(onBoardSelected: () => setState(() => _phoneTabIndex = 1)),
      CatalogPane(onThreadSelected: () => setState(() => _phoneTabIndex = 2)),
      const ThreadPane(),
      const MediaLibraryPane(),
      const ArchivesScreen(),
      const DownloadsScreen(),
      SettingsScreen(
        onNavigateToCatalog: () => setState(() => _phoneTabIndex = 1),
        onNavigateToThread: () => setState(() => _phoneTabIndex = 2),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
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
      ),
      body: IndexedStack(index: _phoneTabIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _phoneTabIndex,
        onDestinationSelected: (idx) => setState(() => _phoneTabIndex = idx),
        destinations: destinations,
      ),
    );
  }

  Widget _buildTabletScaffold(BuildContext context) {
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
              SegmentedButton<int>(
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
              const SizedBox(width: 12),
            ],
          ),
          body: _tabletSection == 0
              ? Row(
                  children: [
                    if (!_leftCollapsed) ...[
                      SizedBox(
                        width: _leftPanelWidth,
                        child: const BoardsPane(),
                      ),
                      _ResizeDivider(
                        onDrag: (dx) => setState(() {
                          _leftPanelWidth = (_leftPanelWidth + dx).clamp(
                            220.0,
                            420.0,
                          );
                        }),
                      ),
                    ],
                    SizedBox(
                      width: _centerPanelWidth,
                      child: const CatalogPane(),
                    ),
                    _ResizeDivider(
                      onDrag: (dx) => setState(() {
                        _centerPanelWidth = (_centerPanelWidth + dx).clamp(
                          280.0,
                          560.0,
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
