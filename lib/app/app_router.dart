import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../features/media/media_route.dart';
import '../features/onboarding/onboarding_controller.dart';
import '../features/onboarding/onboarding_screen.dart';
import 'orbixa_shell.dart';
import 'phone_pages.dart';
import 'providers.dart';

/// The parts of the app, in the order of the router's branches. All but
/// [settings], which the side drawer opens, are tabs of the tab bar.
enum AppTab {
  home('/starred', 'Home', Icons.home_outlined, Icons.home_rounded),
  search('/search', 'Search', Icons.search_rounded, Icons.search_rounded),
  saved(
    '/saved',
    'Saved',
    Icons.bookmark_border_rounded,
    Icons.bookmark_rounded,
  ),
  media(
    '/media',
    'Media',
    Icons.photo_library_outlined,
    Icons.photo_library_rounded,
  ),
  settings(
    '/settings',
    'Settings',
    Icons.settings_outlined,
    Icons.settings_rounded,
  );

  const AppTab(this.location, this.label, this.icon, this.selectedIcon);

  /// Where the tab starts.
  final String location;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

String _path(List<String> parts) => parts.map(Uri.encodeComponent).join('/');

/// The feed of [board] in [tab], or where the tab starts when it is null.
///
/// Only Home and Search show feeds. A board opened from elsewhere opens in
/// Home.
String feedLocation(Board? board, {AppTab tab = AppTab.home}) {
  final feed = board == null
      ? null
      : 'board/${_path([board.sourceId, board.boardId])}';
  if (tab != AppTab.search)
    return feed == null ? AppTab.home.location : '/$feed';
  return feed == null ? tab.location : '${tab.location}/$feed';
}

/// A thread opened in [tab], from the feed of [feed] when there is one, so that
/// going back returns to where it was opened.
String threadLocation(
  ThreadKey thread, {
  required Board? feed,
  AppTab tab = AppTab.home,
}) {
  final from = tab == AppTab.saved
      ? tab.location
      : feedLocation(feed, tab: tab);
  return '$from/thread/'
      '${_path([thread.sourceId, thread.boardId, thread.threadId])}';
}

/// Where the board or thread that was opened last lives.
String locationOf({
  required Board? board,
  required Thread? thread,
  AppTab tab = AppTab.home,
}) {
  if (thread != null) {
    return threadLocation(threadKeyOf(thread), feed: board, tab: tab);
  }
  return tab == AppTab.saved ? tab.location : feedLocation(board, tab: tab);
}

/// Builds the in-app router.
///
/// On a phone every feed and thread is its own page, and each tab keeps its own
/// stack of them. A wide screen shows them side by side instead, see
/// [OrbixaShell]. Media opens above everything, so the pages stay as they are
/// underneath.
GoRouter createOrbixaRouter({String initialLocation = '/'}) {
  GoRoute threadRoute() => GoRoute(
    path: 'thread/:threadSourceId/:threadBoardId/:threadId',
    pageBuilder: (context, state) => CustomTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.04, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      child: ThreadPage((
        sourceId: state.pathParameters['threadSourceId']!,
        boardId: state.pathParameters['threadBoardId']!,
        threadId: state.pathParameters['threadId']!,
      )),
    ),
  );

  // One key for every feed of a tab, so picking another board tab changes the
  // page in place instead of stacking a second one.
  Page<void> feedPage(BoardKey? board, AppTab tab) => NoTransitionPage(
    key: const ValueKey('feed'),
    child: FeedPage(board, tab: tab),
  );

  GoRoute boardRoute(String path, AppTab tab) => GoRoute(
    path: path,
    pageBuilder: (_, state) => feedPage((
      sourceId: state.pathParameters['sourceId']!,
      boardId: state.pathParameters['boardId']!,
    ), tab),
    routes: [threadRoute()],
  );

  StatefulShellBranch branch(
    AppTab tab,
    Widget page, {
    List<RouteBase> routes = const [],
  }) => StatefulShellBranch(
    routes: [
      GoRoute(
        path: tab.location,
        pageBuilder: (_, _) => NoTransitionPage(child: page),
        routes: routes,
      ),
    ],
  );

  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            OrbixaRootGate(state: state, navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppTab.home.location,
                pageBuilder: (_, _) => feedPage(null, AppTab.home),
                routes: [threadRoute()],
              ),
              boardRoute('/board/:sourceId/:boardId', AppTab.home),
            ],
          ),
          branch(
            AppTab.search,
            const SearchPage(),
            routes: [
              boardRoute('board/:sourceId/:boardId', AppTab.search),
              threadRoute(),
            ],
          ),
          branch(AppTab.saved, const SavedPage(), routes: [threadRoute()]),
          branch(AppTab.media, const MediaPage()),
          branch(AppTab.settings, const SettingsPage()),
        ],
      ),
      GoRoute(path: '/', redirect: (_, _) => AppTab.home.location),
      // A link to a thread names no feed, so going back shows its own board.
      GoRoute(
        path: '/thread/:sourceId/:boardId/:threadId',
        redirect: (_, state) {
          final sourceId = state.pathParameters['sourceId']!;
          final boardId = state.pathParameters['boardId']!;
          return threadLocation((
            sourceId: sourceId,
            boardId: boardId,
            threadId: state.pathParameters['threadId']!,
          ), feed: Board(sourceId: sourceId, boardId: boardId, title: boardId));
        },
      ),
      GoRoute(
        path: '/thread/:sourceId/:boardId/:threadId/media/:attachmentId',
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          opaque: false,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 180),
          reverseTransitionDuration: const Duration(milliseconds: 150),
          transitionsBuilder: (context, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          child: MediaRouteScreen(
            sourceId: state.pathParameters['sourceId'] ?? '',
            boardId: state.pathParameters['boardId'] ?? '',
            threadId: state.pathParameters['threadId'] ?? '',
            attachmentId: state.pathParameters['attachmentId'] ?? '',
          ),
        ),
      ),
    ],
  );
}

/// Displays [OnboardingScreen] on first launch and [OrbixaShell] once completed.
class OrbixaRootGate extends ConsumerWidget {
  const OrbixaRootGate({
    super.key,
    required this.state,
    required this.navigationShell,
  });

  final GoRouterState state;
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(onboardingCompletedProvider)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          HiddenPhonePages(child: navigationShell),
          OnboardingScreen(
            onCompleted: () => ref
                .read(onboardingCompletedProvider.notifier)
                .completeOnboarding(),
          ),
        ],
      );
    }
    return OrbixaShell(state: state, navigationShell: navigationShell);
  }
}
