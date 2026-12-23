import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../features/archives/archives_screen.dart';
import '../features/boards/boards_pane.dart';
import '../features/catalogs/catalog_pane.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/media/media_library_pane.dart';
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
class _PhonePage extends StatelessWidget {
  const _PhonePage({required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final visible = PhonePagesScope.of(context).visible;
    return PopScope(
      canPop: visible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: visible
          // Its own surface, so a tap highlight of the page underneath doesn't
          // shine through.
          ? Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: builder(context),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Goes to the board or thread that was opened last.
void _goToSelection(BuildContext context, WidgetRef ref) => context.go(
  locationOf(
    board: ref.read(selectedBoardProvider),
    thread: ref.read(selectedThreadSummaryProvider),
  ),
);

void _goToSelectedFeed(BuildContext context, WidgetRef ref) =>
    context.go(feedLocation(ref.read(selectedBoardProvider)));

/// The list of boards.
class BoardsPage extends ConsumerWidget {
  const BoardsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PhonePage(
    builder: (_) =>
        BoardsPane(onBoardSelected: () => _goToSelectedFeed(context, ref)),
  );
}

/// Scroll positions of the feeds, which outlive the page of a feed.
final _feedScrollProvider = Provider<PageStorageBucket>(
  (_) => PageStorageBucket(),
);

/// The feed of one board, or of all starred boards when [board] is null.
class FeedPage extends ConsumerStatefulWidget {
  const FeedPage(this.board, {super.key});

  final BoardKey? board;

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> {
  @override
  void initState() {
    super.initState();
    _rememberAsSelected();
  }

  @override
  void didUpdateWidget(FeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.board != oldWidget.board) _rememberAsSelected();
  }

  /// A page opened by a link becomes the selected board too, so that the next
  /// launch and the side by side layout show it.
  void _rememberAsSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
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
    });
  }

  @override
  Widget build(BuildContext context) => _PhonePage(
    builder: (_) {
      final key = widget.board;
      return PageStorage(
        bucket: ref.watch(_feedScrollProvider),
        child: CatalogPane(
          board: key == null ? null : ref.watch(boardInfoProvider(key)),
          onBoardSelected: () => _goToSelectedFeed(context, ref),
          onThreadSelected: () => _goToSelection(context, ref),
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

class _ThreadPageState extends ConsumerState<ThreadPage> {
  /// What is known before the posts load. A link gives only the ids.
  late final Thread _summary;

  @override
  void initState() {
    super.initState();
    final key = widget.thread;
    final selected = ref.read(selectedThreadSummaryProvider);
    if (selected != null && threadKeyOf(selected) == key) {
      _summary = selected;
      return;
    }
    _summary = LibraryService.threadStub(key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(libraryServiceProvider)
          .openThread(
            sourceId: key.sourceId,
            boardId: key.boardId,
            threadId: key.threadId,
          );
    });
  }

  @override
  Widget build(BuildContext context) => _PhonePage(
    builder: (_) => ThreadPane(
      thread: _summary,
      onBrowseSubscribedBoard: () => _goToSelectedFeed(context, ref),
    ),
  );
}

/// The Media tab: library, archives and downloads.
class MediaPage extends ConsumerWidget {
  const MediaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PhonePage(
    builder: (context) {
      final section = PhonePagesScope.of(context).mediaSection;
      final archivesEnabled = ref.watch(archivesEnabledProvider);
      return IndexedStack(
        index: archivesEnabled ? section : (section == 2 ? 1 : 0),
        children: [
          const MediaLibraryPane(),
          if (archivesEnabled) const ArchivesScreen(),
          const DownloadsScreen(),
        ],
      );
    },
  );
}

/// The Settings tab.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _PhonePage(
    builder: (_) => SettingsScreen(
      onNavigateToCatalog: () => _goToSelectedFeed(context, ref),
      onNavigateToThread: () => _goToSelection(context, ref),
    ),
  );
}
