import 'dart:io';

/// Sidecar poster path written next to a downloaded library video.
String libraryVideoPosterPath(String videoLocalPath) =>
    '$videoLocalPath.poster.jpg';

/// Returns an existing local poster [File], or `null` when missing.
File? libraryVideoPosterFile(String videoLocalPath) {
  final file = File(libraryVideoPosterPath(videoLocalPath));
  return file.existsSync() ? file : null;
}

/// Best-effort delete of a video's sidecar poster (ignores missing files).
Future<void> deleteLibraryVideoPoster(String videoLocalPath) async {
  final file = File(libraryVideoPosterPath(videoLocalPath));
  if (!await file.exists()) return;
  try {
    await file.delete();
  } catch (_) {}
}
