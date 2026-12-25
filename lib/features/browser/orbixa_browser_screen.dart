import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../platform/platform_bridge.dart';
import 'adblocker.dart';
import 'us_blocklists.dart';

/// Internal Orbixa browser with native adblocking, security guardrails,
/// universal swipe-back, and persistent URL/scroll/bookmark/history memory.
class OrbixaBrowserScreen extends ConsumerStatefulWidget {
  const OrbixaBrowserScreen({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  ConsumerState<OrbixaBrowserScreen> createState() =>
      _OrbixaBrowserScreenState();
}

class _OrbixaBrowserScreenState extends ConsumerState<OrbixaBrowserScreen> {
  static final AdblockerEngine _adblocker = AdblockerEngine();
  static const PluginSecurityGuard _guard = PluginSecurityGuard();
  static const Duration _scrollSaveDebounce = Duration(milliseconds: 350);

  late final TextEditingController _urlCtrl;
  InAppWebViewController? _webViewController;

  late String _currentUrl;
  String _pageTitle = '';
  double _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;
  int _blockedCount = 0;
  String? _restoredScrollForUrl;
  double _swipeBackDeltaX = 0;
  Timer? _scrollSaveTimer;
  String? _pendingScrollUrl;
  int? _pendingScrollY;

  @override
  void initState() {
    super.initState();
    final savedLastUrl = ref.read(browserLastUrlProvider);
    _currentUrl = _normalizeInitialUrl(widget.initialUrl ?? savedLastUrl);
    _urlCtrl = TextEditingController(text: _currentUrl);
    if (ref.read(browserAdblockEnabledProvider)) {
      unawaited(_refreshBlocklists());
    }
  }

  Future<void> _refreshBlocklists() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final cacheFile = File(p.join(supportDir.path, 'us_blocklists.json'));
      final changed = await AdblockListUpdater(
        cacheFile: cacheFile,
      ).ensureLoaded(_adblocker);
      if (!changed || !mounted) return;
      final ctrl = _webViewController;
      if (ctrl != null && ref.read(browserAdblockEnabledProvider)) {
        await ctrl.setSettings(settings: _buildWebViewSettings(true));
      }
    } catch (_) {
      // Seeds still block the common US ad and tracker domains.
    }
  }

  void _scheduleScrollSave(String url, int y) {
    _pendingScrollUrl = url;
    _pendingScrollY = y;
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(_scrollSaveDebounce, _flushPendingScrollSave);
  }

  void _flushPendingScrollSave() {
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = null;
    final url = _pendingScrollUrl;
    final y = _pendingScrollY;
    _pendingScrollUrl = null;
    _pendingScrollY = null;
    if (url == null || y == null) return;
    ref.read(browserScrollPositionsProvider.notifier).saveScrollY(url, y);
  }

  @override
  void dispose() {
    _flushPendingScrollSave();
    _urlCtrl.dispose();
    super.dispose();
  }

