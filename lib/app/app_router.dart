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

/// The phone tabs, in the order of the tab bar and of the router's branches.
enum PhoneTab {
  browse(boardsLocation),
  media('/media'),
  settings('/settings');

  const PhoneTab(this.location);

  /// Where the tab starts.
  final String location;
}

/// The list of boards, which every feed sits on top of.
const String boardsLocation = '/';

String _path(List<String> parts) => parts.map(Uri.encodeComponent).join('/');

/// The feed of [board], or of all starred boards when it is null.
String feedLocation(Board? board) => board == null
    ? '/starred'
    : '/board/${_path([board.sourceId, board.boardId])}';

/// A thread that was opened from the feed of [feed], so that going back
/// returns to that feed.
String threadLocation(ThreadKey thread, {required Board? feed}) =>
    '${feedLocation(feed)}/thread/'
    '${_path([thread.sourceId, thread.boardId, thread.threadId])}';

/// Where the board or thread that was opened last lives.
String locationOf({required Board? board, required Thread? thread}) {
  if (thread != null) return threadLocation(threadKeyOf(thread), feed: board);
  return board != null ? feedLocation(board) : boardsLocation;
}

/// Builds the in-app router.
///
/// On a phone every feed and thread is its own page, stacked on the list of
/// boards, and each tab keeps its own stack. A wide screen shows them side by
/// side instead, see [OrbixaShell]. Media opens above everything, so the pages
/// stay as they are underneath.
GoRouter createOrbixaRouter({String initialLocation = boardsLocation}) {
  GoRoute threadRoute() => GoRoute(
    path: 'thread/:threadSourceId/:threadBoardId/:threadId',
    pageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: ThreadPage((
        sourceId: state.pathParameters['threadSourceId']!,
        boardId: state.pathParameters['threadBoardId']!,
        threadId: state.pathParameters['threadId']!,
      )),
    ),
  );

  // One key for every feed, so picking another board tab changes the page in
  // place instead of stacking a second one.
  Page<void> feedPage(BoardKey? board) =>
      NoTransitionPage(key: const ValueKey('feed'), child: FeedPage(board));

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
                path: PhoneTab.browse.location,
                pageBuilder: (_, _) =>
                    const NoTransitionPage(child: BoardsPage()),
                routes: [
                  GoRoute(
                    path: 'starred',
                    pageBuilder: (_, _) => feedPage(null),
                    routes: [threadRoute()],
                  ),
                  GoRoute(
                    path: 'board/:sourceId/:boardId',
                    pageBuilder: (_, state) => feedPage((
                      sourceId: state.pathParameters['sourceId']!,
                      boardId: state.pathParameters['boardId']!,
                    )),
                    routes: [threadRoute()],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: PhoneTab.media.location,
                pageBuilder: (_, _) =>
                    const NoTransitionPage(child: MediaPage()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: PhoneTab.settings.location,
                pageBuilder: (_, _) =>
                    const NoTransitionPage(child: SettingsPage()),
              ),
            ],
          ),
        ],
      ),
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
        builder: (context, state) => MediaRouteScreen(
          sourceId: state.pathParameters['sourceId'] ?? '',
          boardId: state.pathParameters['boardId'] ?? '',
          threadId: state.pathParameters['threadId'] ?? '',
          attachmentId: state.pathParameters['attachmentId'] ?? '',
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
