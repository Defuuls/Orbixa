import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/downloads/downloads_screen.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a finished queue leaves Resume All and Pause All unavailable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final now = DateTime(2026, 12, 24);
    db.upsertDownload(
      Download(
        id: 'done',
        attachmentId: 'att',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        url: 'https://cdn.example.org/caddy.mp4',
        destinationPath: '/tmp/caddy.mp4',
        filename: 'caddy.mp4',
        status: DownloadStatus.completed,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: const MaterialApp(home: Scaffold(body: DownloadsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('caddy.mp4'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Resume All'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Pause All'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Clear Completed'),
          )
          .onPressed,
      isNotNull,
    );
  });
}
