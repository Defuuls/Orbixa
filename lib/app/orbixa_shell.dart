import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';
import '../features/boards/home_feed.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/catalogs/catalog_toolbar.dart';
import '../features/media/clear_media_cache.dart';
import '../features/media/pinned_media_overlay.dart';
import '../features/onboarding/onboarding_controller.dart';
import '../features/onboarding/whats_new_sheet.dart';
import '../features/saved/saved_pane.dart';
import '../features/search/search_pane.dart';
import '../features/settings/settings_screen.dart';
import '../features/ipad/thumb_dock.dart';
import '../features/pencil/pencil_host.dart';
import '../features/threads/thread_pane.dart';
import '../platform/device_performance.dart';
import 'post_actions.dart';
import 'app_router.dart';
import 'library_service.dart';
import 'orbixa_icons.dart';
import 'phone_pages.dart';
import 'providers.dart';
import 'theme.dart';
import 'widgets/orbixa_logo.dart';
import 'widgets/orbixa_tab_strip.dart';

/// Everything around the pages: the header, the tab bar or the side menu.
///
/// A phone shows one page at a time, and the router keeps track of them. A wide
/// desktop screen shows the board and thread that were opened last side by side.
/// On iPad and other compact wide layouts, opening a thread slides the catalog
/// away so the posts fill the reading area.
class OrbixaShell extends ConsumerStatefulWidget {
  const OrbixaShell({
    super.key,
    required this.state,
    required this.navigationShell,
  });

  /// The page the router is on.
  final GoRouterState state;

  /// The pages of the phone tabs.
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<OrbixaShell> createState() => _OrbixaShellState();
}

