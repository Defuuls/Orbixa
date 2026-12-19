import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'us_blocklists.dart';

/// Built-in ad, tracker, and pop-under blocker for Orbixa's internal browser.
///
/// Matching uses the built-in US seeds plus any domains loaded from EasyList,
/// EasyPrivacy, Peter Lowe, AdGuard DNS, and Dan Pollock's hosts file.
class AdblockerEngine implements AdblockerLists {
  AdblockerEngine();

  final Map<String, Set<String>> _remoteLists = {};
  Set<String>? _blocked;

  /// Common CSS selectors for cosmetic ad hiding.
  static const String cosmeticCssSelector =
      '.adsbygoogle, ins.adsbygoogle, [id^="google_ads_"], '
      '[id^="div-gpt-ad"], [class*="ad-banner"], [class*="ad-container"], '
      '.sponsored-content, .ad-slot, iframe[src*="doubleclick.net"], '
      'iframe[src*="googlesyndication.com"]';

  /// How many extra downloaded domains are compiled into native content rules.
  /// The Dart request check still uses the full set.
  static const int maxExtraContentDomains = 2000;

  Set<String> get blockedDomains => _blocked ??= {
    ...UsBlocklistCatalog.seedDomains,
    for (final domains in _remoteLists.values) ...domains,
  };

  int get listCount => UsBlocklistCatalog.sources.length;

  @override
  void applyRemoteLists(Map<String, Set<String>> lists) {
    _remoteLists
      ..clear()
      ..addAll(lists);
    _blocked = null;
  }

  /// Returns `true` if [rawUrl] belongs to a blocked ad/tracker domain.
  bool isBlockedUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    return isBlockedUri(uri);
  }

  /// Returns `true` if [uri.host] or any of its parent domains is blocked.
  bool isBlockedUri(Uri uri) {
    final domains = blockedDomains;
    var host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    while (true) {
      if (domains.contains(host)) return true;
      final dotIndex = host.indexOf('.');
      if (dotIndex < 0 || dotIndex == host.length - 1) return false;
      host = host.substring(dotIndex + 1);
    }
  }

  /// Builds native [ContentBlocker] rules for iOS and Android.
  List<ContentBlocker> buildContentBlockers() {
    final blockers = <ContentBlocker>[
      for (final domain in UsBlocklistCatalog.seedDomains)
        _domainBlocker(domain),
      for (final filter in _extraContentFilters())
        ContentBlocker(
          trigger: ContentBlockerTrigger(urlFilter: filter),
          action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
        ),
      ContentBlocker(
        trigger: ContentBlockerTrigger(urlFilter: '.*'),
        action: ContentBlockerAction(
          type: ContentBlockerActionType.CSS_DISPLAY_NONE,
          selector: cosmeticCssSelector,
        ),
      ),
    ];
    return blockers;
  }

  List<String> _extraContentFilters() {
    final extras =
        blockedDomains.difference(UsBlocklistCatalog.seedDomains).toList()
          ..sort();
    final limited = extras.length > maxExtraContentDomains
        ? extras.sublist(0, maxExtraContentDomains)
        : extras;
    const chunkSize = 20;
    final filters = <String>[];
    for (var i = 0; i < limited.length; i += chunkSize) {
      final end = i + chunkSize > limited.length
          ? limited.length
          : i + chunkSize;
      final alternation = limited.sublist(i, end).map(RegExp.escape).join('|');
      filters.add('^https?://([a-z0-9-]+\\.)*($alternation)/');
    }
    return filters;
  }

  ContentBlocker _domainBlocker(String domain) {
    return ContentBlocker(
      trigger: ContentBlockerTrigger(
        urlFilter: '^https?://([a-z0-9-]+\\.)*${RegExp.escape(domain)}/',
      ),
      action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
    );
  }
}
