import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../core/networking/app_http_client.dart';
import '../../platform/device_performance.dart';
import 'orbixa_image_retry_affordance.dart';
import 'stealth_image_wrapper.dart';

const int _orbixaCachedImageMaxBytes = 50 * 1024 * 1024;

/// HTTP client used by [OrbixaCachedImage]. Tests override this per
/// [ProviderScope] so concurrent suites cannot leak a fake adapter.
final orbixaCachedImageHttpClientProvider = Provider<AppPluginHttpClient>((
  ref,
) {
  return AppPluginHttpClient(maxResponseBytes: _orbixaCachedImageMaxBytes);
});

/// Image widget backed by [DiskMediaCache] with bounded LRU eviction,
/// pre-flight redirect/DNS SSRF validation, and payload safety checks.
class OrbixaCachedImage extends ConsumerStatefulWidget {
  const OrbixaCachedImage({
    super.key,
    required this.url,
    this.fallbackUrl,
    this.placeholderUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
    this.onFailedChanged,
    this.blurInStealth = true,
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

  /// Disk-cached URL painted immediately while [url] is still fetching.
  ///
  /// The placeholder is shown only when [DiskMediaCache] already has that file
  /// and does not yet have [url]. A cache miss does not start a second fetch.
  final String? placeholderUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;

  /// Reports settled load outcome: `true` when showing the failed/retry UI,
  /// `false` when a decoded image is available or a retry was requested.
  final ValueChanged<bool>? onFailedChanged;

  /// Whether Stealth Privacy Mode blurs the picture. Turn it off only where the
  /// reader opened this picture on purpose, such as the full-screen viewer.
  final bool blurInStealth;

  @override
  ConsumerState<OrbixaCachedImage> createState() => _OrbixaCachedImageState();
}

class _OrbixaCachedImageState extends ConsumerState<OrbixaCachedImage> {
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const MediaInspector _media = MediaInspector();

  File? _cachedFile;
  File? _placeholderFile;
  bool _blockedOrFailed = false;
  bool _triedFallback = false;
  bool _disableResize = false;
  late String _activeUrl;
  int _resolveEpoch = 0;
  bool? _lastReportedFailed;
  CancelToken? _cancelToken;

  AppPluginHttpClient get _httpClient =>
      ref.read(orbixaCachedImageHttpClientProvider);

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
        oldWidget.fallbackUrl != widget.fallbackUrl ||
        oldWidget.placeholderUrl != widget.placeholderUrl) {
      _cancelInFlight('image url changed');
      _cachedFile = null;
      _placeholderFile = null;
      _blockedOrFailed = false;
      _triedFallback = false;
      _disableResize = false;
      _activeUrl = widget.url;
      _reportFailed(false);
      _resolveCache();
    }
  }

  @override
  void dispose() {
    _cancelInFlight('image no longer visible');
    super.dispose();
  }

  void _cancelInFlight(String reason) {
    final token = _cancelToken;
    _cancelToken = null;
    if (token != null && !token.isCancelled) {
      token.cancel(reason);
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
      _placeholderFile = null;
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

  Future<void> _maybePaintCachedPlaceholder(
    DiskMediaCache cache,
    String url,
    int epoch,
  ) async {
    final placeholder = widget.placeholderUrl;
    if (placeholder == null ||
        placeholder.isEmpty ||
        placeholder == url ||
        _triedFallback) {
      return;
    }
    final parsed = Uri.tryParse(placeholder);
    if (parsed == null) return;
    if (parsed.scheme != 'file') {
      try {
        _guard.validateRemoteUri(parsed);
      } on PluginSecurityException {
        return;
      }
    }
    final existing = parsed.scheme == 'file'
        ? (await File.fromUri(parsed).exists() ? File.fromUri(parsed) : null)
        : await cache.getFile(placeholder);
    if (!mounted || epoch != _resolveEpoch) return;
    if (existing != null) {
      setState(() => _placeholderFile = existing);
    }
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
          setState(() {
            _cachedFile = localFile;
            _placeholderFile = null;
          });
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
      setState(() {
        _cachedFile = existing;
        _placeholderFile = null;
      });
      _reportFailed(false);
      return;
    }

    await _maybePaintCachedPlaceholder(cache, url, epoch);
    if (!mounted || epoch != _resolveEpoch) return;

    final token = CancelToken();
    _cancelToken = token;
    try {
      AppBinaryHttpResponse? fetched;
      Object? fetchError;
      StackTrace? fetchStack;
      await Zone.root.run(() async {
        try {
          fetched = await _httpClient.getBytes(
            parsed,
            headers: const {
              'Accept': 'image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8',
            },
            cancelToken: token,
          );
        } catch (error, stack) {
          fetchError = error;
          fetchStack = stack;
        }
      });
      if (fetchError != null) {
        Error.throwWithStackTrace(fetchError!, fetchStack!);
      }
      final resp = fetched!;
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
        setState(() {
          _cachedFile = stored;
          _placeholderFile = null;
        });
        _reportFailed(false);
      }
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        return;
      }
      if (mounted && epoch == _resolveEpoch) {
        _handleFailure();
      }
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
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
    _cancelInFlight('image retry');
    _deleteCachedIfRemote(_cachedFile, _activeUrl);
    _reportFailed(false);
    setState(() {
      _cachedFile = null;
      _placeholderFile = null;
      _triedFallback = false;
      _blockedOrFailed = false;
      _disableResize = false;
      _activeUrl = widget.url;
    });
    _resolveCache();
  }