class _OrbixaShellState extends ConsumerState<OrbixaShell>
    with WidgetsBindingObserver {
  bool _isAppSwitcherHidden = false;
  // Sub-step within the Media tab: 0 = Library, 1 = Archives, 2 = Downloads
  int _mediaSubTab = 0;

  /// Where the arrow in Settings goes back to.
  AppTab _tabBeforeSettings = AppTab.home;
  // Portrait iPad overrides. Null follows the selection: the list of the tab
  // shows until a thread is open.
  bool? _portraitSideCollapsed;
  bool? _portraitCatalogCollapsed;
  String? _trackedBoardId;
  String? _trackedThreadId;
  double _phoneSwipeBackDeltaX = 0;
  double _threadDrawerSwipeDeltaX = 0;
  final ValueNotifier<bool> _phoneBarVisible = ValueNotifier<bool>(true);
  ScrollDirection _phoneScrollDirection = ScrollDirection.idle;

  /// What was open when the wide layout appeared, or null on a phone. The
  /// router doesn't follow what is opened side by side.
  ({String? board, String? thread})? _selectionWhenWidened;

  AppTab get _tab => AppTab.values[widget.navigationShell.currentIndex];

  /// The board of the open feed. Null when it shows all starred boards.
  BoardKey? get _feedBoard {
    final ids = widget.state.pathParameters;
    if (ids case {'sourceId': final source, 'boardId': final board}) {
      return (sourceId: source, boardId: board);
    }
    return null;
  }

  ThreadKey? get _openThread {
    final ids = widget.state.pathParameters;
    if (ids case {
      'threadSourceId': final source,
      'threadBoardId': final board,
      'threadId': final thread,
    }) {
      return (sourceId: source, boardId: board, threadId: thread);
    }
    return null;
  }

  /// Whether a feed or a thread is open on top of the start of its tab. The
  /// boards of Home are tabs, not pages on top of it.
  bool get _isDrillIn =>
      _openThread != null || (_tab == AppTab.search && _feedBoard != null);

  /// The place of the board and thread opened last, in the open tab.
  String get _selectionLocation => locationOf(
    board: ref.read(selectedBoardProvider),
    thread: ref.read(selectedThreadSummaryProvider),
    tab: _tab,
  );

  final _phoneScaffold = GlobalKey<ScaffoldState>();
  final _ipadScaffold = GlobalKey<ScaffoldState>();

  GlobalKey<ScaffoldState> get _drawerScaffold =>
      OrbixaTheme.usesIpadChrome(context) ? _ipadScaffold : _phoneScaffold;

  /// Android's Back closes an open drawer first, whatever page is behind it.
  Future<bool> _closeDrawerOnBack() async {
    final scaffold = _drawerScaffold.currentState;
    if (scaffold == null || !scaffold.isDrawerOpen) return false;
    scaffold.closeDrawer();
    return true;
  }

  void _closeDrawer() => _drawerScaffold.currentState?.closeDrawer();

  void _openDrawer() => _drawerScaffold.currentState?.openDrawer();

  void _handlePhoneBack() {
    if (_isDrillIn) {
      context.pop();
    } else if (_tab == AppTab.settings) {
      _openTab(_tabBeforeSettings);
    } else if (_tab == AppTab.home) {
      context.go(AppTab.home.location);
    } else {
      _openTab(AppTab.home);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(OrbixaShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.uri != oldWidget.state.uri) {
      _phoneBarVisible.value = true;
    }
    final before = AppTab.values[oldWidget.navigationShell.currentIndex];
    if (before != AppTab.settings) _tabBeforeSettings = before;
  }

  @override
  void dispose() {
    _phoneBarVisible.dispose();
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

  /// Opens a tab where it was left. Pressing the open tab again goes back to its
  /// start.
  void _openTab(AppTab tab) {
    _phoneBarVisible.value = true;
    setState(() {
      // Side by side, picking Search or Saved asks for its list.
      _portraitSideCollapsed = false;
    });
    if ((tab == AppTab.search || tab == AppTab.saved) &&
        ref.read(tabletLeftCollapsedProvider)) {
      ref.read(tabletLeftCollapsedProvider.notifier).state = false;
    }
    widget.navigationShell.goBranch(tab.index, initialLocation: tab == _tab);
  }

  void _openMediaSection(int section) => setState(() => _mediaSubTab = section);

  void _openSelectedFeed() =>
      context.go(feedLocation(ref.read(selectedBoardProvider)));

  void _selectStarredBoard(Favorite fav) {
    ref
        .read(libraryServiceProvider)
        .openFavoriteBoard(fav, keepThreadAndFilter: true);
    _openSelectedFeed();
  }

  void _noteSelection(String? boardId, String? threadId) {
    if (boardId == _trackedBoardId && threadId == _trackedThreadId) return;
    _trackedBoardId = boardId;
    _trackedThreadId = threadId;
    _portraitSideCollapsed = null;
    _portraitCatalogCollapsed = null;
  }

  /// Whether the open tab has a list of its own beside the feed and thread.
  bool get _hasSidePane => _tab == AppTab.search || _tab == AppTab.saved;

  /// iPad and other compact wide windows give the thread the reading area.
  /// A Linux desktop window at 1100px and above keeps the panes side by side.
  bool _threadDrawerLayout(double width) {
    if (width < 600) return false;
    return width < 1100 || OrbixaTheme.usesIpadChrome(context);
  }

  /// Which panes the open tab shows side by side: its own list, the feed, and
  /// the thread.
  ({bool side, bool catalog, bool thread}) _panes({
    required bool compact,
    required bool threadDrawer,
    required bool persistedSideCollapsed,
    required bool persistedCatalogCollapsed,
    required bool hasBoard,
    required bool hasThread,
  }) {
    final hasFeed = switch (_tab) {
      AppTab.home => true,
      AppTab.search => hasBoard,
      _ => false,
    };
    final session = compact || threadDrawer;
    final sideCollapsed = session
        ? _portraitSideCollapsed ?? hasThread
        : persistedSideCollapsed;
    final catalogCollapsed = session
        ? _portraitCatalogCollapsed ?? (threadDrawer && hasThread)
        : persistedCatalogCollapsed;
    final side = _hasSidePane && !sideCollapsed;
    final catalog = hasFeed && !catalogCollapsed;
    return (
      side: side,
      catalog: catalog,
      thread: hasThread || (!side && !catalog),
    );
  }

  void _toggleLeftPanel(bool sessionPanes, bool sideVisible) {
    if (sessionPanes) {
      setState(() => _portraitSideCollapsed = sideVisible);
    } else {
      ref.read(tabletLeftCollapsedProvider.notifier).state = sideVisible;
    }
  }

  void _toggleCatalogPanel(bool sessionPanes, bool catalogVisible) {
    if (sessionPanes) {
      setState(() => _portraitCatalogCollapsed = catalogVisible);
    } else {
      ref.read(tabletCatalogCollapsedProvider.notifier).state = catalogVisible;
    }
  }

  /// Closes the full-screen thread and brings the catalog or list back.
  void _returnFromThreadDrawer() {
    ref.read(selectedThreadSummaryProvider.notifier).state = null;
    setState(() {
      _portraitCatalogCollapsed = false;
      _portraitSideCollapsed = false;
    });
    if (_openThread == null) return;
    context.go(
      _tab == AppTab.saved
          ? AppTab.saved.location
          : feedLocation(ref.read(selectedBoardProvider), tab: _tab),
    );
  }

  void _refreshActiveData() {
    ref.invalidate(boardsProvider);
    ref.invalidate(catalogProvider);
    ref.invalidate(starredCatalogProvider);
    ref.invalidate(boardPageProvider);
    ref.invalidate(threadProvider);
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
    if (_tab != AppTab.home || _openThread != null) _openSelectedFeed();
    if (ref.read(tabletCatalogCollapsedProvider)) {
      ref.read(tabletCatalogCollapsedProvider.notifier).state = false;
    }
    setState(() => _portraitCatalogCollapsed = false);
    ref.read(catalogFilterFocusRequestProvider.notifier).state = true;
  }

  Widget _buildStealthToggleButton(BuildContext context) {
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final colors = Theme.of(context).colorScheme;
    return _railPrivacyButton(
      context,
      icon: stealth ? OrbixaIcons.visibilityOff : OrbixaIcons.visibility,
      color: stealth ? colors.primary : null,
      tooltip: stealth ? 'Stealth Privacy: On' : 'Stealth Privacy: Off',
      label: 'Stealth',
      onPressed: () {
        ref.read(stealthPrivacyModeProvider.notifier).state = !stealth;
      },
    );
  }

  Future<void> _setEphemeral(bool on) async {
    ref.read(ephemeralModeProvider.notifier).state = on;
    if (on) return;
    ref.read(libraryServiceProvider).clearHistoryAndSearch();
    await clearOrbixaMediaCache(ref);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Ephemeral session ended · Temporary cache cleared'),
      ),
    );
  }

  Widget _buildEphemeralToggleButton(BuildContext context) {
    final ephemeral = ref.watch(ephemeralModeProvider);
    final colors = Theme.of(context).colorScheme;
    return _railPrivacyButton(
      context,
      icon: ephemeral ? OrbixaIcons.encryptionOff : OrbixaIcons.shield,
      color: ephemeral ? colors.tertiary : null,
      tooltip: ephemeral
          ? 'Zero-Trace Ephemeral Mode: On'
          : 'Zero-Trace Ephemeral Mode: Off',
      label: 'Zero-Trace',
      onPressed: () => _setEphemeral(!ephemeral),
    );
  }

  Widget _buildRailPrivacyMenu(BuildContext context) {
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final ephemeral = ref.watch(ephemeralModeProvider);
    return PopupMenuButton<String>(
      tooltip: 'Privacy and offline',
      icon: Icon(
        offlineOnly || stealth || ephemeral
            ? OrbixaIcons.shieldFilled
            : OrbixaIcons.more,
      ),
      onSelected: (value) {
        switch (value) {
          case 'offline':
            ref.read(offlineOnlyProvider.notifier).state = !offlineOnly;
          case 'stealth':
            ref.read(stealthPrivacyModeProvider.notifier).state = !stealth;
          case 'ephemeral':
            unawaited(_setEphemeral(!ephemeral));
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: 'offline',
          checked: offlineOnly,
          child: const Text('Offline Mode'),
        ),
        CheckedPopupMenuItem(
          value: 'stealth',
          checked: stealth,
          child: const Text('Stealth Privacy Mode'),
        ),
        CheckedPopupMenuItem(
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
          icon: Icon(OrbixaIcons.cloudOff, size: 18, color: colors.primary),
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
    return _railPrivacyButton(
      context,
      icon: OrbixaIcons.cloudDone,
      tooltip: 'Offline Mode: Off',
      label: 'Offline',
      onPressed: () {
        ref.read(offlineOnlyProvider.notifier).state = true;
      },
    );
  }

  /// Icon with a tooltip that says whether the mode is on. The wide rail also
  /// shows a short label under the icon.
  Widget _railPrivacyButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required String label,
    required VoidCallback onPressed,
    Color? color,
  }) {
    final button = IconButton(
      icon: Icon(icon, color: color),
      tooltip: tooltip,
      onPressed: onPressed,
    );
    if (MediaQuery.sizeOf(context).width < 1200) return button;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(encryptedDnsSyncProvider);
    final size = MediaQuery.sizeOf(context);
    DevicePerformance.applyForViewport(size);
    final isCompactTablet = size.width < 1100;
    final threadDrawer = _threadDrawerLayout(size.width);
    final sessionPanes = isCompactTablet || threadDrawer;
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    _noteSelection(board?.scopedId, thread?.scopedId);
    final panes = _panes(
      compact: isCompactTablet && size.width >= 600,
      threadDrawer: threadDrawer,
      persistedSideCollapsed: ref.watch(tabletLeftCollapsedProvider),
      persistedCatalogCollapsed: ref.watch(tabletCatalogCollapsedProvider),
      hasBoard: board != null,
      hasThread: thread != null,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            _toggleLeftPanel(sessionPanes, panes.side),
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
            _toggleLeftPanel(sessionPanes, panes.side),
        const SingleActivator(
          LogicalKeyboardKey.backslash,
          control: true,
        ): () =>
            _toggleCatalogPanel(sessionPanes, panes.catalog),
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true): () =>
            _toggleCatalogPanel(sessionPanes, panes.catalog),
        for (final (index, key) in const [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
          LogicalKeyboardKey.digit5,
        ].indexed) ...{
          SingleActivator(key, control: true): () =>
              _openTab(AppTab.values[index]),
          SingleActivator(key, meta: true): () =>
              _openTab(AppTab.values[index]),
        },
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
              return _withHiddenPages(_StealthPinGate(expectedHash: pinHash));
            }
            if (_isAppSwitcherHidden) {
              return _withHiddenPages(
                Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(OrbixaIcons.visibilityOff, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          'Orbixa Protected',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 600;
                _noteLayout(isWide: isTablet);
                if (isTablet) {
                  return _withHiddenPages(
                    OrbixaTheme.usesIpadChrome(context)
                        ? PencilHost(
                            onBookmark: () {
                              final thread = ref.read(
                                selectedThreadSummaryProvider,
                              );
                              if (thread != null) {
                                toggleBookmark(context, ref, thread);
                              }
                            },
                            onRefresh: _refreshActiveData,
                            onOpenSearch: () => _openTab(AppTab.search),
                            child: _buildIpadScaffold(context),
                          )
                        : _buildTabletScaffold(context, constraints.maxWidth),
                  );
                }
                return _buildPhoneScaffold(context);
              },
            );
          },
        ),
      ),
    );
  }

  /// Shows [child] instead of the phone pages.
  Widget _withHiddenPages(Widget child) => Stack(
    fit: StackFit.expand,
    children: [
      HiddenPhonePages(child: widget.navigationShell),
      child,
    ],
  );

  /// When a wide window becomes narrow, opens the page of what was opened side
  /// by side. Without a new choice the phone page stays as it was.
  void _noteLayout({required bool isWide}) {
    final selection = (
      board: ref.read(selectedBoardProvider)?.scopedId,
      thread: ref.read(selectedThreadSummaryProvider)?.scopedId,
    );
    final before = _selectionWhenWidened;
    if (isWide) {
      _selectionWhenWidened ??= selection;
      return;
    }
    if (before == null) return;
    // Wait while the media viewer or Settings is what the reader looks at.
    if (_tab == AppTab.media ||
        _tab == AppTab.settings ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    _selectionWhenWidened = null;
    if (before == selection) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(_selectionLocation);
    });
  }

  Widget _buildWhatsNewBanner(BuildContext context) {
    final pending = ref.watch(whatsNewPendingProvider);
    if (!pending) return const SizedBox.shrink();
    final rawVersion = ref.watch(appVersionProvider);
    final displayVersion = rawVersion.split('+').first;
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(OrbixaIcons.sparkle, size: 16, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Updated to Orbixa $displayVersion',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurface),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(44, 32),
              ),
              onPressed: () => showWhatsNewSheet(context, ref: ref),
              child: const Text("What's New"),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(44, 32),
              ),
              onPressed: () =>
                  ref.read(whatsNewPendingProvider.notifier).dismiss(),
              child: const Text('Dismiss'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDownloadBanner(BuildContext context) {
    final tasks = ref.watch(downloadsListProvider);
    final active = tasks
        .where(
          (t) =>
              t.status == DownloadStatus.queued ||
              t.status == DownloadStatus.downloading,
        )
        .toList();
    if (active.isEmpty) return const SizedBox.shrink();
    final total = tasks.length;
    final done = tasks
        .where((t) => t.status == DownloadStatus.completed)
        .length;
    final current = (done + 1).clamp(1, total);
    final filename = active
        .map((task) => task.filename.trim())
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () {
        _openMediaSection(2);
        if (_tab != AppTab.media) _openTab(AppTab.media);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  filename.isEmpty
                      ? 'Downloading $current of $total'
                      : 'Downloading $current of $total · $filename',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Shows which privacy switches are on, and opens the drawer that holds them.
  Widget _buildPhoneStatusButton() {
    final stealth = ref.watch(stealthPrivacyModeProvider);
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final ephemeral = ref.watch(ephemeralModeProvider);
    if (!stealth && !offlineOnly && !ephemeral) {
      // As wide as the button on the other side, so the title stays centered.
      return const SizedBox(width: kToolbarHeight);
    }
    return IconButton(
      tooltip: [
        if (offlineOnly) 'Offline Mode: On',
        if (stealth) 'Stealth Privacy: On',
        if (ephemeral) 'Zero-Trace Ephemeral Mode: On',
      ].join('\n'),
      icon: Icon(
        offlineOnly
            ? OrbixaIcons.cloudOff
            : stealth
            ? OrbixaIcons.visibilityOff
            : OrbixaIcons.encryptionOff,
        color: Theme.of(context).colorScheme.primary,
      ),
      onPressed: () {
        ref.read(drawerFocusSwitchProvider.notifier).state = offlineOnly
            ? 'offline'
            : stealth
            ? 'stealth'
            : 'ephemeral';
        _openDrawer();
      },
    );
  }

  int get _effectiveMediaSubTab =>
      (_mediaSubTab == 1 && !ref.watch(archivesEnabledProvider))
      ? 0
      : _mediaSubTab;

  Widget _buildMediaTabs() => OrbixaTabStrip(
    tabs: {
      0: 'Library',
      if (ref.watch(archivesEnabledProvider)) 1: 'Archives',
      2: 'Downloads',
    },
    selected: _effectiveMediaSubTab,
    onSelected: _openMediaSection,
  );

  Widget _buildPhoneAppBarTitle(BuildContext context) {
    final openTab = _tab;
    if (openTab == AppTab.media) return _buildMediaTabs();
    final openThread = _openThread;
    if (openThread == null && _tab == AppTab.home && _feedBoard == null) {
      return Semantics(
        button: true,
        label: 'Home',
        child: Tooltip(
          message: 'Scroll to top',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => ref.read(homeScrollToTopProvider.notifier).state++,
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: OrbixaLogo(size: 26),
            ),
          ),
        ),
      );
    }
    final showsFeed = _feedBoard != null && _tab != AppTab.saved;
    if (openThread == null && !showsFeed) return Text(openTab.label);
    if (openThread == null) {
      final key = _feedBoard;
      final board = key == null ? null : ref.watch(boardInfoProvider(key));
      final title = '/${board?.boardId ?? ''}/';
      final subtitle = board != null && board.title.isNotEmpty
          ? board.title
          : null;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (subtitle != null)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );
    }
    final title = ref.watch(selectedThreadSummaryProvider)?.displayTitle.trim();
    return Semantics(
      button: true,
      label: 'Scroll to top',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => ref.read(threadHeaderTapProvider.notifier).state++,
        child: Text(
          title == null || title.isEmpty ? 'Thread' : title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }

  Widget _buildPhoneDrawer(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final starredBoards = ref.watch(starredBoardsProvider);
    final openBoard = _tab == AppTab.home ? _feedBoard : null;

    return Drawer(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Orbixa', style: textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text('Read-only reader', style: textTheme.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(OrbixaIcons.search),
                    tooltip: 'Search',
                    onPressed: () {
                      _closeDrawer();
                      ref.read(searchFocusRequestProvider.notifier).state =
                          true;
                      if (_tab != AppTab.search) _openTab(AppTab.search);
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(OrbixaIcons.settings),
              title: const Text('Settings'),
              selected: _tab == AppTab.settings,
              onTap: () {
                _closeDrawer();
                if (_tab != AppTab.settings) _openTab(AppTab.settings);
              },
            ),
            const Divider(height: 1),
            Builder(
              builder: (context) {
                final focusSwitch = ref.watch(drawerFocusSwitchProvider);
                final focusBg = colors.primary.withValues(alpha: 0.08);
                final hasPin =
                    ref.watch(stealthPinHashProvider)?.isNotEmpty ?? false;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      tileColor: focusSwitch == 'stealth' ? focusBg : null,
                      secondary: const Icon(OrbixaIcons.visibilityOff),
                      title: Semantics(
                        label: 'Stealth Privacy Mode',
                        excludeSemantics: true,
                        child: const Text('Stealth'),
                      ),
                      value: ref.watch(stealthPrivacyModeProvider),
                      onChanged: (on) {
                        ref.read(drawerFocusSwitchProvider.notifier).state =
                            null;
                        ref.read(stealthPrivacyModeProvider.notifier).state =
                            on;
                      },
                    ),
                    SwitchListTile(
                      tileColor: focusSwitch == 'ephemeral' ? focusBg : null,
                      secondary: const Icon(OrbixaIcons.shield),
                      title: Semantics(
                        label: 'Zero-Trace Ephemeral Mode',
                        excludeSemantics: true,
                        child: const Text('Zero-Trace'),
                      ),
                      value: ref.watch(ephemeralModeProvider),
                      onChanged: (on) {
                        ref.read(drawerFocusSwitchProvider.notifier).state =
                            null;
                        _setEphemeral(on);
                      },
                    ),
                    SwitchListTile(
                      tileColor: focusSwitch == 'offline' ? focusBg : null,
                      secondary: const Icon(OrbixaIcons.cloudOff),
                      title: Semantics(
                        label: 'Offline Mode',
                        excludeSemantics: true,
                        child: const Text('Offline'),
                      ),
                      value: ref.watch(offlineOnlyProvider),
                      onChanged: (on) {
                        ref.read(drawerFocusSwitchProvider.notifier).state =
                            null;
                        ref.read(offlineOnlyProvider.notifier).state = on;
                      },
                    ),
                    if (hasPin)
                      ListTile(
                        leading: const Icon(OrbixaIcons.lock),
                        title: const Text('Lock now'),
                        onTap: () {
                          _closeDrawer();
                          ref
                                  .read(
                                    stealthLockAuthenticatedProvider.notifier,
                                  )
                                  .state =
                              false;
                        },
                      ),
                  ],
                );
              },
            ),
            if (starredBoards.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  'Starred Boards',
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final fav in starredBoards)
                ListTile(
                  dense: true,
                  title: Text(
                    fav.title.isEmpty ? '/${fav.boardId}/' : fav.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected:
                      openBoard ==
                      (sourceId: fav.sourceId, boardId: fav.boardId),
                  onTap: () {
                    _closeDrawer();
                    _selectStarredBoard(fav);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Hides tabs while the reader moves down a page, and brings them back on the
  /// way up or at the top.
  bool _handlePhoneScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is UserScrollNotification) {
      _phoneScrollDirection = notification.direction;
    }
    final atTop = notification.metrics.pixels <= 24;
    final visible = switch (_phoneScrollDirection) {
      _ when atTop => true,
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle => _phoneBarVisible.value,
    };
    if (visible == _phoneBarVisible.value) return false;
    void show() {
      if (mounted) _phoneBarVisible.value = visible;
    }

    // A list that gets shorter moves the page while it is being laid out.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => show());
    } else {
      show();
    }
    return false;
  }

  Widget _buildPhoneScaffold(BuildContext context) {
    final glass = OrbixaChrome.floats(context);
    final colors = Theme.of(context).colorScheme;
    final isDrillIn = _isDrillIn;
    final hasBackArrow = isDrillIn || _tab == AppTab.settings;
    return PopScope(
      // The router goes back within a tab. The start of a tab leads to Home,
      // and a board tab of Home to all starred boards.
      canPop: _tab == AppTab.home && _feedBoard == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handlePhoneBack();
      },
      child: BackButtonListener(
        onBackButtonPressed: _closeDrawerOnBack,
        child: Scaffold(
          key: _phoneScaffold,
          extendBody: glass,
          drawer: _buildPhoneDrawer(context),
          // On a page above another, a swipe goes back instead.
          drawerEnableOpenDragGesture: !hasBackArrow,
          appBar: AppBar(
            flexibleSpace: OrbixaChrome(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            centerTitle: _tab != AppTab.media,
            titleSpacing: 0,
            leading: hasBackArrow
                ? IconButton(
                    icon: const Icon(OrbixaIcons.arrowBack),
                    tooltip: 'Back',
                    onPressed: _handlePhoneBack,
                  )
                : IconButton(
                    icon: const Icon(OrbixaIcons.menu),
                    tooltip: 'Navigation menu',
                    onPressed: _openDrawer,
                  ),
            title: _buildPhoneAppBarTitle(context),
            actions: [
              if (_tab == AppTab.home && _openThread == null)
                IconButton(
                  icon: const Icon(OrbixaIcons.search),
                  tooltip: 'Search',
                  onPressed: () {
                    ref.read(searchFocusRequestProvider.notifier).state = true;
                    _openTab(AppTab.search);
                  },
                ),
              _buildPhoneStatusButton(),
            ],
          ),
          body: NotificationListener<ScrollNotification>(
            onNotification: _handlePhoneScroll,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _phoneSwipeBackDeltaX = 0,
              onHorizontalDragUpdate: (details) {
                _phoneSwipeBackDeltaX += details.delta.dx;
              },
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity > 280 || _phoneSwipeBackDeltaX > 64) {
                  if (hasBackArrow) {
                    _handlePhoneBack();
                  } else {
                    _openDrawer();
                  }
                }
                _phoneSwipeBackDeltaX = 0;
              },
              child: SafeArea(
                top: false,
                bottom: false,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _phoneBarVisible,
                  builder: (context, _, _) {
                    final mq = MediaQuery.of(context);
                    // extendBody already reports the floating bar's full height
                    // as padding.bottom. Adding the bar height again left a
                    // large empty band above the tabs.
                    final barPad = glass && _tab != AppTab.settings
                        ? mq.padding.bottom
                        : 0.0;
                    // The shell already lifted the page above the floating bar.
                    // Child lists must not add that same inset again.
                    final bodyMq = barPad > 0
                        ? mq.copyWith(padding: mq.padding.copyWith(bottom: 0))
                        : mq;
                    return MediaQuery(
                      data: bodyMq,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: barPad),
                        child: Stack(
                          children: [
                            Column(
                              children: [
                                _buildWhatsNewBanner(context),
                                _buildDownloadBanner(context),
                                Expanded(
                                  child: PhonePagesScope(
                                    visible: true,
                                    mediaSection: _effectiveMediaSubTab,
                                    child: widget.navigationShell,
                                  ),
                                ),
                              ],
                            ),
                            if (ref.watch(pinnedMediaProvider)
                                case final pinned?)
                              PinnedMediaPipWindow(attachment: pinned),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          bottomNavigationBar: _tab == AppTab.settings
              ? null
              : ValueListenableBuilder<bool>(
                  valueListenable: _phoneBarVisible,
                  builder: (context, visible, _) => OrbixaTabBar(
                    selected: _tab,
                    visible: visible,
                    onSelected: _openTab,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildWideContextRail(
    BuildContext context, {
    required Board? board,
    required Thread? thread,
    required List<Favorite> starredBoards,
  }) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: 280,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (thread != null) ...[
            _WideContextModule(
              title: 'Thread Context',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    thread.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '/${thread.boardId}/ · No.${thread.threadId}',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        OrbixaIcons.replies,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${thread.replyCount} replies',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        OrbixaIcons.image,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${thread.imageCount} media',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (starredBoards.isNotEmpty)
            _WideContextModule(
              title: 'Starred Boards',
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  for (var i = 0; i < starredBoards.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    InkWell(
                      onTap: () => _selectStarredBoard(starredBoards[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                starredBoards[i].title.isEmpty
                                    ? '/${starredBoards[i].boardId}/'
                                    : starredBoards[i].title.startsWith(
                                        '/${starredBoards[i].boardId}/',
                                      )
                                    ? starredBoards[i].title
                                    : '/${starredBoards[i].boardId}/ — ${starredBoards[i].title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  color:
                                      board?.scopedId ==
                                          '${starredBoards[i].sourceId}:${starredBoards[i].boardId}'
                                      ? colors.primary
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _withColumnHeader({
    required String title,
    required Widget child,
    Widget? leading,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WideColumnHeader(title: title, leading: leading),
        Expanded(child: child),
      ],
    );
  }

  Widget _wrapCenteredReadingColumn(
    BuildContext context,
    Widget child, {
    required bool centerSingleColumn,
  }) {
    if (!centerSingleColumn) return Expanded(child: child);
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          decoration: BoxDecoration(
            border: Border.symmetric(
              vertical: BorderSide(color: colors.outlineVariant),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  /// iPad chrome that follows the X landscape recording: avatar, centered
  /// mark, underline board tabs, one reading column, and a floating tab pill.
  /// Opening a thread still slides the catalog away; Back, a swipe, or the
  /// system back gesture returns to the catalog.
  Widget _buildIpadScaffold(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final starredBoards = ref.watch(starredBoardsProvider);
    final threadOpen =
        thread != null &&
        (_tab == AppTab.home || _tab == AppTab.search || _tab == AppTab.saved);
    final showHomeTabs =
        !threadOpen && _tab == AppTab.home && starredBoards.isNotEmpty;
    final hasBackArrow = threadOpen || _isDrillIn || _tab == AppTab.settings;

    Widget readingColumn(Widget child) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.symmetric(
                vertical: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: child,
          ),
        ),
      );
    }

    final catalog = HomeFeed(
      board: board,
      showBoardTabs: false,
      foldTools: true,
    );
    final threadPane = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _threadDrawerSwipeDeltaX = 0,
      onHorizontalDragUpdate: (details) {
        _threadDrawerSwipeDeltaX += details.delta.dx;
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity > 280 || _threadDrawerSwipeDeltaX > 64) {
          _returnFromThreadDrawer();
        }
        _threadDrawerSwipeDeltaX = 0;
      },
      child: const SelectedThreadPane(showTitle: false),
    );

    final Widget body;
    if (_tab == AppTab.media) {
      body = readingColumn(
        Column(
          children: [
            _buildMediaTabs(),
            const Divider(height: 1),
            Expanded(child: MediaSections(section: _effectiveMediaSubTab)),
          ],
        ),
      );
    } else if (_tab == AppTab.settings) {
      body = readingColumn(const SettingsScreen());
    } else if (_tab == AppTab.search && _feedBoard == null && !threadOpen) {
      body = readingColumn(const SearchPane());
    } else if (_tab == AppTab.saved && !threadOpen) {
      body = readingColumn(const SavedPane());
    } else {
      body = Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: threadOpen,
            child: readingColumn(
              _tab == AppTab.home
                  ? catalog
                  : _tab == AppTab.search
                  ? const SelectedCatalogPane(showBoardTabs: false)
                  : const SavedPane(),
            ),
          ),
          if (threadOpen) readingColumn(threadPane),
        ],
      );
    }

    return BackButtonListener(
      onBackButtonPressed: () async {
        if (_ipadScaffold.currentState?.isDrawerOpen ?? false) {
          _ipadScaffold.currentState!.closeDrawer();
          return true;
        }
        if (!threadOpen) return false;
        _returnFromThreadDrawer();
        return true;
      },
      child: PopScope(
        canPop: !threadOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _returnFromThreadDrawer();
        },
        child: Scaffold(
          key: _ipadScaffold,
          backgroundColor: Colors.black,
          extendBody: true,
          drawer: _buildPhoneDrawer(context),
          drawerEnableOpenDragGesture: !hasBackArrow,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                SizedBox(
                  height: 52,
                  child: NavigationToolbar(
                    leading: hasBackArrow
                        ? IconButton(
                            icon: const Icon(OrbixaIcons.arrowBack),
                            tooltip: 'Back',
                            onPressed: threadOpen
                                ? _returnFromThreadDrawer
                                : _handlePhoneBack,
                          )
                        : IconButton(
                            tooltip: 'Navigation menu',
                            onPressed: _openDrawer,
                            icon: CircleAvatar(
                              radius: 16,
                              backgroundColor: colors.surfaceContainerHighest,
                              child: const OrbixaLogo(size: 22),
                            ),
                          ),
                    middle: const OrbixaLogo(size: 26),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_tab == AppTab.home && !threadOpen)
                          IconButton(
                            icon: const Icon(OrbixaIcons.search),
                            tooltip: 'Search',
                            onPressed: () {
                              ref
                                      .read(searchFocusRequestProvider.notifier)
                                      .state =
                                  true;
                              _openTab(AppTab.search);
                            },
                          ),
                        _buildPhoneStatusButton(),
                      ],
                    ),
                  ),
                ),
                if (showHomeTabs)
                  CatalogBoardTabs(board: board, onSelected: _openSelectedFeed),
                if (threadOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      thread.displayTitle.trim().isEmpty
                          ? 'Thread'
                          : thread.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                _buildWhatsNewBanner(context),
                _buildDownloadBanner(context),
                Expanded(child: body),
              ],
            ),
          ),
          bottomNavigationBar: _tab == AppTab.settings
              ? null
              : OrbixaTabBar(selected: _tab, onSelected: _openTab),
        ),
      ),
    );
  }

  Widget _buildTabletScaffold(BuildContext context, double viewportWidth) {
    final isExtendedRail = viewportWidth >= 1200;
    final navRailWidth = isExtendedRail ? 200.0 : 76.0;
    const navDividerWidth = 1.0;
    const dividerWidth = 1.0;

    final isCompactTablet = viewportWidth < 1100;
    final threadDrawer = _threadDrawerLayout(viewportWidth);
    final sessionPanes = isCompactTablet || threadDrawer;
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final starredBoards = ref.watch(starredBoardsProvider);
    final pinnedMedia = ref.watch(pinnedMediaProvider);
    final panes = _panes(
      compact: isCompactTablet,
      threadDrawer: threadDrawer,
      persistedSideCollapsed: ref.watch(tabletLeftCollapsedProvider),
      persistedCatalogCollapsed: ref.watch(tabletCatalogCollapsedProvider),
      hasBoard: board != null,
      hasThread: thread != null,
    );
    final showSide = panes.side;
    final showCatalog = panes.catalog;
    final showThread = panes.thread;
    final threadFills =
        threadDrawer &&
        thread != null &&
        showThread &&
        !showSide &&
        !showCatalog;
    final showsFeedNow = _tab == AppTab.home || _tab == AppTab.search;
    final slideSide = threadDrawer && _hasSidePane && thread != null;
    final slideCatalog = threadDrawer && showsFeedNow && thread != null;
    final visiblePaneCount =
        (showSide ? 1 : 0) + (showCatalog ? 1 : 0) + (showThread ? 1 : 0);
    // Beside a feed on its own the panel fits sooner than beside a thread too.
    final showRightContextRail =
        !threadFills &&
        viewportWidth >= (visiblePaneCount == 1 ? 1000 : 1360) &&
        (_tab == AppTab.home || _hasSidePane) &&
        pinnedMedia == null &&
        visiblePaneCount <= 2 &&
        (thread != null || starredBoards.isNotEmpty);
    final rightRailReserve = showRightContextRail ? 281.0 : 0.0;
    final leftPanelWidth = ref.watch(tabletLeftPanelWidthProvider);
    final centerPanelWidth = ref.watch(tabletCenterPanelWidthProvider);

    final panelAreaWidth =
        viewportWidth - navRailWidth - navDividerWidth - rightRailReserve;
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

    final activeDividers = (showSide ? 1 : 0) + (showCatalog ? 1 : 0);
    final trailingThread = showThread && (showSide || showCatalog);
    final threadReserve = trailingThread ? minThreadWidth : 0.0;
    final reservedCenterMin = showCatalog && showThread ? minCenterWidth : 0.0;

    final leftMax =
        (panelAreaWidth -
                threadReserve -
                reservedCenterMin -
                dividerWidth * (activeDividers > 0 ? activeDividers - 1 : 0))
            .clamp(minLeftWidth, 420.0);
    final effectiveLeftWidth = (showSide || slideSide)
        ? leftPanelWidth.clamp(minLeftWidth, leftMax)
        : 0.0;
    final centerMax =
        (panelAreaWidth -
                (showSide ? effectiveLeftWidth : 0.0) -
                threadReserve -
                dividerWidth * (showSide && showCatalog ? 1 : 0))
            .clamp(minCenterWidth, 680.0);
    final effectiveCenterWidth = (showCatalog || slideCatalog)
        ? centerPanelWidth.clamp(minCenterWidth, centerMax)
        : 0.0;
    final centerSingleColumn = visiblePaneCount == 1 && panelAreaWidth > 680;
    final showsFeed = _tab == AppTab.home || _tab == AppTab.search;
    // Room for large menu labels. Under an icon the theme's small ones fit.
    final menuLabel = isExtendedRail
        ? Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w400)
        : null;

    return BackButtonListener(
      onBackButtonPressed: () async {
        if (!threadFills) return false;
        _returnFromThreadDrawer();
        return true;
      },
      child: PopScope(
        canPop: !threadFills,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _returnFromThreadDrawer();
        },
        child: Scaffold(
          body: SafeArea(
            child: Builder(
              builder: (context) {
                final sideLast = showSide && !showCatalog && !showThread;
                final catalogLast = showCatalog && !showThread;
                final sideToggle = _hasSidePane
                    ? IconButton(
                        icon: Icon(
                          showSide ? OrbixaIcons.menuOpen : OrbixaIcons.menu,
                          size: 20,
                        ),
                        tooltip: 'Toggle ${_tab.label} Panel (Ctrl+B / Cmd+B)',
                        onPressed: () =>
                            _toggleLeftPanel(sessionPanes, showSide),
                      )
                    : null;
                final sidePane = _withColumnHeader(
                  title: _tab.label,
                  leading: sideToggle,
                  child: _tab == AppTab.search
                      ? const SearchPane()
                      : const SavedPane(),
                );
                final catalogToggle =
                    (_tab == AppTab.home || _tab == AppTab.search)
                    ? IconButton(
                        icon: Icon(
                          showCatalog
                              ? OrbixaIcons.sidebarLit
                              : OrbixaIcons.sidebar,
                          size: 20,
                        ),
                        tooltip: 'Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)',
                        onPressed: () =>
                            _toggleCatalogPanel(sessionPanes, showCatalog),
                      )
                    : null;
                final feedPane = _withColumnHeader(
                  title: showsFeed && board != null
                      ? '/${board.boardId}/'
                      : 'Home',
                  leading: catalogToggle,
                  child: _tab == AppTab.home
                      ? HomeFeed(board: board)
                      : const SelectedCatalogPane(showBoardTabs: false),
                );
                final threadPane = _withColumnHeader(
                  title: thread == null
                      ? 'Thread'
                      : (thread.displayTitle.trim().isEmpty
                            ? 'Thread'
                            : thread.displayTitle),
                  leading: threadFills
                      ? IconButton(
                          icon: const Icon(OrbixaIcons.arrowBack),
                          tooltip: 'Back',
                          onPressed: _returnFromThreadDrawer,
                        )
                      : showCatalog
                      ? null
                      : (catalogToggle ?? (showSide ? null : sideToggle)),
                  child: const SelectedThreadPane(showTitle: false),
                );
                final sectionBody = switch (_tab) {
                  AppTab.media => _withColumnHeader(
                    title: 'Media',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildMediaTabs(),
                        const Divider(height: 1),
                        Expanded(
                          child: MediaSections(section: _effectiveMediaSubTab),
                        ),
                      ],
                    ),
                  ),
                  AppTab.settings => _withColumnHeader(
                    title: 'Settings',
                    child: const SettingsScreen(),
                  ),
                  _ => Row(
                    children: [
                      if (showSide || slideSide) ...[
                        if (slideSide)
                          _SlideAwayPane(
                            visible: showSide,
                            width: effectiveLeftWidth,
                            child: sidePane,
                          )
                        else
                          sideLast
                              ? _wrapCenteredReadingColumn(
                                  context,
                                  sidePane,
                                  centerSingleColumn: centerSingleColumn,
                                )
                              : SizedBox(
                                  width: effectiveLeftWidth,
                                  child: sidePane,
                                ),
                        if (showSide && !sideLast)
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
                                        .read(
                                          tabletLeftPanelWidthProvider.notifier,
                                        )
                                        .state =
                                    280.0,
                          ),
                      ],
                      if (showCatalog || slideCatalog) ...[
                        if (slideCatalog && !catalogLast)
                          _SlideAwayPane(
                            visible: showCatalog,
                            width: effectiveCenterWidth,
                            child: feedPane,
                          )
                        else
                          catalogLast
                              ? _wrapCenteredReadingColumn(
                                  context,
                                  feedPane,
                                  centerSingleColumn: centerSingleColumn,
                                )
                              : SizedBox(
                                  width: effectiveCenterWidth,
                                  child: feedPane,
                                ),
                        if (showCatalog && !catalogLast)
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
                                          tabletCenterPanelWidthProvider
                                              .notifier,
                                        )
                                        .state =
                                    360.0,
                          ),
                      ],
                      if (showThread)
                        _wrapCenteredReadingColumn(
                          context,
                          threadFills
                              ? GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onHorizontalDragStart: (_) =>
                                      _threadDrawerSwipeDeltaX = 0,
                                  onHorizontalDragUpdate: (details) {
                                    _threadDrawerSwipeDeltaX +=
                                        details.delta.dx;
                                  },
                                  onHorizontalDragEnd: (details) {
                                    final velocity =
                                        details.primaryVelocity ?? 0;
                                    if (velocity > 280 ||
                                        _threadDrawerSwipeDeltaX > 64) {
                                      _returnFromThreadDrawer();
                                    }
                                    _threadDrawerSwipeDeltaX = 0;
                                  },
                                  child: threadPane,
                                )
                              : threadPane,
                          // A full-screen thread uses the width the catalog left,
                          // instead of the 640px single-column reading cap.
                          centerSingleColumn:
                              centerSingleColumn && !threadFills,
                        ),
                    ],
                  ),
                };

                final touchTablet = OrbixaTheme.usesIpadChrome(context);
                final holdRight =
                    touchTablet &&
                    ref.watch(tabletHoldingHandProvider) != 'left';
                final rail = NavigationRail(
                  extended: isExtendedRail,
                  minWidth: 76,
                  minExtendedWidth: 200,
                  leading: const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 8),
                    child: OrbixaLogo(size: 28),
                  ),
                  trailing: Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Three icon buttons need about 156px. A short rail,
                        // such as phone landscape, keeps them in one menu.
                        final compact = constraints.maxHeight < 156;
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: compact
                                ? _buildRailPrivacyMenu(context)
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildOfflineToggleButton(context),
                                      _buildStealthToggleButton(context),
                                      _buildEphemeralToggleButton(context),
                                    ],
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                  selectedIndex: _tab.index,
                  onDestinationSelected: (index) =>
                      _openTab(AppTab.values[index]),
                  selectedLabelTextStyle: menuLabel?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelTextStyle: menuLabel,
                  labelType:
                      isExtendedRail || MediaQuery.sizeOf(context).height < 500
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  destinations: [
                    for (final tab in AppTab.values)
                      NavigationRailDestination(
                        padding: EdgeInsets.symmetric(
                          vertical: isExtendedRail ? 6 : 0,
                        ),
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.selectedIcon),
                        label: Text(tab.label),
                      ),
                  ],
                );
                const railDivider = VerticalDivider(
                  width: navDividerWidth,
                  thickness: 1,
                );
                final panes = Expanded(
                  child: Column(
                    children: [
                      _buildWhatsNewBanner(context),
                      _buildDownloadBanner(context),
                      Expanded(child: sectionBody),
                      if (touchTablet)
                        IpadThumbDock(
                          onSearch: () {
                            _openTab(AppTab.search);
                            ref
                                    .read(searchFocusRequestProvider.notifier)
                                    .state =
                                true;
                          },
                          onRefresh: _refreshActiveData,
                          onBookmark: () {
                            final open = ref.read(
                              selectedThreadSummaryProvider,
                            );
                            if (open != null)
                              toggleBookmark(context, ref, open);
                          },
                        ),
                    ],
                  ),
                );
                return Row(
                  children: [
                    if (!holdRight) ...[rail, railDivider],
                    panes,
                    if (showRightContextRail) ...[
                      const VerticalDivider(width: 1, thickness: 1),
                      _buildWideContextRail(
                        context,
                        board: board,
                        thread: thread,
                        starredBoards: starredBoards,
                      ),
                    ],
                    if (pinnedMedia case final pinned?)
                      PinnedMediaSidePane(attachment: pinned),
                    if (holdRight) ...[railDivider, rail],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Slides a catalog or side list off to the left and gives its width to the
/// thread. The pane stays mounted so its scroll position comes back with it.
class _SlideAwayPane extends StatelessWidget {
  const _SlideAwayPane({
    required this.visible,
    required this.width,
    required this.child,
  });

  final bool visible;
  final double width;
  final Widget child;

  static const _duration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _duration;
    return ClipRect(
      child: AnimatedAlign(
        duration: duration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.centerLeft,
        widthFactor: visible ? 1 : 0,
        child: AnimatedSlide(
          duration: duration,
          curve: Curves.easeOutCubic,
          offset: visible ? Offset.zero : const Offset(-1, 0),
          child: IgnorePointer(
            ignoring: !visible,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );
  }
}

class _WideColumnHeader extends StatelessWidget {
  const _WideColumnHeader({required this.title, this.leading});

  final String title;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              ?leading,
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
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
        width: 1,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(width: 1, color: dividerColor),
            Positioned(
              left: -6,
              right: -6,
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
                  const Icon(OrbixaIcons.lock, size: 36),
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

class _WideContextModule extends StatelessWidget {
  const _WideContextModule({
    required this.title,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 0, 14, 14),
  });

  final String title;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Text(
            title,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        Padding(padding: padding, child: child),
        const Divider(height: 1),
      ],
    );
  }
}

/// The phone's tabs. On iPhone they float, and scrolling down leaves only Home
/// and Search. On Android they sit on the bottom edge, shrink, and keep names.
class OrbixaTabBar extends StatelessWidget {
  const OrbixaTabBar({
    super.key,
    required this.selected,
    required this.onSelected,
    this.visible = true,
  });

  final AppTab selected;
  final ValueChanged<AppTab> onSelected;

  /// Whether every tab shows at full size.
  final bool visible;

  /// Settings opens from the side drawer.
  static final _tabs = [
    for (final tab in AppTab.values)
      if (tab != AppTab.settings) tab,
  ];

  static const _collapsedTabs = [AppTab.home, AppTab.search];

  static const _duration = Duration(milliseconds: 200);

  static const double expandedHeight = 64;
  static const double collapsedHeight = 52;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final glass = OrbixaChrome.floats(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : _duration;
    // A screen reader needs every tab within reach at all times.
    final compact = !visible && !MediaQuery.accessibleNavigationOf(context);

    Widget tabButton(AppTab tab) => _OrbixaTab(
      icon: tab.icon,
      selectedIcon: tab.selectedIcon,
      label: tab.label,
      selected: selected == tab,
      // Android keeps the names. Only the floating bar drops to icons.
      compact: glass && compact,
      onTap: () => onSelected(tab),
    );
    final row = Row(
      children: [for (final tab in _tabs) Expanded(child: tabButton(tab))],
    );
    if (!glass) {
      return OrbixaChrome(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            height: compact ? 56 : expandedHeight,
            child: row,
          ),
        ),
      );
    }

    Widget floating(Widget child) => RepaintBoundary(
      child: OrbixaChrome(
        radius: BorderRadius.circular(28),
        border: Border.all(color: colors.outlineVariant),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(6, 0, 6, bottom + 6),
      child: SizedBox(
        height: compact ? collapsedHeight : expandedHeight,
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: compact
              ? Row(
                  key: const ValueKey('collapsed'),
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final tab in _collapsedTabs)
                      SizedBox.square(
                        dimension: collapsedHeight,
                        child: floating(tabButton(tab)),
                      ),
                  ],
                )
              : KeyedSubtree(
                  key: const ValueKey('expanded'),
                  child: floating(row),
                ),
        ),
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
    this.compact = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const size = 22.0;
    final iconTheme = selected
        ? OrbixaTheme.neonIcon(colors.brightness, size: size)
        : IconThemeData(
            color: colors.onSurfaceVariant.withValues(alpha: 0.78),
            size: size,
          );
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
        child: Center(
          child: IconTheme(
            data: iconTheme,
            child: compact
                ? Icon(selected ? selectedIcon : icon)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(selected ? selectedIcon : icon),
                      const SizedBox(height: 2),
                      ExcludeSemantics(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: selected
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
