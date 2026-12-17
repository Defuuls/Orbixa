import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/archives/archives_screen.dart';
import '../features/boards/boards_pane.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/media_library_pane.dart';
import '../features/media/pinned_media_overlay.dart';
import '../features/onboarding/onboarding_controller.dart';
import '../features/settings/settings_screen.dart';
import '../features/threads/thread_pane.dart';
import 'providers.dart';

/// Responsive shell supporting Phone 3-tab navigation and Tablet 3-panel layout.
class OrbixaShell extends ConsumerStatefulWidget {
  const OrbixaShell({super.key});

  @override
  ConsumerState<OrbixaShell> createState() => _OrbixaShellState();
}

class _OrbixaShellState extends ConsumerState<OrbixaShell>
    with WidgetsBindingObserver {
  bool _isAppSwitcherHidden = false;
  // Phone tabs: 0 = Browse, 1 = Media, 2 = Settings
  int _phoneTabIndex = 0;
  // Sub-step within the Browse tab: 0 = Boards, 1 = Catalog, 2 = Thread
  int _browseStep = 0;
  // Sub-step within the Media tab: 0 = Library, 1 = Archives, 2 = Downloads
  int _mediaSubTab = 0;

  // 0 = Browse, 1 = Media, 2 = Archives, 3 = Downloads, 4 = Settings
  int _tabletSection = 0;
  // Explicit user override for BoardsPane collapse state in < 1100px 2-pane mode.
  bool? _compactLeftOverride;
  double _phoneSwipeBackDeltaX = 0;

  void _handlePhoneBack() {
    if (_phoneTabIndex != 0) {
      _setSection(0);
    } else if (_browseStep > 0) {
      setState(() => _browseStep -= 1);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(selectedThreadSummaryProvider) != null) {
      _browseStep = 2;
    } else if (ref.read(selectedBoardProvider) != null) {
      _browseStep = 1;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final stealth = ref.read(stealthPrivacyModeProvider);
    final hidden =
        stealth &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden);
    if (hidden != _isAppSwitcherHidden && mounted) {
      setState(() => _isAppSwitcherHidden = hidden);
    }
  }

  void _setSection(int tabletSection, {int? browseStep}) {
    final archivesEnabled = ref.read(archivesEnabledProvider);
    final resolvedSection = (!archivesEnabled && tabletSection == 2)
        ? 1
        : tabletSection;
    setState(() {
      _tabletSection = resolvedSection;
      if (browseStep != null) {
        _browseStep = browseStep;
      }
      switch (resolvedSection) {
        case 0:
          _phoneTabIndex = 0;
        case 1:
          _phoneTabIndex = 1;
          _mediaSubTab = 0;
        case 2:
          _phoneTabIndex = 1;
          _mediaSubTab = 1;
        case 3:
          _phoneTabIndex = 1;
          _mediaSubTab = 2;
        case 4:
          _phoneTabIndex = 2;
      }
    });
  }

  void _toggleLeftPanel(bool isCompactTablet, bool currentCollapsed) {
    if (isCompactTablet) {
      setState(() => _compactLeftOverride = !currentCollapsed);
    } else {
      ref.read(tabletLeftCollapsedProvider.notifier).state = !currentCollapsed;
    }
  }

  void _toggleCatalogPanel() {
    final current = ref.read(tabletCatalogCollapsedProvider);
    ref.read(tabletCatalogCollapsedProvider.notifier).state = !current;
  }

  void _refreshActiveData() {
    ref.invalidate(boardsProvider);
    ref.invalidate(catalogProvider);
    ref.invalidate(starredCatalogProvider);
    ref.invalidate(activeThreadProvider);
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    final editable = focusContext.widget is EditableText
        ? focusContext.widget as EditableText
        : focusContext.findAncestorWidgetOfExactType<EditableText>();
    return editable != null && !editable.readOnly;
  }

  void _focusCatalogSearch() {
    if (_isTextInputFocused()) return;
    if (_tabletSection != 0) {
      _setSection(0, browseStep: 1);
    } else if (_phoneTabIndex != 0 || _browseStep == 0) {
      _setSection(0, browseStep: 1);
    }
    if (ref.read(tabletCatalogCollapsedProvider)) {
      ref.read(tabletCatalogCollapsedProvider.notifier).state = false;
    }
    ref.read(catalogSearchFocusTriggerProvider.notifier).state += 1;
  }

  Widget _buildStealthToggleButton(BuildContext context) {
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(
        stealth ? Icons.visibility_off_rounded : Icons.visibility_outlined,
        color: stealth ? colors.primary : null,
      ),
      tooltip: stealth ? 'Stealth Privacy: On' : 'Stealth Privacy: Off',
      onPressed: () {
        ref.read(stealthPrivacyModeProvider.notifier).state = !stealth;
      },
    );
  }

  Widget _buildEphemeralToggleButton(BuildContext context) {
    final ephemeral = ref.watch(ephemeralModeProvider);
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(
        ephemeral ? Icons.no_encryption_gmailerrorred_rounded : Icons.shield_outlined,
        color: ephemeral ? colors.tertiary : null,
      ),
      tooltip: ephemeral
          ? 'Zero-Trace Ephemeral Mode: On'
          : 'Zero-Trace Ephemeral Mode: Off',
      onPressed: () async {
        final next = !ephemeral;
        ref.read(ephemeralModeProvider.notifier).state = next;
        if (!next) {
          ref.read(databaseProvider).clearHistoryAndSearch();
          await ref.read(diskMediaCacheProvider).clear();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Ephemeral session ended · Temporary cache cleared'),
              ),
            );
          }
        }
      },
    );
  }

  Widget _buildPrivacyMenuButton(BuildContext context) {
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final ephemeral = ref.watch(ephemeralModeProvider);
    final colors = Theme.of(context).colorScheme;
    final anyActive = stealth || ephemeral;
    return PopupMenuButton<String>(
      tooltip: 'Privacy & Mode',
      icon: Icon(
        stealth ? Icons.visibility_off_rounded : Icons.shield_outlined,
        color: anyActive ? colors.primary : null,
      ),
      onSelected: (value) async {
        if (value == 'stealth') {
          ref.read(stealthPrivacyModeProvider.notifier).state = !stealth;
        } else if (value == 'ephemeral') {
          final next = !ephemeral;
          ref.read(ephemeralModeProvider.notifier).state = next;
          if (!next) {
            ref.read(databaseProvider).clearHistoryAndSearch();
            await ref.read(diskMediaCacheProvider).clear();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Ephemeral session ended · Temporary cache cleared',
                  ),
                ),
              );
            }
          }
        }
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem<String>(
          value: 'stealth',
          checked: stealth,
          child: const Text('Stealth Privacy Mode'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'ephemeral',
          checked: ephemeral,
          child: const Text('Zero-Trace Ephemeral Mode'),
        ),
      ],
    );
  }

  Widget _buildOfflineToggleButton(BuildContext context) {
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final colors = Theme.of(context).colorScheme;
    if (offlineOnly) {
      return Tooltip(
        message: 'Offline Mode: On',
        child: TextButton.icon(
          onPressed: () {
            ref.read(offlineOnlyProvider.notifier).state = false;
          },
          icon: Icon(Icons.cloud_off_rounded, size: 18, color: colors.primary),
          label: Text(
            'Offline',
            style: TextStyle(
              color: colors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    return IconButton(
      icon: const Icon(Icons.cloud_done_outlined),
      tooltip: 'Offline Mode: Off',
      onPressed: () {
        ref.read(offlineOnlyProvider.notifier).state = true;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCompactTablet = MediaQuery.sizeOf(context).width < 1100;
    final persistedLeftCollapsed = ref.watch(tabletLeftCollapsedProvider);
    final leftCollapsed = isCompactTablet
        ? (_compactLeftOverride ?? true)
        : persistedLeftCollapsed;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            _toggleLeftPanel(isCompactTablet, leftCollapsed),
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
            _toggleLeftPanel(isCompactTablet, leftCollapsed),
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            _toggleCatalogPanel,
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
            _toggleCatalogPanel,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _setSection(0),
        const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () =>
            _setSection(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _setSection(1),
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () =>
            _setSection(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _setSection(2),
        const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () =>
            _setSection(2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _setSection(3),
        const SingleActivator(LogicalKeyboardKey.digit4, meta: true): () =>
            _setSection(3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            _setSection(4),
        const SingleActivator(LogicalKeyboardKey.digit5, meta: true): () =>
            _setSection(4),
        const SingleActivator(LogicalKeyboardKey.keyR, control: true):
            _refreshActiveData,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
            _refreshActiveData,
        const SingleActivator(LogicalKeyboardKey.slash): _focusCatalogSearch,
      },
      child: Focus(
        autofocus: true,
        child: Builder(
          builder: (context) {
            final pinHash = ref.watch(stealthPinHashProvider);
            final authenticated = ref.watch(stealthLockAuthenticatedProvider);
            if (pinHash != null && pinHash.isNotEmpty && !authenticated) {
              return _StealthPinGate(expectedHash: pinHash);
            }
            if (_isAppSwitcherHidden) {
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.visibility_off_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        'Orbixa Protected',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              );
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 600;
                if (isTablet) {
                  return _buildTabletScaffold(context, constraints.maxWidth);
                }
                return _buildPhoneScaffold(context);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildWhatsNewBanner(BuildContext context) {
    final pending = ref.watch(whatsNewPendingProvider);
    if (!pending) return const SizedBox.shrink();
    final rawVersion = ref.watch(appVersionProvider);
    final displayVersion = rawVersion.split('+').first;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.28),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 17, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Updated to Orbixa $displayVersion — see Settings for help & guides.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: () =>
                  ref.read(whatsNewPendingProvider.notifier).dismiss(),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      ),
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
      _buildPhoneMedia(context),
      SettingsScreen(
        onNavigateToCatalog: () => _setSection(0, browseStep: 1),
        onNavigateToThread: () => _setSection(0, browseStep: 2),
      ),
    ];

    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final phoneContextLabel = _phoneTabIndex == 0
        ? switch (_browseStep) {
            1 when board != null => '/${board.boardId}/',
            2 when thread != null => '#${thread.threadId}',
            _ => null,
          }
        : null;

    return PopScope(
      canPop: _phoneTabIndex == 0 && _browseStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_phoneTabIndex != 0) {
          _setSection(0);
        } else if (_browseStep > 0) {
          setState(() => _browseStep -= 1);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _phoneTabIndex == 0 && _browseStep > 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back',
                  onPressed: () => setState(() => _browseStep -= 1),
                )
              : null,
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/icons/orbixa_compass_icon.png',
                  width: 28,
                  height: 28,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.explore,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Flexible(
                child: Text(
                  'Orbixa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (phoneContextLabel != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '• $phoneContextLabel',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            _buildPrivacyMenuButton(context),
            _buildOfflineToggleButton(context),
          ],
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) => _phoneSwipeBackDeltaX = 0,
          onHorizontalDragUpdate: (details) {
            _phoneSwipeBackDeltaX += details.delta.dx;
          },
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity > 280 || _phoneSwipeBackDeltaX > 64) {
              _handlePhoneBack();
            }
            _phoneSwipeBackDeltaX = 0;
          },
          child: SafeArea(
            top: false,
            bottom: false,
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildWhatsNewBanner(context),
                    Expanded(
                      child: IndexedStack(
                        index: _phoneTabIndex,
                        children: pages,
                      ),
                    ),
                  ],
                ),
                if (ref.watch(pinnedMediaProvider) case final pinned?)
                  PinnedMediaPipWindow(attachment: pinned),
              ],
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _phoneTabIndex,
          onDestinationSelected: (idx) {
            switch (idx) {
              case 0:
                _setSection(0);
              case 1:
                _setSection(1 + _mediaSubTab);
              case 2:
                _setSection(4);
            }
          },
          destinations: destinations,
        ),
      ),
    );
  }

  Widget _buildPhoneBrowse(BuildContext context) {
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final starredBoards = ref.watch(starredBoardsProvider);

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
                    const ButtonSegment(
                      value: 0,
                      label: Text(
                        'Boards',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment(
                      value: 1,
                      enabled: board != null || starredBoards.isNotEmpty,
                      label: Text(
                        board == null ? 'Catalog' : '/${board.boardId}/',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment(
                      value: 2,
                      enabled: thread != null,
                      label: Text(
                        thread == null ? 'Thread' : '#${thread.threadId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final effectiveSubTab = (!archivesEnabled && _mediaSubTab == 1)
        ? 0
        : _mediaSubTab;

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
                    const ButtonSegment(
                      value: 0,
                      label: Text(
                        'Library',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (archivesEnabled)
                      const ButtonSegment(
                        value: 1,
                        label: Text(
                          'Archives',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const ButtonSegment(
                      value: 2,
                      label: Text(
                        'Downloads',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: {effectiveSubTab},
                  onSelectionChanged: (s) => _setSection(1 + s.first),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: archivesEnabled
                ? effectiveSubTab
                : (effectiveSubTab == 2 ? 1 : 0),
            children: [
              const MediaLibraryPane(),
              if (archivesEnabled) const ArchivesScreen(),
              const DownloadsScreen(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabletScaffold(BuildContext context, double viewportWidth) {
    const navRailWidth = 76.0;
    const navDividerWidth = 1.0;
    const dividerWidth = 24.0;

    final isCompactTablet = viewportWidth < 1100;
    final persistedLeftCollapsed = ref.watch(tabletLeftCollapsedProvider);
    final leftCollapsed = isCompactTablet
        ? (_compactLeftOverride ?? true)
        : persistedLeftCollapsed;
    final catalogCollapsed = ref.watch(tabletCatalogCollapsedProvider);
    final leftPanelWidth = ref.watch(tabletLeftPanelWidthProvider);
    final centerPanelWidth = ref.watch(tabletCenterPanelWidthProvider);

    final panelAreaWidth = viewportWidth - navRailWidth - navDividerWidth;
    final minThreadWidth = panelAreaWidth >= 900
        ? 260.0
        : panelAreaWidth >= 700
        ? 220.0
        : 150.0;
    final minLeftWidth = panelAreaWidth >= 900
        ? 220.0
        : panelAreaWidth >= 700
        ? 160.0
        : 140.0;
    final minCenterWidth = panelAreaWidth >= 900
        ? 260.0
        : panelAreaWidth >= 700
        ? 200.0
        : 160.0;

    final activeDividers = (leftCollapsed ? 0 : 1) + (catalogCollapsed ? 0 : 1);
    final reservedCenterMin = catalogCollapsed ? 0.0 : minCenterWidth;

    final leftMax =
        (panelAreaWidth -
                minThreadWidth -
                reservedCenterMin -
                dividerWidth * activeDividers)
            .clamp(minLeftWidth, 420.0);
    final effectiveLeftWidth = leftCollapsed
        ? 0.0
        : leftPanelWidth.clamp(minLeftWidth, leftMax);
    final centerMax =
        (panelAreaWidth -
                effectiveLeftWidth -
                minThreadWidth -
                dividerWidth * activeDividers)
            .clamp(minCenterWidth, 680.0);
    final effectiveCenterWidth = catalogCollapsed
        ? 0.0
        : centerPanelWidth.clamp(minCenterWidth, centerMax);

    final source = ref.watch(selectedSourceProvider);
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final breadcrumbParts = <String>[
      if (source != null) source.name,
      if (board != null) '/${board.boardId}/',
      if (thread != null) '#${thread.threadId}',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (_tabletSection == 0) ...[
              IconButton(
                icon: Icon(leftCollapsed ? Icons.menu_open : Icons.menu),
                tooltip: 'Toggle Boards Panel (Ctrl+B / Cmd+B)',
                onPressed: () =>
                    _toggleLeftPanel(isCompactTablet, leftCollapsed),
              ),
              IconButton(
                icon: Icon(
                  catalogCollapsed
                      ? Icons.view_sidebar_outlined
                      : Icons.view_sidebar_rounded,
                ),
                tooltip: 'Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)',
                onPressed: _toggleCatalogPanel,
              ),
            ],
            const SizedBox(width: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/icons/orbixa_compass_icon.png',
                width: 28,
                height: 28,
                errorBuilder: (_, _, _) => Icon(
                  Icons.explore,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Text('Orbixa'),
            if (breadcrumbParts.isNotEmpty) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  '• ${breadcrumbParts.join(' • ')}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Builder(
          builder: (context) {
            final archivesEnabled = ref.watch(archivesEnabledProvider);
            final effectiveSection = (!archivesEnabled && _tabletSection == 2)
                ? 1
                : _tabletSection;
            final railSections = archivesEnabled
                ? const [0, 1, 2, 3, 4]
                : const [0, 1, 3, 4];
            final railIndex = railSections.indexOf(effectiveSection);

            return Row(
              children: [
                NavigationRail(
                  minWidth: navRailWidth,
                  selectedIndex: railIndex < 0 ? 0 : railIndex,
                  onDestinationSelected: (idx) =>
                      _setSection(railSections[idx]),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.view_column_outlined),
                      selectedIcon: Icon(Icons.view_column_rounded),
                      label: Text('Browse'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      selectedIcon: Icon(Icons.photo_library),
                      label: Text('Media'),
                    ),
                    if (archivesEnabled)
                      const NavigationRailDestination(
                        icon: Icon(Icons.inventory_2_outlined),
                        selectedIcon: Icon(Icons.inventory_2),
                        label: Text('Archives'),
                      ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.download_outlined),
                      selectedIcon: Icon(Icons.download),
                      label: Text('Downloads'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: Text('Settings'),
                    ),
                  ],
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStealthToggleButton(context),
                              _buildEphemeralToggleButton(context),
                              _buildOfflineToggleButton(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: navDividerWidth, thickness: 1),
                Expanded(
                  child: Column(
                    children: [
                      _buildWhatsNewBanner(context),
                      Expanded(
                        child: IndexedStack(
                          index: effectiveSection,
                          children: [
                            Row(
                              children: [
                                if (!leftCollapsed) ...[
                                  SizedBox(
                                    width: effectiveLeftWidth,
                                    child: const BoardsPane(),
                                  ),
                                  _ResizeDivider(
                                    onDrag: (dx) {
                                      final current = ref
                                          .read(tabletLeftPanelWidthProvider)
                                          .clamp(minLeftWidth, leftMax);
                                      ref
                                          .read(
                                            tabletLeftPanelWidthProvider
                                                .notifier,
                                          )
                                          .state = (current + dx).clamp(
                                        minLeftWidth,
                                        leftMax,
                                      );
                                    },
                                    onDoubleTap: () =>
                                        ref
                                                .read(
                                                  tabletLeftPanelWidthProvider
                                                      .notifier,
                                                )
                                                .state =
                                            280.0,
                                  ),
                                ],
                                if (!catalogCollapsed) ...[
                                  SizedBox(
                                    width: effectiveCenterWidth,
                                    child: const CatalogPane(),
                                  ),
                                  _ResizeDivider(
                                    onDrag: (dx) {
                                      final current = ref
                                          .read(tabletCenterPanelWidthProvider)
                                          .clamp(minCenterWidth, centerMax);
                                      ref
                                          .read(
                                            tabletCenterPanelWidthProvider
                                                .notifier,
                                          )
                                          .state = (current + dx).clamp(
                                        minCenterWidth,
                                        centerMax,
                                      );
                                    },
                                    onDoubleTap: () =>
                                        ref
                                                .read(
                                                  tabletCenterPanelWidthProvider
                                                      .notifier,
                                                )
                                                .state =
                                            360.0,
                                  ),
                                ],
                                const Expanded(child: ThreadPane()),
                              ],
                            ),
                            const MediaLibraryPane(),
                            const ArchivesScreen(),
                            const DownloadsScreen(),
                            SettingsScreen(
                              onNavigateToCatalog: () {
                                ref
                                        .read(
                                          tabletCatalogCollapsedProvider
                                              .notifier,
                                        )
                                        .state =
                                    false;
                                _setSection(0, browseStep: 1);
                              },
                              onNavigateToThread: () =>
                                  _setSection(0, browseStep: 2),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (ref.watch(pinnedMediaProvider) case final pinned?)
                  PinnedMediaSidePane(attachment: pinned),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ResizeDivider extends StatelessWidget {
  const _ResizeDivider({required this.onDrag, this.onDoubleTap});

  final void Function(double deltaX) onDrag;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final dividerColor = Theme.of(context).dividerColor;
    return Semantics(
      label: 'Resize panel',
      child: SizedBox(
        width: 24,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(width: 1, color: dividerColor.withValues(alpha: 0.4)),
            Container(
              width: 4,
              height: 36,
              decoration: BoxDecoration(
                color: dividerColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Positioned(
              left: -10,
              right: -10,
              top: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
                onDoubleTap: onDoubleTap,
                child: const MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StealthPinGate extends ConsumerStatefulWidget {
  const _StealthPinGate({required this.expectedHash});

  final String expectedHash;

  @override
  ConsumerState<_StealthPinGate> createState() => _StealthPinGateState();
}

class _StealthPinGateState extends ConsumerState<_StealthPinGate> {
  final TextEditingController _pinController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _verify() {
    final digest = sha256.convert(utf8.encode(_pinController.text)).toString();
    if (digest == widget.expectedHash) {
      ref.read(stealthLockAuthenticatedProvider.notifier).state = true;
    } else {
      setState(() => _error = 'Incorrect PIN');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 36),
                  const SizedBox(height: 12),
                  Text(
                    'Enter Privacy PIN',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pinController,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      errorText: _error,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _verify(),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: _verify,
                    child: const Text('Unlock'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
