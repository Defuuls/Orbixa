import 'dart:io';

import 'package:imageboard_database/imageboard_database.dart';
import 'package:path/path.dart' as p;

/// iOS can assign a new container path. A stored absolute download path then
/// points at the previous container even though the file moved with the app.
String? relocatedDownloadPath({
  required String storedPath,
  required String supportDir,
  bool Function(String path)? exists,
}) {
  final present = exists ?? (path) => File(path).existsSync();
  if (present(storedPath)) return null;

  final normalized = storedPath.replaceAll('\\', '/');
  const marker = '/downloads/';
  final index = normalized.lastIndexOf(marker);
  if (index < 0) return null;

  final relative = normalized.substring(index + 1);
  final candidate = p.join(supportDir, relative);
  if (candidate == storedPath || !present(candidate)) return null;
  return candidate;
}

/// Rewrites library and download records whose files moved with the app container.
int rebaseStoredDownloadPaths(OrbixaDatabase db, String supportDir) {
  var updated = 0;
  for (final file in db.getMediaFiles()) {
    final next = relocatedDownloadPath(
      storedPath: file.localPath,
      supportDir: supportDir,
    );
    if (next == null) continue;
    db.updateMediaFilePath(file.id, next);
    updated += 1;
  }
  for (final download in db.getDownloads()) {
    final next = relocatedDownloadPath(
      storedPath: download.destinationPath,
      supportDir: supportDir,
    );
    if (next == null) continue;
    db.updateDownloadDestination(download.id, next);
    updated += 1;
  }
  return updated;
}
