import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Short pause so a pointer sweep across catalog cards does not start a fetch.
const Duration kCatalogPrefetchIntentDelay = Duration(milliseconds: 180);

/// True when SQLite already holds replies, or the thread has no replies to fetch.
bool catalogThreadCacheLooksHydrated(Thread cached) {
  if (cached.posts.length > 1) return true;
  return cached.replyCount <= 0 && cached.posts.isNotEmpty;
}

/// OP thumbnail URL for catalog prefetch. Never returns the original media URL.
String? catalogOpThumbnailUrl(Thread thread) {
  if (thread.opPost.attachments.isEmpty) return null;
  final url = thread.opPost.attachments.first.thumbnailUrl;
  if (url == null || url.isEmpty) return null;
  return url;
}

typedef CatalogPrefetchRunner = Future<void> Function(Thread thread);

/// Warms at most one catalog thread at a time after hover or keyboard focus.
class CatalogPrefetchController {
  CatalogPrefetchController({
    required CatalogPrefetchRunner onPrefetch,
    this.intentDelay = kCatalogPrefetchIntentDelay,
  }) : _onPrefetch = onPrefetch;

  final CatalogPrefetchRunner _onPrefetch;
  final Duration intentDelay;

  final Map<String, Thread> _intended = <String, Thread>{};
  Timer? _intentTimer;
  String? _armedScopedId;
  Thread? _queued;
  bool _inFlight = false;
  bool _disposed = false;
  int _generation = 0;

  bool get isInFlight => _inFlight;

  String? get inFlightScopedId => _inFlightScopedId;

  String? _inFlightScopedId;

  /// Pointer hover or keyboard focus settled on [thread].
  void arm(Thread thread) {
    if (_disposed) return;
    _intended[thread.scopedId] = thread;
    _armedScopedId = thread.scopedId;
    _intentTimer?.cancel();
    _intentTimer = Timer(intentDelay, () => _onIntentElapsed(thread));
  }

  /// Pointer left or keyboard focus left [thread].
  void disarm(Thread thread) {
    if (_disposed) return;
    _intended.remove(thread.scopedId);
    if (_armedScopedId == thread.scopedId) {
      _intentTimer?.cancel();
      _intentTimer = null;
      _armedScopedId = null;
    }
    if (_queued?.scopedId == thread.scopedId) {
      _queued = null;
    }
  }

  /// Drops a pending intent delay without aborting an in-flight fetch.
  void cancelPending() {
    _intentTimer?.cancel();
    _intentTimer = null;
    _armedScopedId = null;
    _queued = null;
    _intended.clear();
  }

  void dispose() {
    _disposed = true;
    _generation += 1;
    cancelPending();
  }

  void _onIntentElapsed(Thread thread) {
    _intentTimer = null;
    if (_disposed) return;
    if (!_intended.containsKey(thread.scopedId)) return;
    if (_inFlight) {
      _queued = thread;
      return;
    }
    unawaited(_run(thread));
  }

  Future<void> _run(Thread thread) async {
    if (_disposed) return;
    _inFlight = true;
    _inFlightScopedId = thread.scopedId;
    final generation = _generation;
    try {
      await _onPrefetch(thread);
    } catch (_) {
      // Prefetch must never surface errors into the catalog pane.
    } finally {
      if (generation == _generation) {
        _inFlight = false;
        _inFlightScopedId = null;
        final next = _queued;
        _queued = null;
        if (!_disposed &&
            next != null &&
            _intended.containsKey(next.scopedId)) {
          unawaited(_run(next));
        }
      }
    }
  }
}

/// Hover and focus target that arms [controller] after the intent delay.
class CatalogPrefetchTarget extends StatefulWidget {
  const CatalogPrefetchTarget({
    super.key,
    required this.thread,
    required this.controller,
    required this.child,
  });

  final Thread thread;
  final CatalogPrefetchController controller;
  final Widget child;

  @override
  State<CatalogPrefetchTarget> createState() => _CatalogPrefetchTargetState();
}

class _CatalogPrefetchTargetState extends State<CatalogPrefetchTarget> {
  late final FocusNode _focusNode = FocusNode(
    canRequestFocus: true,
    skipTraversal: true,
    debugLabel: 'catalog-prefetch-${widget.thread.scopedId}',
  );
  bool _hovering = false;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_syncIntent);
  }

  @override
  void didUpdateWidget(covariant CatalogPrefetchTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thread.scopedId != widget.thread.scopedId) {
      if (_armed) {
        oldWidget.controller.disarm(oldWidget.thread);
        _armed = false;
      }
      _syncIntent();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_syncIntent);
    if (_armed) {
      widget.controller.disarm(widget.thread);
    }
    _focusNode.dispose();
    super.dispose();
  }

  void _syncIntent() {
    final wantsPrefetch = _hovering || _focusNode.hasFocus;
    if (wantsPrefetch && !_armed) {
      _armed = true;
      widget.controller.arm(widget.thread);
    } else if (!wantsPrefetch && _armed) {
      _armed = false;
      widget.controller.disarm(widget.thread);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        _hovering = true;
        _syncIntent();
      },
      onExit: (_) {
        _hovering = false;
        _syncIntent();
      },
      child: Focus(focusNode: _focusNode, child: widget.child),
    );
  }
}
