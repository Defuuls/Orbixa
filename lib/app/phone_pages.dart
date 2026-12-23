import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../features/archives/archives_screen.dart';
import '../features/boards/home_feed.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/media_library_pane.dart';
import '../features/saved/saved_pane.dart';
import '../features/search/search_pane.dart';
import '../features/settings/settings_screen.dart';
import '../features/threads/thread_pane.dart';
import 'app_router.dart';
import 'library_service.dart';
import 'providers.dart';

/// Tells the phone pages what the shell shows around them.
class PhonePagesScope extends InheritedWidget {
  const PhonePagesScope({
    super.key,
    required this.visible,
    this.mediaSection = 0,
    required super.child,
  });

  /// False while something else fills the screen: the side by side layout, the
  /// PIN screen, the privacy cover or onboarding. The pages then build
  /// nothing, so they neither load data nor show it, but keep their place.
  final bool visible;

  /// The open part of the Media tab: 0 library, 1 archives, 2 downloads.
  final int mediaSection;

  static PhonePagesScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhonePagesScope>()!;

  @override
  bool updateShouldNotify(PhonePagesScope oldWidget) =>
      visible != oldWidget.visible || mediaSection != oldWidget.mediaSection;
}

/// Keeps the phone pages in place without showing them.
///
/// The router finds its open pages through this widget when Android's Back
/// button is pressed, so it has to stay in the tree.
class HiddenPhonePages extends StatelessWidget {
  const HiddenPhonePages({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Offstage(child: PhonePagesScope(visible: false, child: child));
}

/// Builds a page only while phone pages are visible.
///
/// While they are hidden, Back leaves the app, as it does on the first page. A
/// hidden page must not use up the press.
///
/// A page with another one on top of it builds nothing either, to save memory:
/// a long feed holds many pictures. It comes back from the saved copy, where it
/// was left. Small pages set [keepUnderneath] to keep what was typed or picked.
class _PhonePage extends StatefulWidget {
  const _PhonePage({required this.builder, this.keepUnderneath = false});

  final WidgetBuilder builder;
  final bool keepUnderneath;

  @override
  State<_PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends State<_PhonePage> {
  /// Whether another page of the same tab covers this one. A menu or a dialog
  /// doesn't count, because the page still shows behind it.
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Animations stop in a covered page. They stop in a whole tab too while
    // another tab shows, which says nothing about this page.
    final animates = TickerMode.valuesOf(context).enabled;
    final tab = Navigator.of(context).context;
    if (TickerMode.getValuesNotifier(tab).value.enabled) _covered = !animates;
  }

  @override
  Widget build(BuildContext context) {
    final visible = PhonePagesScope.of(context).visible;
    return PopScope(
      canPop: visible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: visible && (widget.keepUnderneath || !_covered)
          // Its own surface, so a tap highlight of the page underneath doesn't
          // shine through.
          ? Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: widget.builder(context),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Goes to the thread that was just picked in [tab], above its page [feed].
void _goToPickedThread(
  BuildContext context,
  WidgetRef ref,
  AppTab tab, {
  Board? feed,
}) => context.go(
  locationOf(
    board: feed,
    thread: ref.read(selectedThreadSummaryProvider),
    tab: tab,
  ),
);

/// Goes to the board that was just picked in [tab].
void _goToPickedBoard(BuildContext context, WidgetRef ref, AppTab tab) =>
    context.go(feedLocation(ref.read(selectedBoardProvider), tab: tab));

/// Makes the board or thread of a page the selected one, so that the next
/// launch and the side by side layout show it.
///
/// Does so when the page opens, also when a link opened it, and when its tab
/// comes back to the screen.
mixin _RememberedPage<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool? _onScreen;

  void rememberAsSelected();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasOnScreen = _onScreen;
    _onScreen = TickerMode.valuesOf(context).enabled;
    // Side by side, the choice made there counts, not the pages behind it.
    final returned =
        wasOnScreen == false &&
        _onScreen! &&
        PhonePagesScope.of(context).visible;
    if (wasOnScreen == null || returned) rememberSoon();
  }

  void rememberSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) rememberAsSelected();
  });
}

/// The start of the Search tab.
class SearchPage extends ConsumerWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PhonePage(
    keepUnderneath: true,
    builder: (_) => SearchPane(
      onBoardSelected: () => _goToPickedBoard(context, ref, AppTab.search),
      onThreadSelected: () => _goToPickedThread(context, ref, AppTab.search),
    ),
  );
}

