import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/changelog_notes.dart';
import 'onboarding_controller.dart';

/// Asset path for the Keep a Changelog file shipped with the app.
const String kChangelogAssetPath = 'CHANGELOG.md';

/// Loads and caches the bundled changelog text.
final changelogAssetProvider = FutureProvider<String>((ref) async {
  return rootBundle.loadString(kChangelogAssetPath);
});

/// Opens a modal bottom sheet with real CHANGELOG notes for the installed
/// version (and Unreleased when present).
Future<void> showWhatsNewSheet(
  BuildContext context, {
  required WidgetRef ref,
}) async {
  final appVersion = ref.read(appVersionProvider);
  final asyncNotes = ref.read(changelogAssetProvider.future);

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return FutureBuilder<String>(
        future: asyncNotes,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SafeArea(
              child: SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          if (snapshot.hasError || snapshot.data == null) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Text(
                  'Could not load release notes.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            );
          }
          final notes = resolveWhatsNewNotes(snapshot.data!, appVersion);
          final height = MediaQuery.sizeOf(context).height * 0.72;
          return SafeArea(
            child: SizedBox(
              height: height,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                    child: Text(
                      notes.title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      child: SelectableText(
                        notes.body,
                        style: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.copyWith(height: 1.45),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
