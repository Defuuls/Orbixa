import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/providers.dart';
import '../../core/errors/orbixa_error.dart';

/// Syncs compatible HTTPS sources from imageboards.net and reports the result.
Future<void> syncSourcesFromImageboardsNet({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  try {
    final result = await ref
        .read(discoveryServiceProvider)
        .syncFromImageboardsNet();
    ref.read(sourcesProvider.notifier).state = result.sources;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.addedCount == 0
              ? 'Directory up to date (${result.sources.length} sources)'
              : 'Added ${result.addedCount} imageboards from imageboards.net',
        ),
      ),
    );
  } catch (e, st) {
    logOrbixaError('syncSourcesFromImageboardsNet', e, st);
    if (!context.mounted) return;
    final userError = describeOrbixaError(e, resource: 'directory');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Sync failed: ${userError.message}')),
    );
  }
}

/// Shows the Register Manual Source dialog and persists a verified HTTPS source.
///
/// Returns the registered source on success, or null if cancelled / failed.
/// [onBusy] is invoked around the network verify/register step only.
Future<ImageboardSource?> showRegisterManualSourceDialog({
  required BuildContext context,
  required WidgetRef ref,
  bool selectAfterAdd = true,
  ValueChanged<bool>? onBusy,
}) async {
  final urlController = TextEditingController();
  final nameController = TextEditingController();
  String? urlError;

  try {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Register Imageboard Source'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: urlController,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: 'Base URL (HTTPS)',
                    hintText: 'https://example-board.org',
                    errorText: urlError,
                  ),
                  onChanged: (_) {
                    if (urlError != null) {
                      setDialogState(() => urlError = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Display Name (optional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final raw = urlController.text.trim();
                final uri = Uri.tryParse(raw);
                if (raw.isEmpty ||
                    uri == null ||
                    uri.scheme.toLowerCase() != 'https' ||
                    uri.host.isEmpty) {
                  setDialogState(() => urlError = 'Enter a valid https:// URL');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Verify & Add'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return null;

    final rawUrl = urlController.text.trim();
    final customName = nameController.text.trim();

    onBusy?.call(true);
    try {
      final source = await ref
          .read(discoveryServiceProvider)
          .registerManualSource(rawUrl, customName: customName);
      final updated = ref.read(databaseProvider).getSources();
      ref.read(sourcesProvider.notifier).state = updated;
      if (selectAfterAdd) {
        ref.read(selectedSourceProvider.notifier).state = source;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Added source: ${source.name}')));
      }
      return source;
    } catch (e, st) {
      logOrbixaError('showRegisterManualSourceDialog', e, st);
      if (context.mounted) {
        final userError = describeOrbixaError(e, resource: 'source');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add source: ${userError.message}')),
        );
      }
      return null;
    } finally {
      onBusy?.call(false);
    }
  } finally {
    urlController.dispose();
    nameController.dispose();
  }
}
