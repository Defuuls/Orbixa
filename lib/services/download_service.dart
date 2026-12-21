import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:path/path.dart' as p;
import '../core/errors/orbixa_error.dart';
import '../core/networking/app_http_client.dart';
import '../core/networking/http_coordinator.dart';
import '../features/media/library_video_poster.dart';
import 'perceptual_hash_service.dart';

/// Shown while a partial is discarded because the host rejects Range resume.
const String kRestartingNoResumeMessage = 'Restarting (no resume)';

/// Minimum gap between mid-transfer progress upserts.
const Duration _progressUpsertInterval = Duration(milliseconds: 250);

/// Persistent, UI-independent download manager with resume, retry, and deduplication.
class DownloadService {
  DownloadService({
    required OrbixaDatabase database,
    required String downloadsDirectory,
    Dio? dio,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    MediaInspector mediaInspector = const MediaInspector(),
    OrbixaHttpCoordinator? coordinator,
    this.maxConcurrentDownloads = 3,
    this.maxFileBytes = 250 * 1024 * 1024,
    this.resolveDns = true,
    this.onFileCompleted,
  }) : _db = database,
       _downloadsDir = downloadsDirectory,
       _customDio = dio != null,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 45),
               headers: const {'User-Agent': kOrbixaUserAgent},
             ),
           ),
       _coordinator = coordinator ?? OrbixaHttpCoordinator.shared,
       _guard = securityGuard,
       _media = mediaInspector;

  final OrbixaDatabase _db;
  final String _downloadsDir;
  final Dio _dio;
  final bool _customDio;
  final OrbixaHttpCoordinator _coordinator;
  final PluginSecurityGuard _guard;
  final MediaInspector _media;
  final int maxConcurrentDownloads;
  final int maxFileBytes;
  final bool resolveDns;
  final Future<void> Function(
    String localPath,
    String filename,
    String mimeType,
  )?
  onFileCompleted;
  static const int _maxRedirects = 5;
  static const int _maxRateLimitRetries = 3;
  final Map<String, CancelToken> _activeTokens = <String, CancelToken>{};
  int _enqueueSeq = 0;
  int _activeDownloads = 0;
  final List<Completer<void>> _slotWaiters = <Completer<void>>[];
  Future<void> _pathQueue = Future<void>.value();

  int get _downloadSlots =>
      maxConcurrentDownloads < 1 ? 1 : maxConcurrentDownloads;

  Future<void> _acquireSlot() async {
    if (_activeDownloads < _downloadSlots) {
      _activeDownloads += 1;
      return;
    }
    final waiter = Completer<void>();
    _slotWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseSlot() {
    if (_slotWaiters.isNotEmpty) {
      _slotWaiters.removeAt(0).complete();
      return;
    }
    if (_activeDownloads > 0) _activeDownloads -= 1;
  }

  /// Runs [action] only after earlier destination claims have finished.
  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _pathQueue;
    final done = Completer<void>();
    _pathQueue = done.future;
    return previous
        .catchError((Object _) {})
        .then((_) => action())
        .whenComplete(() {
          if (!done.isCompleted) done.complete();
        });
  }

  List<Download> getQueue() => _db.getDownloads();

  /// Resolves a sanitized destination path strictly contained within [_downloadsDir].
  String _safeDestinationPath(
    String sourceId,
    String boardId,
    String filename,
  ) {
    final safeSource = _guard.sanitizeFilename(sourceId, fallback: 'source');
    final safeBoard = _guard.sanitizeFilename(boardId, fallback: 'board');
    final safeName = _guard.sanitizeFilename(filename, fallback: 'file');
    final root = p.canonicalize(_downloadsDir);
    final candidate = p.canonicalize(
      p.join(root, safeSource, safeBoard, safeName),
    );
    if (!p.isWithin(root, candidate)) {
      throw const PluginSecurityException(
        'Download path escapes downloads directory.',
      );
    }
    return candidate;
  }

  /// Resolves a sanitized destination path strictly contained within [rootDir]
  /// using a template such as `{board}/{thread_id}/{original_filename}.{ext}`.
  String resolveTemplatePath({
    required String template,
    required Attachment attachment,
    String? customRoot,
  }) {
    final effectiveRoot = (customRoot != null && customRoot.trim().isNotEmpty)
        ? customRoot.trim()
        : _downloadsDir;
    final root = p.canonicalize(effectiveRoot);
    final rawName = attachment.filename.isNotEmpty
        ? attachment.filename
        : attachment.attachmentId;
    final safeSource = _guard.sanitizeFilename(
      attachment.sourceId,
      fallback: 'source',
    );
    final safeBoard = _guard.sanitizeFilename(
      attachment.boardId,
      fallback: 'board',
    );
    final safeThread = _guard.sanitizeFilename(
      attachment.threadId,
      fallback: 'thread',
    );
    final safeOrig = _guard.sanitizeFilename(rawName, fallback: 'file');
    final safeExt = _guard.sanitizeFilename(
      attachment.extension,
      fallback: 'bin',
    );

    final expanded = template
        .replaceAll('{source}', safeSource)
        .replaceAll('{board}', safeBoard)
        .replaceAll('{thread_id}', safeThread)
        .replaceAll('{original_filename}', safeOrig)
        .replaceAll('{ext}', safeExt);

    final segments = expanded
        .split(RegExp(r'[/\\]+'))
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .map((s) => _guard.sanitizeFilename(s, fallback: 'item'))
        .toList();
    if (segments.isEmpty) {
      return _safeDestinationPath(
        attachment.sourceId,
        attachment.boardId,
        attachment.fullFilename.isNotEmpty
            ? attachment.fullFilename
            : '$safeOrig.$safeExt',
      );
    }
    final candidate = p.canonicalize(p.joinAll([root, ...segments]));
    if (!p.isWithin(root, candidate)) {
      throw const PluginSecurityException(
        'Download path escapes downloads directory.',
      );
    }
    return candidate;
  }

  /// Enqueues an attachment download persistently in SQLite.
  Download enqueue(
    Attachment attachment, {
    String? filenameTemplate,
    String? customRoot,
  }) {
    final destPath = (filenameTemplate != null && filenameTemplate.isNotEmpty)
        ? resolveTemplatePath(
            template: filenameTemplate,
            attachment: attachment,
            customRoot: customRoot,
          )
        : _safeDestinationPath(
            attachment.sourceId,
            attachment.boardId,
            attachment.fullFilename.isNotEmpty
                ? attachment.fullFilename
                : '${attachment.attachmentId}.${attachment.extension}',
          );
    final safeName = p.basename(destPath);
    final now = DateTime.now();
    final seq = _enqueueSeq++;
    final item = Download(
      id: '${attachment.scopedId}:${now.microsecondsSinceEpoch}:$seq',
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

  String _partialPath(String canonicalDest, String downloadId) {
    final safeId = _guard.sanitizeFilename(downloadId, fallback: 'part');
    return '$canonicalDest.$safeId.part';
  }

  /// Each download writes its own partial file. A shared `.part` name lets
  /// two saves of `photo.jpg` delete each other's bytes.
  File _partialFileFor(String canonicalDest, String downloadId) {
    final named = File(_partialPath(canonicalDest, downloadId));
    if (named.existsSync()) return named;
    final legacy = File('$canonicalDest.part');
    if (legacy.existsSync()) return legacy;
    return named;
  }

  Future<void> _deletePartialBestEffort(
    String destinationPath,
    String downloadId,
  ) async {
    try {
      final root = p.canonicalize(_downloadsDir);
      final canonicalDest = p.canonicalize(destinationPath);
      if (!p.isWithin(root, canonicalDest)) return;
      for (final part in [
        File('$canonicalDest.part'),
        File(_partialPath(canonicalDest, downloadId)),
      ]) {
        if (await part.exists()) {
          await part.delete();
        }
      }
    } catch (_) {}
  }

  void pause(Download item) {
    final token = _activeTokens[item.id];
    if (token != null && !token.isCancelled) {
      token.cancel('paused');
    }
    _db.upsertDownload(
      item.copyWith(status: DownloadStatus.paused, updatedAt: DateTime.now()),
    );
  }

  void cancel(Download item) {
    final token = _activeTokens[item.id];
    if (token != null && !token.isCancelled) {
      token.cancel('canceled');
    }
    _deletePartialBestEffort(item.destinationPath, item.id);
    _db.upsertDownload(
      item.copyWith(status: DownloadStatus.canceled, updatedAt: DateTime.now()),
    );
  }

  Duration _rateLimitDelay(Headers headers, int attempt) {
    final raw = headers.value('retry-after')?.trim();
    final parsedSeconds = raw != null ? int.tryParse(raw) : null;
    if (parsedSeconds != null && parsedSeconds > 0) {
      return Duration(seconds: parsedSeconds.clamp(1, 15));
    }
    return Duration(seconds: 2 * (attempt + 1));
  }

  /// Returns a Dio that pins TCP to validated DNS IPs when rebinding
  /// protection is enabled. Custom/test Dio adapters stay unpinned.
  Future<Dio> _clientForHop(Uri uri) async {
    if (_customDio || !resolveDns) {
      return _dio;
    }
    final pooled = _coordinator.getPinnedClient(uri);
    if (pooled != null) {
      return pooled.dio;
    }
    final pinned = await _guard.validateResolvedHost(
      uri,
      lookup: _coordinator.resolveHost,
    );
    final hopDio = AppPluginHttpClient.buildPinnedDio(_dio.options, pinned);
    _coordinator.putPinnedClient(uri, dio: hopDio, pinnedAddresses: pinned);
    return hopDio;
  }

  Future<bool> _headAcceptRangesWithRedirects(
    Uri initial,
    CancelToken cancelToken,
  ) async {
    var current = initial;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      _guard.validateRemoteUri(current);
      final client = await _clientForHop(current);
      final resp = await client.head<dynamic>(
        current.toString(),
        cancelToken: cancelToken,
        options: Options(
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final status = resp.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = resp.headers.value('location');
        if (location == null || location.isEmpty || hop == _maxRedirects) {
          return false;
        }
        current = current.resolve(location);
        continue;
      }
      final acceptRanges =
          resp.headers.value('accept-ranges')?.toLowerCase() ?? '';
      return acceptRanges.contains('bytes');
    }
    return false;
  }

  Future<Response<ResponseBody>> _getStreamWithRedirectsAndBackoff(
    Uri initial, {
    required Map<String, String> headers,
    CancelToken? cancelToken,
  }) async {
    for (var attempt = 0; attempt <= _maxRateLimitRetries; attempt++) {
      var current = initial;
      for (var hop = 0; hop <= _maxRedirects; hop++) {
        _guard.validateRemoteUri(current);
        final client = await _clientForHop(current);

        final resp = await client.get<ResponseBody>(
          current.toString(),
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: headers,
            followRedirects: false,
            validateStatus: (s) => s != null && s < 600,
          ),
        );
        final status = resp.statusCode ?? 0;

        if (status >= 300 && status < 400) {
          await resp.data?.stream.drain<void>();
          final location = resp.headers.value('location');
          if (location == null || location.isEmpty) {
            throw PluginException(
              'Redirect ($status) missing Location header.',
            );
          }
          if (hop == _maxRedirects) {
            throw const PluginSecurityException('Too many redirects.');
          }
          current = current.resolve(location);
          continue;
        }

        if ((status == 429 || status == 503) &&
            attempt < _maxRateLimitRetries) {
          await resp.data?.stream.drain<void>();
          await Future<void>.delayed(_rateLimitDelay(resp.headers, attempt));
          break;
        }

        if (status != 200 && status != 206) {
          await resp.data?.stream.drain<void>();
          if (status == 429) {
            throw const PluginException(
              'Rate limited (HTTP 429). Wait a moment and tap Resume All.',
              statusCode: 429,
            );
          }
          throw PluginException(
            'Download failed with HTTP $status.',
            statusCode: status,
          );
        }

        return resp;
      }
    }
    throw const PluginException(
      'Rate limited (HTTP 429). Wait a moment and tap Resume All.',
      statusCode: 429,
    );
  }

  Future<String> _uniqueDestinationPath(
    String canonicalDest,
    String root,
  ) async {
    if (!await File(canonicalDest).exists()) {
      return canonicalDest;
    }
    final dir = p.dirname(canonicalDest);
    final stem = p.basenameWithoutExtension(canonicalDest);
    final ext = p.extension(canonicalDest);
    for (var i = 1; i < 1000; i++) {
      final candidate = p.canonicalize(p.join(dir, '$stem ($i)$ext'));
      if (p.isWithin(root, candidate) && !await File(candidate).exists()) {
        return candidate;
      }
    }
    return canonicalDest;
  }

  /// Executes or resumes a single download with HTTP Range validation and SHA-256 deduplication.
  Future<Download> processDownload(Download item) async {
    await _acquireSlot();
    final cancelToken = CancelToken();
    _activeTokens[item.id] = cancelToken;
    try {
      final queued = _db.getDownloads().where((d) => d.id == item.id);
      if (queued.isNotEmpty) {
        final latest = queued.first;
        if (latest.status == DownloadStatus.paused ||
            latest.status == DownloadStatus.canceled) {
          return latest;
        }
      }
      final root = p.canonicalize(_downloadsDir);
      final canonicalDest = p.canonicalize(item.destinationPath);
      if (!p.isWithin(root, canonicalDest)) {
        throw const PluginSecurityException(
          'Destination path is outside downloads directory.',
        );
      }

      final uri = Uri.parse(item.url);
      _guard.validateRemoteUri(uri);
      if (resolveDns) {
        await _guard.validateResolvedHost(
          uri,
          lookup: _coordinator.resolveHost,
        );
      }

      final destFile = File(canonicalDest);
      await destFile.parent.create(recursive: true);

      final partialFile = _partialFileFor(canonicalDest, item.id);
      final existingBytes = await partialFile.exists()
          ? await partialFile.length()
          : 0;

      // Validate Range support before appending to partial file (Section 10).
      var useResume = false;
      if (existingBytes > 0) {
        useResume = await _headAcceptRangesWithRedirects(uri, cancelToken);
      }
      final discardingPartial = existingBytes > 0 && !useResume;

      var current = item.copyWith(
        status: DownloadStatus.downloading,
        updatedAt: DateTime.now(),
        supportsRange: useResume,
        bytesReceived: useResume ? existingBytes : 0,
        // Clear prior failure copy; surface restart notice when Range is unavailable.
        errorMessage: discardingPartial ? kRestartingNoResumeMessage : '',
      );
      _db.upsertDownload(current);

      final headers = <String, String>{};
      if (useResume && existingBytes > 0) {
        headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await _getStreamWithRedirectsAndBackoff(
        uri,
        headers: headers,
        cancelToken: cancelToken,
      );

      final contentLength = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      final baseBytes = useResume && response.statusCode == 206
          ? existingBytes
          : 0;
      if (contentLength != null && baseBytes + contentLength > maxFileBytes) {
        await response.data?.stream.drain<void>();
        throw const PluginSecurityException(
          'Downloaded payload exceeds size limit.',
        );
      }

      final knownTotal = contentLength != null
          ? baseBytes + contentLength
          : current.totalBytes;
      if (knownTotal != null && knownTotal != current.totalBytes) {
        current = current.copyWith(totalBytes: knownTotal);
        _db.upsertDownload(current);
      }

      final appendMode =
          useResume && response.statusCode == 206 && await partialFile.exists();
      final raf = await partialFile.open(
        mode: appendMode ? FileMode.append : FileMode.write,
      );
      var receivedNow = 0;
      var lastProgressWrite = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        final stream = response.data?.stream;
        if (stream != null) {
          await for (final chunk in stream) {
            receivedNow += chunk.length;
            if (baseBytes + receivedNow > maxFileBytes) {
              throw const PluginSecurityException(
                'Downloaded payload exceeds size limit.',
              );
            }
            await raf.writeFrom(chunk);
            final now = DateTime.now();
            if (now.difference(lastProgressWrite) >= _progressUpsertInterval) {
              lastProgressWrite = now;
              current = current.copyWith(
                bytesReceived: baseBytes + receivedNow,
                totalBytes: knownTotal ?? current.totalBytes,
                updatedAt: now,
              );
              _db.upsertDownload(current);
            }
          }
        }
      } catch (e) {
        await raf.close();
        if (e is PluginSecurityException && await partialFile.exists()) {
          await partialFile.delete();
        }
        rethrow;
      }
      await raf.close();

      // Inspect only the leading header bytes and hash via chunked streaming.
      final headerBytes = <int>[];
      var totalLength = 0;
      await for (final chunk in partialFile.openRead()) {
        totalLength += chunk.length;
        if (headerBytes.length < 256) {
          final needed = 256 - headerBytes.length;
          headerBytes.addAll(chunk.take(needed));
        }
      }
      final headerPrefix = Uint8List.fromList(headerBytes);

      if (_media.isDangerousExecutableOrScript(headerPrefix)) {
        await partialFile.delete();
        throw const PluginSecurityException(
          'Blocked unsafe executable or script payload.',
        );
      }
      final digest = await sha256.bind(partialFile.openRead()).first;
      final hash = digest.toString();

      // Duplicate detection by SHA-256 (with sandbox containment check).
      final duplicate = _db.findMediaFileBySha256(hash);
      String finalPath = canonicalDest;
      String resolvedMimeType;
      if (duplicate != null &&
          p.isWithin(root, p.canonicalize(duplicate.localPath)) &&
          await File(duplicate.localPath).exists()) {
        await partialFile.delete();
        finalPath = duplicate.localPath;
        resolvedMimeType = duplicate.mimeType;
      } else {
        finalPath = await _serialized(() async {
          final chosen = await _uniqueDestinationPath(canonicalDest, root);
          await partialFile.rename(chosen);
          return chosen;
        });
        resolvedMimeType =
            _media.detectFileSignature(headerPrefix) ??
            'application/octet-stream';
        _db.upsertMediaFile(
          MediaFile(
            id: 'media:${item.attachmentId}:$hash',
            attachmentId: item.attachmentId,
            sourceId: item.sourceId,
            localPath: finalPath,
            mimeType: resolvedMimeType,
            fileSizeBytes: totalLength,
            sha256Hash: hash,
            createdAt: DateTime.now(),
          ),
        );
        if (resolvedMimeType.startsWith('image/')) {
          final phash = await PerceptualHashService.computeDHashFromFile(
            finalPath,
          );
          if (phash != null) {
            _db.updateMediaPerceptualHash(
              attachmentId: item.attachmentId,
              sourceId: item.sourceId,
              perceptualHash: phash,
            );
          }
        } else if (resolvedMimeType.startsWith('video/')) {
          unawaited(
            _cacheVideoPoster(
              sourceId: item.sourceId,
              attachmentId: item.attachmentId,
              videoPath: finalPath,
            ),
          );
        }
      }

      current = current.copyWith(
        destinationPath: finalPath,
        status: DownloadStatus.completed,
        updatedAt: DateTime.now(),
        bytesReceived: totalLength,
        totalBytes: totalLength,
        sha256Hash: hash,
        errorMessage: '',
      );
      _db.upsertDownload(current);
      if (onFileCompleted != null) {
        try {
          await onFileCompleted!(finalPath, current.filename, resolvedMimeType);
        } catch (_) {
          // Custom location export is best-effort; keep primary download completed.
        }
      }
      return current;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        final reason = e.error?.toString();
        if (reason == 'canceled') {
          await _deletePartialBestEffort(item.destinationPath, item.id);
          final canceled = item.copyWith(
            status: DownloadStatus.canceled,
            updatedAt: DateTime.now(),
          );
          _db.upsertDownload(canceled);
          return canceled;
        }
        final paused = item.copyWith(
          status: DownloadStatus.paused,
          updatedAt: DateTime.now(),
        );
        _db.upsertDownload(paused);
        return paused;
      }
      final failed = item.copyWith(
        status: DownloadStatus.failed,
        updatedAt: DateTime.now(),
        retryCount: item.retryCount + 1,
        errorMessage: describeOrbixaError(e, resource: 'download').summary,
      );
      _db.upsertDownload(failed);
      return failed;
    } catch (e) {
      final failed = item.copyWith(
        status: DownloadStatus.failed,
        updatedAt: DateTime.now(),
        retryCount: item.retryCount + 1,
        errorMessage: describeOrbixaError(e, resource: 'download').summary,
      );
      _db.upsertDownload(failed);
      return failed;
    } finally {
      if (identical(_activeTokens[item.id], cancelToken)) {
        _activeTokens.remove(item.id);
      }
      _releaseSlot();
    }
  }

  /// Fetches the board thumbnail and writes a sidecar poster next to [videoPath].
  Future<void> _cacheVideoPoster({
    required String sourceId,
    required String attachmentId,
    required String videoPath,
  }) async {
    final poster = File(libraryVideoPosterPath(videoPath));
    if (await poster.exists()) return;

    final thumbUrl = _db.getAttachmentThumbnailUrl(
      attachmentId: attachmentId,
      sourceId: sourceId,
    );
    if (thumbUrl == null || thumbUrl.isEmpty) return;

    final parsed = Uri.tryParse(thumbUrl);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https')) {
      return;
    }

    try {
      _guard.validateRemoteUri(parsed);
    } on PluginSecurityException {
      return;
    }

    try {
      final client = AppPluginHttpClient(
        maxResponseBytes: 8 * 1024 * 1024,
        resolveDns: resolveDns,
        securityGuard: _guard,
        coordinator: _coordinator,
      );
      final resp = await client.getBytes(
        parsed,
        headers: const {
          'Accept': 'image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8',
        },
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;
      final bytes = resp.bytes;
      if (bytes.isEmpty || _media.isDangerousExecutableOrScript(bytes)) {
        return;
      }
      final first = bytes.first;
      if (first == 0x3C || first == 0x7B || first == 0x5B) return;
      final sig = _media.detectFileSignature(
        Uint8List.fromList(bytes.take(32).toList()),
      );
      if (sig != null && !sig.startsWith('image/')) return;

      final tmp = File('${poster.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(poster.path);
    } catch (_) {
      // Poster is best-effort; the library falls back to remote thumb / icon.
    }
  }
}
