import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

import '../../app/providers.dart';
import '../../core/networking/app_http_client.dart';
import '../../platform/device_performance.dart';
import 'orbixa_image_retry_affordance.dart';

/// Image widget backed by [DiskMediaCache] with bounded LRU eviction,
/// pre-flight redirect/DNS SSRF validation, and payload safety checks.
class OrbixaCachedImage extends ConsumerStatefulWidget {
  const OrbixaCachedImage({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
    this.onFailedChanged,
  });

  /// Warms [url] into [cache] when it is missing. Catalog prefetch uses this
  /// for the OP thumbnail only and never follows a fallback original URL.
  static Future<void> prefetchThumbnail({
    required String url,
    required DiskMediaCache cache,
  }) async {
    if (url.isEmpty) return;
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.scheme == 'file') return;
    try {
      const PluginSecurityGuard().validateRemoteUri(parsed);
    } on PluginSecurityException {
      return;
    }
    if (await cache.getFile(url) != null) return;
    try {
      final resp = await _prefetchHttpClient.getBytes(
        parsed,
        headers: const {
          'Accept': 'image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8',
        },
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;
      final bytes = resp.bytes;
      if (bytes.isEmpty ||
          const MediaInspector().isDangerousExecutableOrScript(bytes)) {
        return;
      }
      final first = bytes.first;
      if (first == 0x3C || first == 0x7B || first == 0x5B) return;
      final sig = const MediaInspector().detectFileSignature(
        Uint8List.fromList(bytes.take(32).toList()),
      );
      if (sig != null && !sig.startsWith('image/')) return;
      await cache.putBytes(url, bytes);
    } catch (_) {
      // Prefetch failures stay silent so catalog browsing is undisturbed.
    }
  }

  static final AppPluginHttpClient _prefetchHttpClient = AppPluginHttpClient(
    maxResponseBytes: 50 * 1024 * 1024,
  );

  final String url;
  final String? fallbackUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;

  /// Reports settled load outcome: `true` when showing the failed/retry UI,
  /// `false` when a decoded image is available or a retry was requested.
  final ValueChanged<bool>? onFailedChanged;

  @override
  ConsumerState<OrbixaCachedImage> createState() => _OrbixaCachedImageState();
}

class _OrbixaCachedImageState extends ConsumerState<OrbixaCachedImage> {
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const MediaInspector _media = MediaInspector();
  static const int _maxImageBytes = 50 * 1024 * 1024;
  static final AppPluginHttpClient _httpClient = AppPluginHttpClient(
    maxResponseBytes: _maxImageBytes,
  );

  File? _cachedFile;
  bool _blockedOrFailed = false;
  bool _triedFallback = false;
  bool _disableResize = false;
  late String _activeUrl;
  int _resolveEpoch = 0;
  bool? _lastReportedFailed;

  @override
  void initState() {
    super.initState();
    _activeUrl = widget.url;
    _resolveCache();
  }

