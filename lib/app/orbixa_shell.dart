import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/archives/archives_screen.dart';
import '../features/boards/boards_pane.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/clear_media_cache.dart';
import '../features/media/media_library_pane.dart';
import '../features/media/pinned_media_overlay.dart';
import '../features/onboarding/onboarding_controller.dart';
import '../features/onboarding/whats_new_sheet.dart';
import '../features/settings/settings_screen.dart';
import '../features/threads/thread_pane.dart';
import '../platform/device_performance.dart';
import 'providers.dart';
import 'theme.dart';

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
  // Portrait iPad overrides. Null follows the selection: boards until a
  // thread is open, catalog once a board is chosen.
  bool? _portraitBoardsCollapsed;
  bool? _portraitCatalogCollapsed;
  String? _trackedBoardId;
  String? _trackedThreadId;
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

  void _noteSelection(String? boardId, String? threadId) {
    if (boardId == _trackedBoardId && threadId == _trackedThreadId) return;
    _trackedBoardId = boardId;
    _trackedThreadId = threadId;
    _portraitBoardsCollapsed = null;
    _portraitCatalogCollapsed = null;
  }

  ({bool boards, bool catalog, bool thread}) _panes({
    required bool compact,
    required bool persistedBoardsCollapsed,
    required bool persistedCatalogCollapsed,
    required bool hasBoard,
    required bool hasThread,
  }) {
    if (!compact) {
      final boards = !persistedBoardsCollapsed;
      final catalog = !persistedCatalogCollapsed;
      return (boards: boards, catalog: catalog, thread: true);
    }
    final boards = !(_portraitBoardsCollapsed ?? hasThread);
    var catalog = !(_portraitCatalogCollapsed ?? !hasBoard);
    if (!hasBoard) catalog = false;
    final thread = hasThread || (!boards && !catalog);
    return (boards: boards, catalog: catalog, thread: thread);
  }

  void _toggleLeftPanel(bool isCompactTablet, bool boardsVisible) {
    if (isCompactTablet) {
      setState(() => _portraitBoardsCollapsed = boardsVisible);
    } else {
      ref.read(tabletLeftCollapsedProvider.notifier).state = boardsVisible;
    }
  }

  void _toggleCatalogPanel(bool isCompactTablet, bool catalogVisible) {
    if (isCompactTablet) {
      setState(() => _portraitCatalogCollapsed = catalogVisible);
    } else {
      ref.read(tabletCatalogCollapsedProvider.notifier).state = catalogVisible;
    }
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
    setState(() => _portraitCatalogCollapsed = false);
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
        ephemeral
            ? Icons.no_encryption_gmailerrorred_rounded
            : Icons.shield_outlined,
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
          await clearOrbixaMediaCache(ref);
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
      },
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
    ref.watch(encryptedDnsSyncProvider);
    final size = MediaQuery.sizeOf(context);
    DevicePerformance.applyForViewport(size);
    final isCompactTablet = size.width < 1100;
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    _noteSelection(board?.scopedId, thread?.scopedId);
    final panes = _panes(
      compact: isCompactTablet && size.width >= 600,
      persistedBoardsCollapsed: ref.watch(tabletLeftCollapsedProvider),
      persistedCatalogCollapsed: ref.watch(tabletCatalogCollapsedProvider),
      hasBoard: board != null,
      hasThread: thread != null,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            _toggleLeftPanel(isCompactTablet, panes.boards),
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
            _toggleLeftPanel(isCompactTablet, panes.boards),
        const SingleActivator(
          LogicalKeyboardKey.backslash,
          control: true,
        ): () =>
            _toggleCatalogPanel(isCompactTablet, panes.catalog),
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true): () =>
            _toggleCatalogPanel(isCompactTablet, panes.catalog),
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
                'Updated to Orbixa $displayVersion',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: () => showWhatsNewSheet(context, ref: ref),
              child: const Text("What's New"),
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

  Widget _buildPhoneToolsMenu(BuildContext context) {
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final ephemeral = ref.watch(ephemeralModeProvider);
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final colors = Theme.of(context).colorScheme;
    final anyActive = stealth || ephemeral || offlineOnly;
    return PopupMenuButton<String>(
      tooltip: 'Privacy and connection',
      icon: Icon(
        offlineOnly
            ? Icons.cloud_off_rounded
            : stealth
            ? Icons.visibility_off_rounded
            : Icons.more_horiz,
        color: anyActive ? colors.primary : null,
      ),
      onSelected: (value) async {
        if (value == 'stealth') {
          ref.read(stealthPrivacyModeProvider.notifier).state = !stealth;
        } else if (value == 'offline') {
          ref.read(offlineOnlyProvider.notifier).state = !offlineOnly;
        } else if (value == 'ephemeral') {
          final next = !ephemeral;
          ref.read(ephemeralModeProvider.notifier).state = next;
          if (!next) {
            ref.read(databaseProvider).clearHistoryAndSearch();
            await clearOrbixaMediaCache(ref);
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
        CheckedPopupMenuItem<String>(
          value: 'offline',
          checked: offlineOnly,
          child: const Text('Offline Mode'),
        ),
      ],
    );
  }

  Widget _buildPhoneAppBarTitle(BuildContext context) {
    if (_phoneTabIndex == 2) {
      return const Text('Settings');
    }
    if (_phoneTabIndex == 1) {
      final archivesEnabled = ref.watch(archivesEnabledProvider);
      final effectiveSubTab = (!archivesEnabled && _mediaSubTab == 1)
          ? 0
          : _mediaSubTab;
      return _PhoneCrumbs(
        crumbs: [
          const _PhoneCrumb(value: 0, label: 'Library', enabled: true),
          if (archivesEnabled)
            const _PhoneCrumb(value: 1, label: 'Archives', enabled: true),
          const _PhoneCrumb(value: 2, label: 'Downloads', enabled: true),
        ],
        selected: effectiveSubTab,
        onSelected: (value) => _setSection(1 + value),
      );
    }

    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final starredBoards = ref.watch(starredBoardsProvider);
    return _PhoneCrumbs(
      crumbs: [
        const _PhoneCrumb(value: 0, label: 'Boards', enabled: true),
        _PhoneCrumb(
          value: 1,
          label: board == null ? 'Catalog' : '/${board.boardId}/',
          enabled: board != null || starredBoards.isNotEmpty,
        ),
        _PhoneCrumb(
          value: 2,
          label: thread == null ? 'Thread' : '#${thread.threadId}',
          enabled: thread != null,
        ),
      ],
      selected: _browseStep,
      onSelected: (value) => setState(() => _browseStep = value),
    );
  }

  Widget _buildPhoneScaffold(BuildContext context) {
    final pages = [
      _buildPhoneBrowse(context),
      _buildPhoneMedia(context),
      SettingsScreen(
        onNavigateToCatalog: () => _setSection(0, browseStep: 1),
        onNavigateToThread: () => _setSection(0, browseStep: 2),
      ),
    ];

    final glass = OrbixaChrome.floats(context);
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
        extendBody: glass,
        extendBodyBehindAppBar: glass,
        appBar: AppBar(
          flexibleSpace: const OrbixaChrome(),
          centerTitle: false,
          titleSpacing: 4,
          leading: _phoneTabIndex == 0 && _browseStep > 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back',
                  onPressed: () => setState(() => _browseStep -= 1),
                )
              : null,
          title: _buildPhoneAppBarTitle(context),
          actions: [_buildPhoneToolsMenu(context)],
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
        bottomNavigationBar: OrbixaTabBar(
          selectedIndex: _phoneTabIndex,
          onSelected: (idx) {
            switch (idx) {
              case 0:
                _setSection(0);
              case 1:
                _setSection(1 + _mediaSubTab);
              case 2:
                _setSection(4);
            }
          },
        ),
      ),
    );
  }

  Widget _buildPhoneBrowse(BuildContext context) {
    return IndexedStack(
      index: _browseStep,
      children: [
        BoardsPane(onBoardSelected: () => setState(() => _browseStep = 1)),
        CatalogPane(onThreadSelected: () => setState(() => _browseStep = 2)),
        ThreadPane(
          onBrowseSubscribedBoard: () => setState(() => _browseStep = 1),
        ),
      ],
    );
  }

  Widget _buildPhoneMedia(BuildContext context) {
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final effectiveSubTab = (!archivesEnabled && _mediaSubTab == 1)
        ? 0
        : _mediaSubTab;

    return IndexedStack(
      index: archivesEnabled ? effectiveSubTab : (effectiveSubTab == 2 ? 1 : 0),
      children: [
        const MediaLibraryPane(),
        if (archivesEnabled) const ArchivesScreen(),
        const DownloadsScreen(),
      ],
    );
  }

  Widget _buildTabletScaffold(BuildContext context, double viewportWidth) {
    const navRailWidth = 76.0;
    const navDividerWidth = 1.0;
    const dividerWidth = 24.0;

    final isCompactTablet = viewportWidth < 1100;
    final source = ref.watch(selectedSourceProvider);
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final panes = _panes(
      compact: isCompactTablet,
      persistedBoardsCollapsed: ref.watch(tabletLeftCollapsedProvider),
      persistedCatalogCollapsed: ref.watch(tabletCatalogCollapsedProvider),
      hasBoard: board != null,
      hasThread: thread != null,
    );
    final showBoards = panes.boards;
    final showCatalog = panes.catalog;
    final showThread = panes.thread;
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

    final activeDividers = (showBoards ? 1 : 0) + (showCatalog ? 1 : 0);
    final trailingThread = showThread && (showBoards || showCatalog);
    final threadReserve = trailingThread ? minThreadWidth : 0.0;
    final reservedCenterMin = showCatalog && showThread ? minCenterWidth : 0.0;

    final leftMax =
        (panelAreaWidth -
                threadReserve -
                reservedCenterMin -
                dividerWidth * (activeDividers > 0 ? activeDividers - 1 : 0))
            .clamp(minLeftWidth, 420.0);
    final effectiveLeftWidth = showBoards
        ? leftPanelWidth.clamp(minLeftWidth, leftMax)
        : 0.0;
    final centerMax =
        (panelAreaWidth -
                effectiveLeftWidth -
                threadReserve -
                dividerWidth * (showBoards && showCatalog ? 1 : 0))
            .clamp(minCenterWidth, 680.0);
    final effectiveCenterWidth = showCatalog
        ? centerPanelWidth.clamp(minCenterWidth, centerMax)
        : 0.0;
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
                icon: Icon(showBoards ? Icons.menu : Icons.menu_open),
                tooltip: 'Toggle Boards Panel (Ctrl+B / Cmd+B)',
                onPressed: () => _toggleLeftPanel(isCompactTablet, showBoards),
              ),
              IconButton(
                icon: Icon(
                  showCatalog
                      ? Icons.view_sidebar_rounded
                      : Icons.view_sidebar_outlined,
                ),
                tooltip: 'Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)',
                onPressed: () =>
                    _toggleCatalogPanel(isCompactTablet, showCatalog),
              ),
            ],
            const SizedBox(width: 4),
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
            final boardsLast = showBoards && !showCatalog && !showThread;
            final catalogLast = showCatalog && !showThread;
            final sectionBody = switch (effectiveSection) {
              0 => Row(
                children: [
                  if (showBoards) ...[
                    boardsLast
                        ? const Expanded(child: BoardsPane())
                        : SizedBox(
                            width: effectiveLeftWidth,
                            child: const BoardsPane(),
                          ),
                    if (!boardsLast)
                      _ResizeDivider(
                        onDrag: (dx) {
                          final current = ref
                              .read(tabletLeftPanelWidthProvider)
                              .clamp(minLeftWidth, leftMax);
                          ref
                              .read(tabletLeftPanelWidthProvider.notifier)
                              .state = (current + dx).clamp(
                            minLeftWidth,
                            leftMax,
                          );
                        },
                        onDoubleTap: () =>
                            ref
                                    .read(tabletLeftPanelWidthProvider.notifier)
                                    .state =
                                280.0,
                      ),
                  ],
                  if (showCatalog) ...[
                    catalogLast
                        ? const Expanded(child: CatalogPane())
                        : SizedBox(
                            width: effectiveCenterWidth,
                            child: const CatalogPane(),
                          ),
                    if (!catalogLast)
                      _ResizeDivider(
                        onDrag: (dx) {
                          final current = ref
                              .read(tabletCenterPanelWidthProvider)
                              .clamp(minCenterWidth, centerMax);
                          ref
                              .read(tabletCenterPanelWidthProvider.notifier)
                              .state = (current + dx).clamp(
                            minCenterWidth,
                            centerMax,
                          );
                        },
                        onDoubleTap: () =>
                            ref
                                    .read(
                                      tabletCenterPanelWidthProvider.notifier,
                                    )
                                    .state =
                                360.0,
                      ),
                  ],
                  if (showThread) const Expanded(child: ThreadPane()),
                ],
              ),
              1 => const MediaLibraryPane(),
              2 => const ArchivesScreen(),
              3 => const DownloadsScreen(),
              _ => SettingsScreen(
                onNavigateToCatalog: () {
                  ref.read(tabletCatalogCollapsedProvider.notifier).state =
                      false;
                  _setSection(0, browseStep: 1);
                },
                onNavigateToThread: () => _setSection(0, browseStep: 2),
              ),
            };

            return Row(
              children: [
                Padding(
                  padding: OrbixaChrome.floats(context)
                      ? const EdgeInsets.fromLTRB(8, 8, 0, 8)
                      : EdgeInsets.zero,
                  child: OrbixaChrome(
                    radius: OrbixaChrome.floats(context)
                        ? BorderRadius.circular(28)
                        : null,
                    border: Border(
                      right: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: NavigationRail(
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
                  ),
                ),
                const VerticalDivider(width: navDividerWidth, thickness: 1),
                Expanded(
                  child: Column(
                    children: [
                      _buildWhatsNewBanner(context),
                      Expanded(child: sectionBody),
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
                  FilledButton(onPressed: _verify, child: const Text('Unlock')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhoneCrumb {
  const _PhoneCrumb({
    required this.value,
    required this.label,
    required this.enabled,
  });

  final int value;
  final String label;
  final bool enabled;
}

/// One-line place switcher used as the phone app bar title.
class _PhoneCrumbs extends StatelessWidget {
  const _PhoneCrumbs({
    required this.crumbs,
    required this.selected,
    required this.onSelected,
  });

  final List<_PhoneCrumb> crumbs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = 0; i < crumbs.length; i++) ...[
          if (i > 0)
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: colors.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          Flexible(
            child: _CrumbButton(
              crumb: crumbs[i],
              selected: crumbs[i].value == selected,
              onSelected: onSelected,
            ),
          ),
        ],
      ],
    );
  }
}

class _CrumbButton extends StatelessWidget {
  const _CrumbButton({
    required this.crumb,
    required this.selected,
    required this.onSelected,
  });

  final _PhoneCrumb crumb;
  final bool selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: selected ? colors.primary : colors.onSurface,
        disabledForegroundColor: colors.onSurface.withValues(alpha: 0.38),
        textStyle: TextStyle(
          fontSize: 15,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          decoration: selected ? TextDecoration.underline : null,
          decorationThickness: 2,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: crumb.enabled ? () => onSelected(crumb.value) : null,
      child: Text(crumb.label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Phone tab bar. A short underline marks the current tab, instead of a pill
/// behind the icon.
class OrbixaTabBar extends StatelessWidget {
  const OrbixaTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _tabs = <(IconData, IconData, String)>[
    (Icons.explore_outlined, Icons.explore_rounded, 'Browse'),
    (Icons.photo_library_outlined, Icons.photo_library_rounded, 'Media'),
    (Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final glass = OrbixaChrome.floats(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final labelHeight = MediaQuery.textScalerOf(context).scale(14);
    final row = SizedBox(
      height: (28 + labelHeight).clamp(48.0, 72.0),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: _OrbixaTab(
                icon: _tabs[i].$1,
                selectedIcon: _tabs[i].$2,
                label: _tabs[i].$3,
                selected: selectedIndex == i,
                onTap: () => onSelected(i),
              ),
            ),
        ],
      ),
    );
    if (!glass) {
      return OrbixaChrome(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: row,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 8),
      child: OrbixaChrome(
        radius: BorderRadius.circular(28),
        border: Border.all(color: colors.outlineVariant),
        child: row,
      ),
    );
  }
}

class _OrbixaTab extends StatelessWidget {
  const _OrbixaTab({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: () {
          if (Theme.of(context).platform == TargetPlatform.android) {
            HapticFeedback.selectionClick();
          }
          onTap();
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? selectedIcon : icon, size: 22, color: color),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: selected ? 16 : 0,
              height: 2,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