  ({int? cacheWidth, int? cacheHeight}) _decodeSize({
    required double dpr,
    required double? layoutWidth,
    required double? layoutHeight,
    required BoxConstraints constraints,
  }) {
    final profile = DevicePerformance.current;
    if (_disableResize) {
      // Keep the one-edge policy, but never decode past the device budget.
      return (cacheWidth: profile.maxDecodeEdge, cacheHeight: null);
    }
    final effectiveWidth =
        layoutWidth ??
        (constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : null);
    final rawWidth = effectiveWidth != null
        ? profile.capDecode((effectiveWidth * dpr).round())
        : 0;
    final rawHeight = layoutHeight != null
        ? profile.capDecode((layoutHeight * dpr).round())
        : 0;
    if (rawWidth > 0 && (rawHeight <= 0 || rawWidth <= rawHeight)) {
      return (cacheWidth: rawWidth, cacheHeight: null);
    }
    if (rawHeight > 0) {
      return (cacheWidth: null, cacheHeight: rawHeight);
    }
    return (cacheWidth: profile.maxDecodeEdge, cacheHeight: null);
  }

  Widget _decodedImage({
    required File file,
    required double? layoutWidth,
    required double? layoutHeight,
    required int? cacheWidth,
    required int? cacheHeight,
    required bool paintingPlaceholder,
  }) {
    return Image.file(
      file,
      // A new state when the decode size changes, so a failed resized
      // attempt cannot reuse its error and skip the unscaled retry.
      // Omit file.path so gaplessPlayback holds the placeholder frame until
      // the full cached file finishes decoding.
      key: ValueKey('${file.path}:$_disableResize:$_resolveEpoch'),
      width: layoutWidth,
      height: layoutHeight,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fit: widget.fit,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) {
        final failedEpoch = _resolveEpoch;
        if (paintingPlaceholder) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && failedEpoch == _resolveEpoch) {
              setState(() => _placeholderFile = null);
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
        if (!_disableResize && (cacheWidth != null || cacheHeight != null)) {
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
              _placeholderFile = null;
              _blockedOrFailed = true;
            });
            _reportFailed(true);
          }
        });
        return _fallback(context);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(mediaCacheGenerationProvider, (previous, next) {
      if (previous == next) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _cancelInFlight('media cache cleared');
        _reportFailed(false);
        setState(() {
          _cachedFile = null;
          _placeholderFile = null;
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
    final paintFile = (_cachedFile != null && _cachedFile!.existsSync())
        ? _cachedFile
        : (_placeholderFile != null && _placeholderFile!.existsSync()
              ? _placeholderFile
              : null);
    if (paintFile != null) {
      final paintingPlaceholder =
          _cachedFile == null || !_cachedFile!.existsSync();
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final layoutWidth =
          (widget.width != null && widget.width!.isFinite && widget.width! > 0)
          ? widget.width
          : null;
      final layoutHeight =
          (widget.height != null &&
              widget.height!.isFinite &&
              widget.height! > 0)
          ? widget.height
          : null;
      final Widget image;
      if (layoutWidth != null && layoutHeight != null) {
        final decode = _decodeSize(
          dpr: dpr,
          layoutWidth: layoutWidth,
          layoutHeight: layoutHeight,
          constraints: BoxConstraints.tightFor(
            width: layoutWidth,
            height: layoutHeight,
          ),
        );
        image = _decodedImage(
          file: paintFile,
          layoutWidth: layoutWidth,
          layoutHeight: layoutHeight,
          cacheWidth: decode.cacheWidth,
          cacheHeight: decode.cacheHeight,
          paintingPlaceholder: paintingPlaceholder,
        );
      } else {
        image = LayoutBuilder(
          builder: (context, constraints) {
            final decode = _decodeSize(
              dpr: dpr,
              layoutWidth: layoutWidth,
              layoutHeight: layoutHeight,
              constraints: constraints,
            );
            return _decodedImage(
              file: paintFile,
              layoutWidth: layoutWidth,
              layoutHeight: layoutHeight,
              cacheWidth: decode.cacheWidth,
              cacheHeight: decode.cacheHeight,
              paintingPlaceholder: paintingPlaceholder,
            );
          },
        );
      }
      if (!widget.blurInStealth) return image;
      return StealthImageWrapper(key: ValueKey(widget.url), child: image);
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
          child: const Icon(OrbixaIcons.brokenImage),
        );

    return OrbixaImageRetryAffordance(
      onRetry: _retry,
      width: widget.width,
      height: widget.height,
      child: base,
    );
  }
}