  String _normalizeInitialUrl(String? raw) {
    const fallback = 'https://example.com';
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return fallback;
    final candidate = trimmed.startsWith('https://')
        ? trimmed
        : trimmed.startsWith('http://')
        ? 'https://${trimmed.substring(7)}'
        : 'https://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || !_isAllowedNavigationUri(uri)) {
      return fallback;
    }
    return uri.toString();
  }

  bool _isAllowedNavigationUri(Uri uri) {
    try {
      _guard.validateRemoteUri(uri);
      return true;
    } on PluginSecurityException {
      return false;
    }
  }

  Future<void> _navigateToInput(String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return;
    final candidate = trimmed.startsWith('https://')
        ? trimmed
        : trimmed.startsWith('http://')
        ? 'https://${trimmed.substring(7)}'
        : (trimmed.contains('.') && !trimmed.contains(' ')
              ? 'https://$trimmed'
              : 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent(trimmed)}');
    final uri = Uri.tryParse(candidate);
    if (uri == null || !_isAllowedNavigationUri(uri)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Blocked unsafe or invalid URL.')),
      );
      return;
    }
    _flushPendingScrollSave();
    setState(() {
      _currentUrl = uri.toString();
      _urlCtrl.text = _currentUrl;
    });
    await _webViewController?.loadUrl(
      urlRequest: URLRequest(url: WebUri.uri(uri)),
    );
  }

  Future<void> _handleBackNavigation() async {
    if (_canGoBack && _webViewController != null) {
      await _webViewController!.goBack();
      return;
    }
    if (mounted) {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> _syncNavState() async {
    final ctrl = _webViewController;
    if (ctrl == null || !mounted) return;
    final back = await ctrl.canGoBack();
    final forward = await ctrl.canGoForward();
    if (!mounted) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
    });
  }

  Future<void> _toggleAdblock() async {
    final next = !ref.read(browserAdblockEnabledProvider);
    ref.read(browserAdblockEnabledProvider.notifier).state = next;
    final ctrl = _webViewController;
    if (ctrl != null) {
      await ctrl.setSettings(settings: _buildWebViewSettings(next));
      await ctrl.reload();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(next ? 'Adblocker enabled' : 'Adblocker paused')),
    );
  }

  InAppWebViewSettings _buildWebViewSettings(bool adblockEnabled) {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      cacheEnabled: true,
      supportZoom: true,
      allowsBackForwardNavigationGestures: true,
      useShouldInterceptRequest: true,
      useShouldOverrideUrlLoading: true,
      javaScriptCanOpenWindowsAutomatically: false,
      supportMultipleWindows: false,
      contentBlockers: adblockEnabled
          ? _adblocker.buildContentBlockers()
          : const <ContentBlocker>[],
    );
  }

  void _showHistoryAndBookmarksSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final bookmarks = sheetRef.watch(browserBookmarksProvider);
          final history = sheetRef.watch(browserHistoryProvider);
          return DefaultTabController(
            length: 2,
            child: SizedBox(
              height: 420,
              child: Column(
                children: [
                  const TabBar(
                    tabs: [
                      Tab(text: 'Bookmarks'),
                      Tab(text: 'History'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        bookmarks.isEmpty
                            ? const Center(child: Text('No browser bookmarks.'))
                            : ListView.builder(
                                itemCount: bookmarks.length,
                                itemBuilder: (_, i) {
                                  final url = bookmarks[i];
                                  return ListTile(
                                    leading: const Icon(
                                      OrbixaIcons.bookmarkFilled,
                                    ),
                                    title: Text(
                                      url,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(OrbixaIcons.delete),
                                      tooltip: 'Remove bookmark',
                                      onPressed: () {
                                        sheetRef
                                            .read(
                                              browserBookmarksProvider.notifier,
                                            )
                                            .remove(url);
                                      },
                                    ),
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      unawaited(_navigateToInput(url));
                                    },
                                  );
                                },
                              ),
                        history.isEmpty
                            ? const Center(child: Text('No browser history.'))
                            : ListView.builder(
                                itemCount: history.length,
                                itemBuilder: (_, i) {
                                  final entry = history[i];
                                  return ListTile(
                                    leading: const Icon(OrbixaIcons.history),
                                    title: Text(
                                      entry.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      entry.url,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      unawaited(_navigateToInput(entry.url));
                                    },
                                  );
                                },
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final adblockEnabled = ref.watch(browserAdblockEnabledProvider);
    final bookmarks = ref.watch(browserBookmarksProvider);
    final isBookmarked = bookmarks.contains(_currentUrl);
    final colors = Theme.of(context).colorScheme;
    final hasWebViewPlatform = InAppWebViewPlatform.instance != null;

    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _canGoBack) {
          unawaited(_webViewController?.goBack());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(OrbixaIcons.arrowBack),
            tooltip: _canGoBack ? 'Back' : 'Close Browser',
            onPressed: _handleBackNavigation,
          ),
          title: Text(
            _pageTitle.isEmpty ? 'Browser' : _pageTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: adblockEnabled
                  ? 'Adblocker On ($_blockedCount blocked)'
                  : 'Adblocker Off',
              icon: Badge(
                isLabelVisible: adblockEnabled && _blockedCount > 0,
                label: Text('$_blockedCount'),
                child: Icon(
                  adblockEnabled
                      ? OrbixaIcons.shieldFilled
                      : OrbixaIcons.shield,
                  color: adblockEnabled ? colors.primary : null,
                ),
              ),
              onPressed: _toggleAdblock,
            ),
            IconButton(
              tooltip: isBookmarked ? 'Remove Bookmark' : 'Bookmark Page',
              icon: Icon(
                isBookmarked
                    ? OrbixaIcons.bookmarkFilled
                    : OrbixaIcons.bookmark,
                color: isBookmarked ? colors.primary : null,
              ),
              onPressed: () {
                final notifier = ref.read(browserBookmarksProvider.notifier);
                if (isBookmarked) {
                  notifier.remove(_currentUrl);
                } else {
                  notifier.add(_currentUrl);
                }
              },
            ),
            PopupMenuButton<String>(
              tooltip: 'Browser Menu',
              onSelected: (value) async {
                switch (value) {
                  case 'forward':
                    await _webViewController?.goForward();
                  case 'reload':
                    await _webViewController?.reload();
                  case 'history':
                    _showHistoryAndBookmarksSheet();
                  case 'external':
                    await const PlatformBridge().openExternalUrl(_currentUrl);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'forward',
                  enabled: _canGoForward,
                  child: const Text('Forward'),
                ),
                const PopupMenuItem(value: 'reload', child: Text('Reload')),
                const PopupMenuItem(
                  value: 'history',
                  child: Text('Bookmarks & History'),
                ),
                const PopupMenuItem(
                  value: 'external',
                  child: Text('Open in System Browser'),
                ),
              ],
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(
              _progress > 0 && _progress < 1 ? 54 : 52,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      controller: _urlCtrl,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      style: Theme.of(context).textTheme.bodyMedium,
                      decoration: InputDecoration(
                        hintText: 'Enter URL or search...',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        prefixIcon: Icon(
                          _currentUrl.startsWith('https://')
                              ? OrbixaIcons.lock
                              : OrbixaIcons.globe,
                          size: 16,
                        ),
                      ),
                      onSubmitted: _navigateToInput,
                    ),
                  ),
                ),
                if (_progress > 0 && _progress < 1)
                  LinearProgressIndicator(value: _progress),
              ],
            ),
          ),
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) => _swipeBackDeltaX = 0,
          onHorizontalDragUpdate: (details) =>
              _swipeBackDeltaX += details.delta.dx,
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity > 280 || _swipeBackDeltaX > 64) {
              unawaited(_handleBackNavigation());
            }
            _swipeBackDeltaX = 0;
          },
          child: hasWebViewPlatform
              ? InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri.uri(Uri.parse(_currentUrl)),
                  ),
                  initialSettings: _buildWebViewSettings(adblockEnabled),
                  onWebViewCreated: (ctrl) {
                    _webViewController = ctrl;
                  },
                  onLoadStart: (ctrl, url) {
                    final next = url?.toString() ?? _currentUrl;
                    if (next != _currentUrl) {
                      _flushPendingScrollSave();
                    }
                    if (mounted) {
                      setState(() {
                        _currentUrl = next;
                        _urlCtrl.text = next;
                        _progress = 0.1;
                      });
                    }
                  },
                  onProgressChanged: (_, progress) {
                    if (mounted) {
                      setState(() => _progress = progress / 100.0);
                    }
                  },
                  onTitleChanged: (_, title) {
                    if (title != null && title.isNotEmpty) {
                      _pageTitle = title;
                    }
                  },
                  onLoadStop: (ctrl, url) async {
                    final finalUrl = url?.toString() ?? _currentUrl;
                    if (!mounted) return;
                    setState(() {
                      _currentUrl = finalUrl;
                      _urlCtrl.text = finalUrl;
                      _progress = 1.0;
                    });
                    ref.read(browserLastUrlProvider.notifier).state = finalUrl;
                    ref
                        .read(browserHistoryProvider.notifier)
                        .recordVisit(finalUrl, title: _pageTitle);
                    await _syncNavState();

                    if (_restoredScrollForUrl != finalUrl) {
                      _restoredScrollForUrl = finalUrl;
                      final savedY = ref
                          .read(browserScrollPositionsProvider.notifier)
                          .getScrollY(finalUrl);
                      if (savedY > 0) {
                        await ctrl.scrollTo(x: 0, y: savedY);
                      }
                    }
                  },
                  onScrollChanged: (_, _, y) {
                    _scheduleScrollSave(_currentUrl, y);
                  },
                  shouldOverrideUrlLoading: (_, navigationAction) async {
                    final uri = navigationAction.request.url;
                    if (uri == null || !_isAllowedNavigationUri(uri)) {
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (ref.read(browserAdblockEnabledProvider) &&
                        _adblocker.isBlockedUri(uri)) {
                      if (mounted) setState(() => _blockedCount++);
                      return NavigationActionPolicy.CANCEL;
                    }
                    return NavigationActionPolicy.ALLOW;
                  },
                  shouldInterceptRequest: (_, request) async {
                    if (!ref.read(browserAdblockEnabledProvider)) return null;
                    final uri = request.url;
                    if (_adblocker.isBlockedUri(uri)) {
                      if (mounted) setState(() => _blockedCount++);
                      return WebResourceResponse(
                        contentType: 'text/plain',
                        data: Uint8List(0),
                      );
                    }
                    return null;
                  },
                )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          adblockEnabled
                              ? OrbixaIcons.shieldFilled
                              : OrbixaIcons.globe,
                          size: 48,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _currentUrl,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          adblockEnabled
                              ? 'Internal Browser • Adblocker Active'
                              : 'Internal Browser • Adblocker Paused',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
