import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/orbixa_icons.dart';
import '../../platform/device_performance.dart';
import 'orbixa_image_retry_affordance.dart';
import 'stealth_image_wrapper.dart';

/// Local [Image.file] with the same decode budget + retry clarity as
/// [OrbixaCachedImage] (resize → unscaled retry, then visible retry affordance).
class OrbixaLocalImage extends StatefulWidget {
  const OrbixaLocalImage({
    super.key,
    required this.file,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
    this.blurInStealth = true,
  });

  final File file;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;

  /// Whether Stealth Privacy Mode blurs the picture. Turn it off only where the
  /// reader opened this picture on purpose, such as the full-screen viewer.
  final bool blurInStealth;

  @override
  State<OrbixaLocalImage> createState() => _OrbixaLocalImageState();
}

class _OrbixaLocalImageState extends State<OrbixaLocalImage> {
  bool _blockedOrFailed = false;
  bool _disableResize = false;
  int _epoch = 0;

  @override
  void didUpdateWidget(covariant OrbixaLocalImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _blockedOrFailed = false;
      _disableResize = false;
      _epoch++;
    }
  }

  void _retry() {
    if (!mounted) return;
    setState(() {
      _blockedOrFailed = false;
      _disableResize = false;
      _epoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_blockedOrFailed) {
      return _fallback(context);
    }

    if (!widget.file.existsSync()) {
      return _fallback(context);
    }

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

        final image = Image.file(
          widget.file,
          key: ValueKey('${widget.file.path}:$_disableResize:$_epoch'),
          width: layoutWidth,
          height: layoutHeight,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          fit: widget.fit,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) {
            final failedEpoch = _epoch;
            if (!_disableResize &&
                (cacheWidth != null || cacheHeight != null)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && failedEpoch == _epoch) {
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
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && failedEpoch == _epoch) {
                setState(() => _blockedOrFailed = true);
              }
            });
            return _fallback(context);
          },
        );
        if (!widget.blurInStealth) return image;
        return StealthImageWrapper(
          key: ValueKey(widget.file.path),
          child: image,
        );
      },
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
