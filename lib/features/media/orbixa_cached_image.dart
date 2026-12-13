import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../../app/providers.dart';

/// Image widget backed by [DiskMediaCache] with bounded LRU eviction and SSRF guard.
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
  File? _cachedFile;
  bool _checkedCache = false;
  bool _blockedUnsafeUrl = false;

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
      _checkedCache = false;
      _blockedUnsafeUrl = false;
      _resolveCache();
    }
  }

  Future<void> _resolveCache() async {
    final parsed = Uri.tryParse(widget.url);
    if (parsed == null) {
      if (mounted) setState(() => _blockedUnsafeUrl = true);
      return;
    }
    try {
      _guard.validateRemoteUri(parsed);
    } on PluginSecurityException {
      if (mounted) setState(() => _blockedUnsafeUrl = true);
      return;
    }

    final cache = ref.read(diskMediaCacheProvider);
    final existing = await cache.getFile(widget.url);
    if (existing != null) {
      if (mounted) {
        setState(() {
          _cachedFile = existing;
          _checkedCache = true;
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _checkedCache = true);
    }

    // Background fetch & store into bounded disk cache for subsequent views.
    try {
      final resp = await Dio().get<List<int>>(
        widget.url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      _guard.validateRemoteUri(resp.realUri);
      final bytes = resp.data;
      if (bytes != null && bytes.isNotEmpty) {
        final stored = await cache.putBytes(widget.url, bytes);
        if (mounted) {
          setState(() => _cachedFile = stored);
        }
      }
    } catch (_) {
      // Network fallback handled by Image.network errorBuilder.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_blockedUnsafeUrl) {
      return _fallback();
    }
    if (_cachedFile != null && _cachedFile!.existsSync()) {
      return Image.file(
        _cachedFile!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) => _fallback(),
      );
    }

    if (!_checkedCache) {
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

    return Image.network(
      widget.url,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      errorBuilder: (_, _, _) => _fallback(),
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
