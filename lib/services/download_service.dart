import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:path/path.dart' as p;

/// Persistent, UI-independent download manager with resume, retry, and deduplication.
class DownloadService {
  DownloadService({
    required OrbixaDatabase database,
    required String downloadsDirectory,
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    MediaInspector mediaInspector = const MediaInspector(),
    this.maxConcurrentDownloads = 3,
    this.maxFileBytes = 250 * 1024 * 1024,
  }) : _db = database,
       _downloadsDir = downloadsDirectory,
       _dio = dio ?? Dio(),
       _guard = securityGuard,
       _media = mediaInspector;

  final OrbixaDatabase _db;
  final String _downloadsDir;
  final Dio _dio;
  final PluginSecurityGuard _guard;
  final MediaInspector _media;
  final int maxConcurrentDownloads;
  final int maxFileBytes;

  List<Download> getQueue() => _db.getDownloads();

  /// Enqueues an attachment download persistently in SQLite.
  Download enqueue(Attachment attachment) {
    final safeName = _guard.sanitizeFilename(
      attachment.fullFilename,
      fallback: '${attachment.attachmentId}.${attachment.extension}',
    );
    final destPath = p.join(
      _downloadsDir,
      attachment.sourceId,
      attachment.boardId,
      safeName,
    );
    final now = DateTime.now();
    final item = Download(
      id: '${attachment.scopedId}:${now.microsecondsSinceEpoch}',
      attachmentId: attachment.attachmentId,
      sourceId: attachment.sourceId,
      boardId: attachment.boardId,
      threadId: attachment.threadId,
      postId: attachment.postId,
      url: attachment.mediaUrl,
      destinationPath: destPath,
      filename: safeName,
      status: DownloadStatus.queued,
      createdAt: now,
      updatedAt: now,
      totalBytes: attachment.fileSizeBytes > 0
          ? attachment.fileSizeBytes
          : null,
    );
    _db.upsertDownload(item);
    return item;
  }

  /// Enqueues all attachments from a thread as a batch.
  List<Download> enqueueThreadBatch(Thread thread) {
    final created = <Download>[];
    for (final post in thread.posts) {
      for (final att in post.attachments) {
        created.add(enqueue(att));
      }
    }
    return created;
  }

  void pause(Download item) {
    _db.upsertDownload(
      item.copyWith(status: DownloadStatus.paused, updatedAt: DateTime.now()),
    );
  }

  void cancel(Download item) {
    _db.upsertDownload(
      item.copyWith(status: DownloadStatus.canceled, updatedAt: DateTime.now()),
    );
  }

  /// Executes or resumes a single download with HTTP Range validation and SHA-256 deduplication.
  Future<Download> processDownload(Download item) async {
    try {
      final uri = _guard.validateRemoteUri(Uri.parse(item.url));
      final destFile = File(item.destinationPath);
      await destFile.parent.create(recursive: true);

      final partialFile = File('${item.destinationPath}.part');
      final existingBytes = await partialFile.exists()
          ? await partialFile.length()
          : 0;

      // Validate Range support before appending to partial file (Section 10).
      var useResume = false;
      if (existingBytes > 0) {
        final headResp = await _dio.head<dynamic>(uri.toString());
        final acceptRanges =
            headResp.headers.value('accept-ranges')?.toLowerCase() ?? '';
        useResume = acceptRanges.contains('bytes');
      }

      var current = item.copyWith(
        status: DownloadStatus.downloading,
        updatedAt: DateTime.now(),
        supportsRange: useResume,
        bytesReceived: useResume ? existingBytes : 0,
      );
      _db.upsertDownload(current);

      final headers = <String, String>{};
      if (useResume && existingBytes > 0) {
        headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await _dio.get<List<int>>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.bytes,
          headers: headers,
          validateStatus: (s) => s != null && (s == 200 || s == 206),
        ),
      );

      final bytes = response.data ?? const <int>[];
      if (bytes.length > maxFileBytes) {
        throw const PluginSecurityException(
          'Downloaded payload exceeds size limit.',
        );
      }

      if (useResume &&
          response.statusCode == 206 &&
          await partialFile.exists()) {
        final raf = partialFile.openSync(mode: FileMode.append);
        try {
          raf.writeFromSync(bytes);
        } finally {
          raf.closeSync();
        }
      } else {
        await partialFile.writeAsBytes(bytes, flush: true);
      }

      final finalBytes = await partialFile.readAsBytes();
      if (_media.isDangerousExecutableOrScript(
        Uint8List.fromList(finalBytes),
      )) {
        await partialFile.delete();
        throw const PluginSecurityException(
          'Blocked unsafe executable or script payload.',
        );
      }
      final hash = _media.sha256Hex(finalBytes);

      // Duplicate detection by SHA-256.
      final duplicate = _db.findMediaFileBySha256(hash);
      String finalPath = item.destinationPath;
      if (duplicate != null && await File(duplicate.localPath).exists()) {
        await partialFile.delete();
        finalPath = duplicate.localPath;
      } else {
        await partialFile.rename(item.destinationPath);
        final sig = _media.detectFileSignature(Uint8List.fromList(finalBytes));
        _db.upsertMediaFile(
          MediaFile(
            id: 'media:${item.attachmentId}:$hash',
            attachmentId: item.attachmentId,
            sourceId: item.sourceId,
            localPath: finalPath,
            mimeType: sig ?? 'application/octet-stream',
            fileSizeBytes: finalBytes.length,
            sha256Hash: hash,
            createdAt: DateTime.now(),
          ),
        );
      }

      current = current.copyWith(
        status: DownloadStatus.completed,
        updatedAt: DateTime.now(),
        bytesReceived: finalBytes.length,
        totalBytes: finalBytes.length,
        sha256Hash: hash,
      );
      _db.upsertDownload(current);
      return current;
    } catch (e) {
      final failed = item.copyWith(
        status: DownloadStatus.failed,
        updatedAt: DateTime.now(),
        retryCount: item.retryCount + 1,
        errorMessage: e.toString(),
      );
      _db.upsertDownload(failed);
      return failed;
    }
  }
}
