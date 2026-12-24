import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Skips onboarding so a test starts on the reader itself.
class CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

/// A device the whole app is opened on, including its system insets.
///
/// Widget tests default to Android with no notch, which hides layout bugs that
/// only appear on other platforms.
enum TestLayout {
  iPhone(
    platform: TargetPlatform.iOS,
    size: Size(393, 852),
    topInset: 59,
    bottomInset: 34,
  ),
  androidPhone(
    platform: TargetPlatform.android,
    size: Size(412, 915),
    topInset: 32,
    bottomInset: 24,
  ),
  narrowLinuxWindow(platform: TargetPlatform.linux, size: Size(420, 900)),
  linuxDesktop(platform: TargetPlatform.linux, size: Size(1280, 900));

  const TestLayout({
    required this.platform,
    required this.size,
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final TargetPlatform platform;
  final Size size;
  final double topInset;
  final double bottomInset;
}

/// Runs a widget test once per [TestLayout], with that layout's platform.
class TestLayoutVariant extends TestVariant<TestLayout> {
  TestLayoutVariant(this.values);

  @override
  final Set<TestLayout> values;

  TestLayout? _current;

  /// The layout of the test that is running now.
  TestLayout get current => _current!;

  @override
  String describeValue(TestLayout value) => value.name;

  @override
  Future<TargetPlatform?> setUp(TestLayout value) async {
    _current = value;
    final previous = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = value.platform;
    return previous;
  }

  @override
  Future<void> tearDown(TestLayout value, TargetPlatform? memento) async {
    _current = null;
    debugDefaultTargetPlatformOverride = memento;
  }
}

/// The named tab, on the phone bar or the wide rail.
Finder appTab(String label) {
  // Wide layouts keep the phone pages mounted but hidden, so prefer the rail
  // whenever it is the control on screen.
  final rail = find.byType(NavigationRail);
  if (rail.hitTestable().evaluate().isNotEmpty) {
    final named = find
        .descendant(of: rail, matching: find.text(label))
        .hitTestable();
    if (named.evaluate().isNotEmpty) return named;
    // Icon-only rails keep the destination name in semantics, often with
    // "Tab n of m" after it.
    return find.descendant(
      of: rail,
      matching: find.bySemanticsLabel(
        RegExp('^${RegExp.escape(label)}(\\n|\$)'),
      ),
    );
  }
  return find.descendant(
    of: find.byType(OrbixaTabBar),
    matching: find.bySemanticsLabel(label),
  );
}

/// Opens [label] from the phone bar or the wide rail.
Future<void> tapAppTab(WidgetTester tester, String label) async {
  await tester.tap(appTab(label).hitTestable().first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Opens Settings from the side drawer of a phone.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Navigation menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

/// Opens the whole app on [layout] with in-memory storage and fixed content.
///
/// The caller must run under a [TestLayoutVariant] so the platform matches.
/// Pass [settle] when the screen never goes idle, such as while images load.
Future<void> pumpOrbixaApp(
  WidgetTester tester, {
  required TestLayout layout,
  List<Board> boards = const [],
  List<Board> starredBoards = const [],
  List<Thread> savedThreads = const [],
  List<Thread> catalog = const [],
  Thread? thread,
  DiskMediaCache? mediaCache,
  Map<String, Object> savedSettings = const {},
  Future<void> Function(WidgetTester tester)? settle,
}) async {
  assert(
    defaultTargetPlatform == layout.platform,
    'Run this test with a TestLayoutVariant that includes ${layout.name}.',
  );
  SharedPreferences.setMockInitialValues(savedSettings);
  final prefs = await SharedPreferences.getInstance();
  final db = OrbixaDatabase.openInMemory();
  addTearDown(db.close);
  for (final board in starredBoards) {
    db.upsertFavorite(
      Favorite(
        id: 'board:${board.scopedId}',
        kind: FavoriteKind.board,
        sourceId: board.sourceId,
        boardId: board.boardId,
        title: '/${board.boardId}/ — ${board.title}',
        subtitle: board.sourceId,
        createdAt: DateTime(2026, 12, 23),
      ),
    );
  }
  for (final thread in savedThreads) {
    db.cacheThread(thread);
    db.upsertFavorite(
      Favorite(
        id: thread.scopedId,
        kind: FavoriteKind.thread,
        sourceId: thread.sourceId,
        boardId: thread.boardId,
        threadId: thread.threadId,
        title: thread.displayTitle,
        subtitle: '/${thread.boardId}/',
        thumbnailUrl: thread.opPost.attachments.firstOrNull?.thumbnailUrl,
        createdAt: DateTime(2026, 12, 23),
      ),
    );
  }

  final insets = FakeViewPadding(
    top: layout.topInset,
    bottom: layout.bottomInset,
  );
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = layout.size
    ..padding = insets
    ..viewPadding = insets;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
        boardsProvider.overrideWith((_) async => boards),
        catalogProvider.overrideWith((_, _) async => catalog),
        starredCatalogProvider.overrideWith(
          (_) => Stream.value(
            StarredCatalogResult(
              threads: catalog,
              totalBoards: starredBoards.length,
            ),
          ),
        ),
        threadProvider.overrideWith((_, _) async => thread),
        if (mediaCache != null)
          diskMediaCacheProvider.overrideWithValue(mediaCache),
      ],
      child: const OrbixaApp(),
    ),
  );
  await (settle?.call(tester) ?? tester.pumpAndSettle());
}

/// Expects [finder] to match a control whose center receives a tap.
///
/// `findsOneWidget` also passes for a control that is covered by a bar, so use
/// this for anything the reader has to reach.
void expectTappable(Finder finder, {required String reason}) {
  expect(finder, findsWidgets, reason: '$reason is missing');
  expect(
    finder.hitTestable(),
    findsWidgets,
    reason: '$reason is covered or off screen',
  );
}
