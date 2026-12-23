import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/main.dart';

class _CompletedOnboarding extends OnboardingController {
  @override
  bool build() => true;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('End-to-end Orbixa browsing flow', (tester) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final sampleThread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '9001',
      subject: 'Orbixa Integration',
      replyCount: 3,
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9001',
        postId: '9001',
        timestamp: DateTime(2026, 12, 12),
        subject: 'Orbixa Integration',
        commentText: 'Testing full end-to-end flow.',
        isOp: true,
      ),
    );

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(_CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [board]),
          catalogProvider.overrideWith((_, _) async => [sampleThread]),
        ],
        child: const OrbixaApp(initialLocation: '/search'),
      ),
    );
    await tester.pumpAndSettle();

    // Select board -> catalog renders thread
    await tester.tap(find.text('/g/ — Technology'));
    await tester.pumpAndSettle();
    expect(find.text('Orbixa Integration'), findsOneWidget);
  });
}
