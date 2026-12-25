import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/services/stored_download_paths.dart';
import 'package:path/path.dart' as p;

void main() {
  test('relocates a download path after the app container changes', () {
    final support = Directory.systemTemp.createTempSync('orbixa-support');
    addTearDown(() => support.deleteSync(recursive: true));
    final current = File(
      p.join(support.path, 'downloads', 'fourchan', 'g', 'caddy.mp4'),
    )..createSync(recursive: true);

    final stale =
        '/old/container/Library/Application Support/downloads/fourchan/g/caddy.mp4';
    expect(
      relocatedDownloadPath(storedPath: stale, supportDir: support.path),
      current.path,
    );
    expect(
      relocatedDownloadPath(storedPath: current.path, supportDir: support.path),
      isNull,
    );
  });

  test('rebase updates a library record whose file moved with the container', () {
    final support = Directory.systemTemp.createTempSync('orbixa-support');
    addTearDown(() => support.deleteSync(recursive: true));
    final current = File(
      p.join(support.path, 'downloads', 'fourchan', 'g', 'caddy.mp4'),
    )..createSync(recursive: true);

    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    db.upsertMediaFile(
      MediaFile(
        id: 'media-1',
        attachmentId: 'att-1',
        sourceId: 'fourchan',
        localPath:
            '/old/container/Library/Application Support/downloads/fourchan/g/caddy.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: 12,
        sha256Hash: 'abc',
        createdAt: DateTime(2026, 12, 24),
      ),
    );

    expect(rebaseStoredDownloadPaths(db, support.path), 1);
    expect(db.getMediaFiles().single.localPath, current.path);
  });
}
