import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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
/// Every platform shares the same reading layout. A phone shows one page at a
/// time, and the router keeps track of them. Wide windows show a centered
/// reading column. Opening a thread there hides the catalog so the posts fill
/// the column.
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

  GlobalKey<ScaffoldState> get _drawerScaffold {
    if (_ipadScaffold.currentState != null) return _ipadScaffold;
    return _phoneScaffold;
  }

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
      _phoneScrollDirection = ScrollDirection.idle;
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

  /// The board and thread each wide tab showed when the reader left it.
  final _wideTabSelections = <AppTab, ({Board? board, Thread? thread})>{};

  static bool _isReadingTab(AppTab tab) =>
      tab == AppTab.home || tab == AppTab.search || tab == AppTab.saved;

  /// Opens a tab where it was left. Pressing the open tab again goes back to its
  /// start.
  void _openTab(AppTab tab) {
    _phoneBarVisible.value = true;
    _phoneScrollDirection = ScrollDirection.idle;
    final current = _tab;
    if (_ipadScaffold.currentState != null && tab != current) {
      final boards = ref.read(selectedBoardProvider.notifier);
      final threads = ref.read(selectedThreadSummaryProvider.notifier);
      if (_isReadingTab(current)) {
        _wideTabSelections[current] = (
          board: ref.read(selectedBoardProvider),
          thread: ref.read(selectedThreadSummaryProvider),
        );
      }
      if (_isReadingTab(tab)) {
        final saved = _wideTabSelections[tab];
        if (saved != null) {
          boards.state = saved.board;
          threads.state = saved.thread;
        } else if (tab == AppTab.search || tab == AppTab.saved) {
          // A thread opened in another tab must not cover this tab's list.
          threads.state = null;
        }
      }
    }
    widget.navigationShell.goBranch(tab.index, initialLocation: tab == current);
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

  /// Closes the full-screen thread and brings the catalog or list back.
  void _returnFromThreadDrawer() {
    ref.read(selectedThreadSummaryProvider.notifier).state = null;
    if (_openThread == null) return;
    context.go(
      _tab == AppTab.saved
          ? AppTab.saved.location
          : feedLocation(ref.read(selectedBoardProvider), tab: _tab),
    );
  }

  void _toggleDrawer() {
    final scaffold = _drawerScaffold.currentState;
    if (scaffold == null) return;
    if (scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    } else {
      scaffold.openDrawer();
    }
  }

  void _showCatalog() {
    if (_ipadScaffold.currentState != null &&
        ref.read(selectedThreadSummaryProvider) != null &&
        (_tab == AppTab.home ||
            _tab == AppTab.search ||
            _tab == AppTab.saved)) {
      _returnFromThreadDrawer();
    }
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
    final wideThread =
        _ipadScaffold.currentState != null &&
        ref.read(selectedThreadSummaryProvider) != null;
    if (wideThread) {
      ref.read(selectedThreadSummaryProvider.notifier).state = null;
    }
    if (_tab != AppTab.home || _openThread != null) _openSelectedFeed();
    ref.read(catalogFilterFocusRequestProvider.notifier).state = true;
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

  @override
  Widget build(BuildContext context) {
    ref.watch(encryptedDnsSyncProvider);
    final size = MediaQuery.sizeOf(context);
    DevicePerformance.applyForViewport(size);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true):
            _toggleDrawer,
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true):
            _toggleDrawer,
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            _showCatalog,
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true):
            _showCatalog,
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
                    OrbixaTheme.showsApplePencilSettings &&
                            MediaQuery.sizeOf(context).shortestSide >= 600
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
                        : _buildIpadScaffold(context),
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
    _wideTabSelections.clear();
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

  /// Wide-window chrome on every platform: avatar, centered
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
      body = readingColumn(
        SearchPane(
          onBoardSelected: () => context.go(
            feedLocation(ref.read(selectedBoardProvider), tab: AppTab.search),
          ),
        ),
      );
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
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      body,
                      if (ref.watch(pinnedMediaProvider) case final pinned?)
                        PinnedMediaPipWindow(attachment: pinned),
                    ],
                  ),
                ),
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

/// The floating tabs on every platform. Scrolling down leaves only Home and
/// Search.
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
      compact: compact,
      onTap: () => onSelected(tab),
    );
    final row = Row(
      children: [for (final tab in _tabs) Expanded(child: tabButton(tab))],
    );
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
          if (defaultTargetPlatform == TargetPlatform.android) {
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