  @override
  void didUpdateWidget(covariant OrbixaCachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fallbackUrl != widget.fallbackUrl) {
      _cachedFile = null;
      _blockedOrFailed = false;
      _triedFallback = false;
      _disableResize = false;
      _activeUrl = widget.url;
      _reportFailed(false);
      _resolveCache();
    }
  }

  void _reportFailed(bool failed) {
    if (_lastReportedFailed == failed) return;
    _lastReportedFailed = failed;
    widget.onFailedChanged?.call(failed);
  }

  void _handleFailure() {
    if (!mounted) return;
    final fallback = widget.fallbackUrl;
    if (!_triedFallback &&
        fallback != null &&
        fallback.isNotEmpty &&
        fallback != _activeUrl) {
      _triedFallback = true;
      _cachedFile = null;
      _blockedOrFailed = false;
      _disableResize = false;
      _activeUrl = fallback;
      _resolveCache();
      return;
    }
    setState(() => _blockedOrFailed = true);
    _reportFailed(true);
  }

  bool _isValidImagePayload(Uint8List bytes) {
    if (bytes.isEmpty || _media.isDangerousExecutableOrScript(bytes)) {
      return false;
    }
    // Reject obvious HTML/XML/JSON error responses even if < 256 bytes or 200 OK.
    final first = bytes.first;
    if (first == 0x3C || first == 0x7B || first == 0x5B) {
      return false;
    }
    final sig = _media.detectFileSignature(
      Uint8List.fromList(bytes.take(32).toList()),
    );
    if (sig != null && !sig.startsWith('image/')) {
      return false;
    }
    return true;
  }

  Future<void> _resolveCache() async {
    final epoch = ++_resolveEpoch;
    final url = _activeUrl;
    final parsed = Uri.tryParse(url);
    if (parsed == null) {
      _handleFailure();
      return;
    }

    if (parsed.scheme == 'file') {
      try {
        final localFile = File.fromUri(parsed);
        final exists = await localFile.exists();
        if (!mounted || epoch != _resolveEpoch) return;
        if (exists) {
          setState(() => _cachedFile = localFile);
          _reportFailed(false);
        } else {
          _handleFailure();
        }
      } catch (_) {
        if (mounted && epoch == _resolveEpoch) {
          _handleFailure();
        }
      }
      return;
    }

    try {
      _guard.validateRemoteUri(parsed);
    } on PluginSecurityException {
      _handleFailure();
      return;
    }

    final cache = ref.read(diskMediaCacheProvider);
    final existing = await cache.getFile(url);
    if (!mounted || epoch != _resolveEpoch) return;
    if (existing != null) {
      setState(() => _cachedFile = existing);
      _reportFailed(false);
      return;
    }

    try {
      final resp = await _httpClient.getBytes(
        parsed,
        headers: const {
          'Accept': 'image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8',
        },
      );
      if (!mounted || epoch != _resolveEpoch) return;
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        _handleFailure();
        return;
      }

      final bytes = resp.bytes;
      if (!_isValidImagePayload(bytes)) {
        _handleFailure();
        return;
      }

      final stored = await cache.putBytes(url, bytes);
      if (mounted && epoch == _resolveEpoch) {
        setState(() => _cachedFile = stored);
        _reportFailed(false);
      }
    } catch (_) {
      if (mounted && epoch == _resolveEpoch) {
        _handleFailure();
      }
    }
  }

  void _deleteCachedIfRemote(File? file, String url) {
    if (file == null) return;
    final parsed = Uri.tryParse(url);
    if (parsed?.scheme == 'file') return;
    unawaited(file.delete().catchError((_) => file));
  }

  void _retry() {
    if (!mounted) return;
    _deleteCachedIfRemote(_cachedFile, _activeUrl);
    _reportFailed(false);
    setState(() {
      _cachedFile = null;
      _triedFallback = false;
      _blockedOrFailed = false;
      _disableResize = false;
      _activeUrl = widget.url;
    });
    _resolveCache();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(mediaCacheGenerationProvider, (previous, next) {
      if (previous == next) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _reportFailed(false);
        setState(() {
          _cachedFile = null;
          _blockedOrFailed = false;
          _triedFallback = false;
          _disableResize = false;
          _activeUrl = widget.url;
        });
        _resolveCache();
      });
    });

    if (_blockedOrFailed) {
      return _fallback(context);
    }
    if (_cachedFile != null && _cachedFile!.existsSync()) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return LayoutBuilder(
        builder: (context, constraints) {
          final layoutWidth =
              (widget.width != null &&
                  widget.width!.isFinite &&
                  widget.width! > 0)
              ? widget.width
              : null;
          final layoutHeight =
              (widget.height != null &&
                  widget.height!.isFinite &&
                  widget.height! > 0)
              ? widget.height
              : null;
          final effectiveWidth =
              layoutWidth ??
              (constraints.maxWidth.isFinite && constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : null);
          // Image.file's default resize policy is exact. Passing both axes
          // stretches a portrait thumbnail into the widget box (and the iOS
          // codec often rejects that size). One edge keeps the file's
          // orientation and lets BoxFit crop or letterbox it.
          int? cacheWidth;
          int? cacheHeight;
          if (!_disableResize) {
            final profile = DevicePerformance.current;
            final rawWidth = effectiveWidth != null
                ? profile.capDecode((effectiveWidth * dpr).round())
                : 0;
            final rawHeight = layoutHeight != null
                ? profile.capDecode((layoutHeight * dpr).round())
                : 0;
            if (rawWidth > 0 && (rawHeight <= 0 || rawWidth <= rawHeight)) {
              cacheWidth = rawWidth;
            } else if (rawHeight > 0) {
              cacheHeight = rawHeight;
            }
          }
          return Image.file(
            _cachedFile!,
            // A new state when the decode size changes, so a failed resized
            // attempt cannot reuse its error and skip the unscaled retry.
            key: ValueKey(
              '${_cachedFile!.path}:$_disableResize:$_resolveEpoch',
            ),
            width: layoutWidth,
            height: layoutHeight,
            cacheWidth: cacheWidth,
            cacheHeight: cacheHeight,
            fit: widget.fit,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) {
              final failedEpoch = _resolveEpoch;
              if (!_disableResize &&
                  (cacheWidth != null || cacheHeight != null)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && failedEpoch == _resolveEpoch) {
                    setState(() => _disableResize = true);
                  }
                });
                return SizedBox(
                  width: layoutWidth,
                  height: layoutHeight,
                  child: const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              final failedFile = _cachedFile;
              final failedUrl = _activeUrl;
              _deleteCachedIfRemote(failedFile, failedUrl);
              final fallback = widget.fallbackUrl;
              if (!_triedFallback &&
                  fallback != null &&
                  fallback.isNotEmpty &&
                  fallback != _activeUrl) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && failedEpoch == _resolveEpoch) {
                    _handleFailure();
                  }
                });
                return SizedBox(
                  width: layoutWidth,
                  height: layoutHeight,
                  child: const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && failedEpoch == _resolveEpoch) {
                  setState(() {
                    _cachedFile = null;
                    _blockedOrFailed = true;
                  });
                  _reportFailed(true);
                }
              });
              return _fallback(context);
            },
          );
        },
      );
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final base =
        widget.errorWidget ??
        Container(
          width: widget.width,
          height: widget.height,
          color: colors.surfaceContainerHighest,
          child: const Icon(Icons.broken_image_outlined),
        );

    return OrbixaImageRetryAffordance(
      onRetry: _retry,
      width: widget.width,
      height: widget.height,
      child: base,
    );
  }
}