/// The start of the Saved tab.
class SavedPage extends ConsumerWidget {
  const SavedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PhonePage(
    keepUnderneath: true,
    builder: (_) => SavedPane(
      onThreadSelected: () => _goToPickedThread(context, ref, AppTab.saved),
    ),
  );
}

/// Scroll positions of the feeds, which outlive the page of a feed.
final _feedScrollProvider = Provider<PageStorageBucket>(
  (_) => PageStorageBucket(),
);

/// The feed of one board, or of all starred boards when [board] is null.
class FeedPage extends ConsumerStatefulWidget {
  const FeedPage(this.board, {super.key, this.tab = AppTab.home});

  final BoardKey? board;
  final AppTab tab;

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> with _RememberedPage {
  @override
  void didUpdateWidget(FeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.board != oldWidget.board) rememberSoon();
  }

  @override
  void rememberAsSelected() {
    final selected = ref.read(selectedBoardProvider);
    final board = widget.board;
    if ((selected == null ? null : boardKeyOf(selected)) == board) return;
    final library = ref.read(libraryServiceProvider);
    if (board == null) {
      library.openBoard(null, keepThreadAndFilter: true);
    } else {
      library.openBoardById(
        sourceId: board.sourceId,
        boardId: board.boardId,
        keepThreadAndFilter: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => _PhonePage(
    builder: (_) {
      final key = widget.board;
      final board = key == null ? null : ref.watch(boardInfoProvider(key));
      void openThread() =>
          _goToPickedThread(context, ref, widget.tab, feed: board);
      return PageStorage(
        bucket: ref.watch(_feedScrollProvider),
        child: widget.tab == AppTab.home
            ? HomeFeed(
                board: board,
                onBoardSelected: () =>
                    _goToPickedBoard(context, ref, AppTab.home),
                onThreadSelected: openThread,
              )
            : CatalogPane(
                board: board,
                showBoardTabs: false,
                onThreadSelected: openThread,
              ),
      );
    },
  );
}

/// One thread.
class ThreadPage extends ConsumerStatefulWidget {
  const ThreadPage(this.thread, {super.key});

  final ThreadKey thread;

  @override
  ConsumerState<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends ConsumerState<ThreadPage> with _RememberedPage {
  /// What is known before the posts load. A link gives only the ids.
  late final Thread _summary;

  @override
  void initState() {
    super.initState();
    final key = widget.thread;
    final selected = ref.read(selectedThreadSummaryProvider);
    if (selected != null && threadKeyOf(selected) == key) {
      _summary = selected;
    } else {
      _summary = LibraryService.threadStub(key);
    }
  }

  @override
  void rememberAsSelected() {
    final key = widget.thread;
    final selected = ref.read(selectedThreadSummaryProvider);
    if (selected != null && threadKeyOf(selected) == key) return;
    ref
        .read(libraryServiceProvider)
        .openThread(
          sourceId: key.sourceId,
          boardId: key.boardId,
          threadId: key.threadId,
          title: ref.read(threadProvider(key)).value?.displayTitle,
          timestamp: _summary.opPost.timestamp,
        );
  }

  @override
  Widget build(BuildContext context) => _PhonePage(
    builder: (_) => ThreadPane(
      thread: _summary,
      onBrowseSubscribedBoard: () =>
          _goToPickedBoard(context, ref, AppTab.home),
    ),
  );
}

/// The Media tab.
class MediaPage extends StatelessWidget {
  const MediaPage({super.key});

  @override
  Widget build(BuildContext context) => _PhonePage(
    builder: (context) =>
        MediaSections(section: PhonePagesScope.of(context).mediaSection),
  );
}

/// The library, the archives and the downloads, one at a time.
class MediaSections extends ConsumerWidget {
  const MediaSections({super.key, required this.section});

  /// 0 library, 1 archives, 2 downloads.
  final int section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archivesEnabled = ref.watch(archivesEnabledProvider);
    return IndexedStack(
      index: archivesEnabled ? section : (section == 2 ? 1 : 0),
      children: [
        const MediaLibraryPane(),
        if (archivesEnabled) const ArchivesScreen(),
        const DownloadsScreen(),
      ],
    );
  }
}

/// The settings, opened from the side drawer.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      _PhonePage(builder: (_) => const SettingsScreen());
}
