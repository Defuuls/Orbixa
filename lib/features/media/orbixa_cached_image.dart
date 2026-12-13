import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

import '../../app/providers.dart';

/// Image widget backed by [DiskMediaCache] with bounded LRU eviction,
/// pre-flight redirect/DNS SSRF validation, and payload safety checks.
class OrbixaCachedImage extends ConsumerStatefulWidget {
  const OrbixaCachedImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;

  @override
  ConsumerState<OrbixaCachedImage> createState() => _OrbixaCachedImageState();
}

class _OrbixaCachedImageState extends ConsumerState<OrbixaCachedImage> {
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const MediaInspector _media = MediaInspector();
  static const int _maxRedirects = 5;
  static const int _maxImageBytes = 50 * 1024 * 1024;
  static final Dio _sharedDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {
        'User-Agent': 'Orbixa/4.0 (Read-Only Imageboard Browser)',
      },
    ),
  );

  File? _cachedFile;
  bool _blockedOrFailed = false;
  int _resolveEpoch = 0;

  @override
  void initState() {
    super.initState();
    _resolveCache();
  }

  @override
  void didUpdateWidget(covariant OrbixaCachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _cachedFile = null;
      _blockedOrFailed = false;
      _resolveCache();
    }
  }

  Future<void> _resolveCache() async {
    final epoch = ++_resolveEpoch;
    final url = widget.url;
    final parsed = Uri.tryParse(url);
    if (parsed == null) {
      if (mounted) setState(() => _blockedOrFailed = true);
      return;
    }
    try {
      _guard.validateRemoteUri(parsed);
    } on PluginSecurityException {
      if (mounted) setState(() => _blockedOrFailed = true);
      return;
    }

    final cache = ref.read(diskMediaCacheProvider);
    final existing = await cache.getFile(url);
    if (!mounted || epoch != _resolveEpoch) return;
    if (existing != null) {
      setState(() => _cachedFile = existing);
      return;
    }

    try {
      var currentUri = parsed;
      late Response<ResponseBody> resp;

      for (var hop = 0; hop <= _maxRedirects; hop++) {
        _guard.validateRemoteUri(currentUri);
        await _guard.validateResolvedHost(currentUri);
        if (!mounted || epoch != _resolveEpoch) return;

        resp = await _sharedDio.get<ResponseBody>(
          currentUri.toString(),
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: false,
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        final status = resp.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          await resp.data?.stream.drain<void>();
          final location = resp.headers.value('location');
          if (location == null || location.isEmpty) break;
          if (hop == _maxRedirects) {
            throw const PluginSecurityException('Too many redirects.');
          }
          currentUri = currentUri.resolve(location);
          continue;
        }
        break;
      }

      if (!mounted || epoch != _resolveEpoch) {
        await resp.data?.stream.drain<void>();
        return;
      }
      final finalStatus = resp.statusCode ?? 0;
      if (finalStatus < 200 || finalStatus >= 300) {
        await resp.data?.stream.drain<void>();
        setState(() => _blockedOrFailed = true);
        return;
      }

      final contentLength = int.tryParse(
        resp.headers.value('content-length') ?? '',
      );
      if (contentLength != null && contentLength > _maxImageBytes) {
        await resp.data?.stream.drain<void>();
        setState(() => _blockedOrFailed = true);
        return;
      }

      final builder = BytesBuilder(copy: false);
      final bodyStream = resp.data?.stream;
      if (bodyStream != null) {
        await for (final chunk in bodyStream) {
          if (builder.length + chunk.length > _maxImageBytes) {
            setState(() => _blockedOrFailed = true);
            return;
          }
          builder.add(chunk);
        }
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        setState(() => _blockedOrFailed = true);
        return;
      }
      if (_media.isDangerousExecutableOrScript(bytes)) {
        setState(() => _blockedOrFailed = true);
        return;
      }

      final stored = await cache.putBytes(url, bytes);
      if (mounted && epoch == _resolveEpoch) {
        setState(() => _cachedFile = stored);
      }
    } catch (_) {
      if (mounted && epoch == _resolveEpoch) {
        setState(() => _blockedOrFailed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_blockedOrFailed) {
      return _fallback();
    }
    if (_cachedFile != null && _cachedFile!.existsSync()) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final cacheWidth =
          (widget.width != null && widget.width!.isFinite && widget.width! > 0)
          ? (widget.width! * dpr).round()
          : null;
      final cacheHeight =
          (widget.height != null &&
              widget.height!.isFinite &&
              widget.height! > 0)
          ? (widget.height! * dpr).round()
          : null;
      return Image.file(
        _cachedFile!,
        width: widget.width,
        height: widget.height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        fit: widget.fit,
        errorBuilder: (_, _, _) => _fallback(),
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

  Widget _fallback() {
    return widget.errorWidget ??
        Container(
          width: widget.width,
          height: widget.height,
          color: Colors.black26,
          child: const Icon(Icons.broken_image_outlined),
        );
  }
}
