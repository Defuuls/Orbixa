import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';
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
import 'app_router.dart';
import 'library_service.dart';
import 'phone_pages.dart';
import 'providers.dart';
import 'theme.dart';

/// Everything around the pages: the header, the tab bar or the side menu.
///
/// A phone shows one page at a time, and the router keeps track of them. A wide
/// screen shows the board and thread that were opened last side by side.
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

  // 0 = Browse, 1 = Media, 2 = Archives, 3 = Downloads, 4 = Settings
  int _section = 0;
  // Portrait iPad overrides. Null follows the selection: boards until a
  // thread is open, catalog once a board is chosen.
  bool? _portraitBoardsCollapsed;
  bool? _portraitCatalogCollapsed;
  String? _trackedBoardId;
  String? _trackedThreadId;
  double _phoneSwipeBackDeltaX = 0;
  bool _phoneBarVisible = true;

  /// What was open when the wide layout appeared, or null on a phone. The
  /// router doesn't follow what is opened side by side.
  ({String? board, String? thread})? _selectionWhenWidened;

  PhoneTab get _phoneTab =>
      PhoneTab.values[widget.navigationShell.currentIndex];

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

  /// Whether the list of boards is open, with nothing on top of it.
  bool get _onBoards => widget.state.uri.path == boardsLocation;

  String get _selectionLocation => locationOf(
    board: ref.read(selectedBoardProvider),
    thread: ref.read(selectedThreadSummaryProvider),
  );

  void _handlePhoneBack() {
    if (_phoneTab != PhoneTab.browse) {
      _setSection(0);
    } else if (!_onBoards) {
      context.pop();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _section = _firstSectionOf(_phoneTab);
  }

  @override
  void didUpdateWidget(OrbixaShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.uri != oldWidget.state.uri) _phoneBarVisible = true;
    // A link or a page can switch tabs too, not only the menu.
    if (_tabOf(_section) != _phoneTab) _section = _firstSectionOf(_phoneTab);
  }

  static PhoneTab _tabOf(int section) => switch (section) {
    0 => PhoneTab.browse,
    4 => PhoneTab.settings,
    _ => PhoneTab.media,
  };

  int _firstSectionOf(PhoneTab tab) => switch (tab) {
    PhoneTab.browse => 0,
    PhoneTab.media => 1 + _mediaSubTab,
    PhoneTab.settings => 4,
  };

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

  /// Opens a part of the app, and [location] in it when given.
  void _setSection(int section, {String? location}) {
    final resolved = (section == 2 && !ref.read(archivesEnabledProvider))
        ? 1
        : section;
    setState(() {
      _section = resolved;
      _phoneBarVisible = true;
      if (_tabOf(resolved) == PhoneTab.media) _mediaSubTab = resolved - 1;
    });
    if (location != null) {
      context.go(location);
    } else if (_tabOf(resolved) != _phoneTab) {
      widget.navigationShell.goBranch(_tabOf(resolved).index);
    }
  }

  void _openSelectedFeed() =>
      _setSection(0, location: feedLocation(ref.read(selectedBoardProvider)));

  void _selectStarredBoard(Favorite fav, {bool openCatalog = true}) {
    ref
        .read(libraryServiceProvider)
        .openFavoriteBoard(fav, keepThreadAndFilter: true);
    if (openCatalog) _openSelectedFeed();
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
    if (_section != 0 || _onBoards) _openSelectedFeed();
    if (ref.read(tabletCatalogCollapsedProvider)) {
      ref.read(tabletCatalogCollapsedProvider.notifier).state = false;
    }
    setState(() => _portraitCatalogCollapsed = false);
    ref.read(catalogFilterFocusRequestProvider.notifier).state = true;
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
          ref.read(libraryServiceProvider).clearHistoryAndSearch();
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
              return _withHiddenPages(_StealthPinGate(expectedHash: pinHash));
            }
            if (_isAppSwitcherHidden) {
              return _withHiddenPages(
                Scaffold(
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
                ),
              );
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 600;
                _noteLayout(isWide: isTablet);
                if (isTablet) {
                  return _withHiddenPages(
                    _buildTabletScaffold(context, constraints.maxWidth),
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
    if (_section != 0 || !(ModalRoute.isCurrentOf(context) ?? true)) return;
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
            Icon(
              Icons.auto_awesome_rounded,
              size: 16,
              color: colors.onSurfaceVariant,
            ),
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
        color: anyActive ? colors.primary : colors.onSurface,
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
            ref.read(libraryServiceProvider).clearHistoryAndSearch();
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

  int get _effectiveMediaSubTab =>
      (_mediaSubTab == 1 && !ref.watch(archivesEnabledProvider))
      ? 0
      : _mediaSubTab;

  Widget _buildPhoneAppBarTitle(BuildContext context) {
    if (_phoneTab == PhoneTab.settings) {
      return const Text('Settings');
    }
    if (_phoneTab == PhoneTab.media) {
      final archivesEnabled = ref.watch(archivesEnabledProvider);
      return _PhoneHeaderTabs(
        tabs: [
          const _PhoneHeaderTab(value: 0, label: 'Library'),
          if (archivesEnabled)
            const _PhoneHeaderTab(value: 1, label: 'Archives'),
          const _PhoneHeaderTab(value: 2, label: 'Downloads'),
        ],
        selected: _effectiveMediaSubTab,
        onSelected: (value) => _setSection(1 + value),
      );
    }

    if (_onBoards) {
      return const Text('Boards');
    }
    final openThread = _openThread;
    if (openThread == null) {
      final key = _feedBoard;
      final board = key == null ? null : ref.watch(boardInfoProvider(key));
      final title = board != null ? '/${board.boardId}/' : 'Starred';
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
    final thread = ref.watch(selectedThreadSummaryProvider);
    final threadLabel =
        thread != null &&
            threadKeyOf(thread) == openThread &&
            thread.displayTitle.isNotEmpty
        ? thread.displayTitle
        : '#${openThread.threadId}';
    return Text(
      threadLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium,
    );
  }

  Widget _buildPhoneDrawer(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    final starredBoards = ref.watch(starredBoardsProvider);
    final selectedBoard = ref.watch(selectedBoardProvider);

    void navigate(int section, {String? location}) {
      Navigator.of(context).pop();
      _setSection(section, location: location);
    }

    return Drawer(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Orbixa', style: textTheme.titleLarge),
                  const SizedBox(height: 2),
                  Text('Read-only reader', style: textTheme.bodySmall),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.explore_outlined),
              title: const Text('Boards'),
              selected: _phoneTab == PhoneTab.browse && _onBoards,
              onTap: () => navigate(0, location: boardsLocation),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Media'),
              selected: _section == 1,
              onTap: () => navigate(1),
            ),
            if (archivesEnabled)
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Archives'),
                selected: _section == 2,
                onTap: () => navigate(2),
              ),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Downloads'),
              selected: _section == 3,
              onTap: () => navigate(3),
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              selected: _section == 4,
              onTap: () => navigate(4),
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
                  leading: Icon(
                    Icons.star_rounded,
                    size: 18,
                    color: colors.primary,
                  ),
                  title: Text(
                    '/${fav.boardId}/',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: fav.title.isNotEmpty
                      ? Text(
                          fav.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  selected:
                      selectedBoard?.scopedId ==
                      '${fav.sourceId}:${fav.boardId}',
                  onTap: () {
                    Navigator.of(context).pop();
                    _selectStarredBoard(fav);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  bool _handlePhoneScrollNotification(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final direction = notification.direction;
    if (direction == ScrollDirection.reverse &&
        notification.metrics.pixels > 24 &&
        _phoneBarVisible) {
      setState(() => _phoneBarVisible = false);
    } else if (direction == ScrollDirection.forward && !_phoneBarVisible) {
      setState(() => _phoneBarVisible = true);
    }
    return false;
  }

  Widget _buildPhoneScaffold(BuildContext context) {
    final glass = OrbixaChrome.floats(context);
    final colors = Theme.of(context).colorScheme;
    final isBrowsing = _phoneTab == PhoneTab.browse;
    final isDrillIn = isBrowsing && !_onBoards;
    final showDrawerMenu = isBrowsing && _onBoards;
    return PopScope(
      // The router goes back within a tab. The other tabs lead back to Browse.
      canPop: isBrowsing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setSection(0);
      },
      child: Scaffold(
        extendBody: glass,
        drawer: _buildPhoneDrawer(context),
        appBar: AppBar(
          flexibleSpace: OrbixaChrome(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          centerTitle: isDrillIn,
          titleSpacing: isDrillIn || showDrawerMenu ? 0 : 16,
          leading: isDrillIn
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back',
                  onPressed: _handlePhoneBack,
                )
              : showDrawerMenu
              ? Builder(
                  builder: (ctx) => IconButton(
                    icon: const Icon(Icons.menu),
                    tooltip: 'Navigation menu',
                    onPressed: () => Scaffold.of(ctx).openDrawer(),
                  ),
                )
              : null,
          title: _buildPhoneAppBarTitle(context),
          actions: [_buildPhoneToolsMenu(context)],
        ),
        body: NotificationListener<UserScrollNotification>(
          onNotification: _handlePhoneScrollNotification,
          child: GestureDetector(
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
                        child: PhonePagesScope(
                          visible: true,
                          mediaSection: _effectiveMediaSubTab,
                          child: widget.navigationShell,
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
        ),
        bottomNavigationBar: OrbixaTabBar(
          selectedIndex: _phoneTab.index,
          visible: _phoneBarVisible,
          onSelected: (index) =>
              _setSection(_firstSectionOf(PhoneTab.values[index])),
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
                        Icons.chat_bubble_outline_rounded,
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
                        Icons.image_outlined,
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
                      onTap: () => _selectStarredBoard(
                        starredBoards[i],
                        openCatalog: false,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '/${starredBoards[i].boardId}/',
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color:
                                          board?.scopedId ==
                                              '${starredBoards[i].sourceId}:${starredBoards[i].boardId}'
                                          ? colors.primary
                                          : colors.onSurface,
                                    ),
                                  ),
                                  if (starredBoards[i].title.isNotEmpty)
                                    Text(
                                      starredBoards[i].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: colors.onSurfaceVariant,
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

  Widget _buildTabletScaffold(BuildContext context, double viewportWidth) {
    final isExtendedRail = viewportWidth >= 1200;
    final navRailWidth = isExtendedRail ? 200.0 : 76.0;
    const navDividerWidth = 1.0;
    const dividerWidth = 1.0;

    final isCompactTablet = viewportWidth < 1100;
    final board = ref.watch(selectedBoardProvider);
    final thread = ref.watch(selectedThreadSummaryProvider);
    final starredBoards = ref.watch(starredBoardsProvider);
    final pinnedMedia = ref.watch(pinnedMediaProvider);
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
    final visiblePaneCount =
        (showBoards ? 1 : 0) + (showCatalog ? 1 : 0) + (showThread ? 1 : 0);
    final showRightContextRail =
        viewportWidth >= 1360 &&
        _section == 0 &&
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
    final colors = Theme.of(context).colorScheme;
    final centerSingleColumn = visiblePaneCount == 1 && panelAreaWidth > 680;
    final sectionTitle = switch (_section) {
      0 =>
        board != null
            ? '/${board.boardId}/${board.title.isNotEmpty ? '  ${board.title}' : ''}'
            : 'Boards',
      1 => 'Media',
      2 => 'Archives',
      3 => 'Downloads',
      _ => 'Settings',
    };

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
        title: Row(
          children: [
            if (_section == 0) ...[
              IconButton(
                icon: Icon(showBoards ? Icons.menu : Icons.menu_open, size: 20),
                tooltip: 'Toggle Boards Panel (Ctrl+B / Cmd+B)',
                onPressed: () => _toggleLeftPanel(isCompactTablet, showBoards),
              ),
              IconButton(
                icon: Icon(
                  showCatalog
                      ? Icons.view_sidebar_rounded
                      : Icons.view_sidebar_outlined,
                  size: 20,
                ),
                tooltip: 'Toggle Catalog Panel (Ctrl+\\ / Cmd+\\)',
                onPressed: () =>
                    _toggleCatalogPanel(isCompactTablet, showCatalog),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                sectionTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        actions: [
          _buildOfflineToggleButton(context),
          _buildStealthToggleButton(context),
          _buildEphemeralToggleButton(context),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Builder(
          builder: (context) {
            final archivesEnabled = ref.watch(archivesEnabledProvider);
            final effectiveSection = (!archivesEnabled && _section == 2)
                ? 1
                : _section;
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
                        ? _wrapCenteredReadingColumn(
                            context,
                            const BoardsPane(),
                            centerSingleColumn: centerSingleColumn,
                          )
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
                        ? _wrapCenteredReadingColumn(
                            context,
                            const SelectedCatalogPane(),
                            centerSingleColumn: centerSingleColumn,
                          )
                        : SizedBox(
                            width: effectiveCenterWidth,
                            child: const SelectedCatalogPane(),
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
                  if (showThread)
                    _wrapCenteredReadingColumn(
                      context,
                      const SelectedThreadPane(),
                      centerSingleColumn: centerSingleColumn,
                    ),
                ],
              ),
              1 => const MediaLibraryPane(),
              2 => const ArchivesScreen(),
              3 => const DownloadsScreen(),
              _ => SettingsScreen(
                onNavigateToCatalog: () {
                  ref.read(tabletCatalogCollapsedProvider.notifier).state =
                      false;
                  _openSelectedFeed();
                },
                onNavigateToThread: () =>
                    _setSection(0, location: _selectionLocation),
              ),
            };

            return Row(
              children: [
                NavigationRail(
                  extended: isExtendedRail,
                  minWidth: 76,
                  minExtendedWidth: 200,
                  selectedIndex: railIndex < 0 ? 0 : railIndex,
                  onDestinationSelected: (idx) =>
                      _setSection(railSections[idx]),
                  labelType: isExtendedRail
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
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

class _PhoneHeaderTab {
  const _PhoneHeaderTab({required this.value, required this.label});

  final int value;
  final String label;
}

/// X-style top tab strip with blue active underline (used on Media tab).
class _PhoneHeaderTabs extends StatelessWidget {
  const _PhoneHeaderTabs({
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<_PhoneHeaderTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final tab in tabs)
            InkWell(
              onTap: () => onSelected(tab.value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: tab.value == selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: tab.value == selected
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      height: 3,
                      width: tab.value == selected ? 32 : 0,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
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
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Phone tab bar. Monochrome selected icons on a floating bar (iOS/macOS/Linux)
/// or docked bar (Android), shrinking smoothly while scrolling down.
class OrbixaTabBar extends StatelessWidget {
  const OrbixaTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.visible = true,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool visible;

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
    final compact = !visible;
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      height: compact ? 42 : 52,
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: _OrbixaTab(
                icon: _tabs[i].$1,
                selectedIcon: _tabs[i].$2,
                label: _tabs[i].$3,
                selected: selectedIndex == i,
                compact: compact,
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
    return AnimatedPadding(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(
        compact ? 44 : 12,
        0,
        compact ? 44 : 12,
        bottom + (compact ? 6 : 8),
      ),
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
    final color = selected ? colors.onSurface : colors.onSurfaceVariant;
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
            Icon(
              selected ? selectedIcon : icon,
              size: compact ? 18 : 22,
              color: color,
            ),
            SizedBox(height: compact ? 1 : 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontSize: compact ? 9.5 : 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
