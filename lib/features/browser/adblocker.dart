import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Built-in ad, tracker, and pop-under blocker for Orbixa's internal browser.
class AdblockerEngine {
  const AdblockerEngine();

  /// Curated set of ad networks, trackers, analytics beacons, and pop-under hosts.
  static const Set<String> blockedDomains = <String>{
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.com',
    'google-analytics.com',
    'googletagmanager.com',
    'googletagservices.com',
    'adnxs.com',
    'adsrvr.org',
    'criteo.com',
    'criteo.net',
    'outbrain.com',
    'taboola.com',
    'pubmatic.com',
    'rubiconproject.com',
    'openx.net',
    'casalemedia.com',
    'advertising.com',
    'moatads.com',
    'scorecardresearch.com',
    'quantserve.com',
    'amazon-adsystem.com',
    'connect.facebook.net',
    'analytics.twitter.com',
    'ads-twitter.com',
    'hotjar.com',
    'mixpanel.com',
    'segment.io',
    'segment.com',
    'amplitude.com',
    'popads.net',
    'popcash.net',
    'propellerads.com',
    'juicyads.com',
    'exoclick.com',
    'trafficjunky.com',
    'trafficstars.com',
    'adsterra.com',
    'a-ads.com',
    'coinhive.com',
    'coin-hive.com',
    'mediavine.com',
    'adthrive.com',
    'revcontent.com',
    'mgid.com',
    'zemanta.com',
    'bidswitch.net',
    'sharethrough.com',
    'triplelift.com',
    'indexexchange.com',
    'smartadserver.com',
    'adform.net',
    'yieldmo.com',
    'gumgum.com',
    'teads.tv',
    'spotxchange.com',
    '33across.com',
    'sonobi.com',
    'sovrn.com',
    'lijit.com',
    'rhythmone.com',
    'unityads.unity3d.com',
    'applovin.com',
    'vungle.com',
    'ironsrc.com',
    'chartboost.com',
    'inmobi.com',
    'tapjoy.com',
    'adjust.com',
    'appsflyer.com',
    'branch.io',
    'kochava.com',
    'omtrdc.net',
    '2o7.net',
    'demdex.net',
    'krxd.net',
    'bluekai.com',
    'rlcdn.com',
    'agkn.com',
    'exelator.com',
    'eyeota.net',
    'lotame.com',
    'addthis.com',
    'sharethis.com',
    'disqusads.com',
    'adroll.com',
    'adsafeprotected.com',
    'doubleverify.com',
    'iasds01.com',
  };

  /// Common CSS selectors for cosmetic ad hiding.
  static const String cosmeticCssSelector =
      '.adsbygoogle, ins.adsbygoogle, [id^="google_ads_"], '
      '[id^="div-gpt-ad"], [class*="ad-banner"], [class*="ad-container"], '
      '.sponsored-content, .ad-slot, iframe[src*="doubleclick.net"], '
      'iframe[src*="googlesyndication.com"]';

  /// Returns `true` if [rawUrl] belongs to a blocked ad/tracker domain.
  bool isBlockedUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    return isBlockedUri(uri);
  }

  /// Returns `true` if [uri.host] or any of its parent domains is in [blockedDomains].
  bool isBlockedUri(Uri uri) {
    var host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    while (true) {
      if (blockedDomains.contains(host)) return true;
      final dotIndex = host.indexOf('.');
      if (dotIndex < 0 || dotIndex == host.length - 1) return false;
      host = host.substring(dotIndex + 1);
    }
  }

  /// Builds native [ContentBlocker] rules for iOS (`WKContentRuleList`) and Android.
  List<ContentBlocker> buildContentBlockers() {
    final blockers = <ContentBlocker>[
      for (final domain in blockedDomains)
        ContentBlocker(
          trigger: ContentBlockerTrigger(
            urlFilter: '^https?://([a-z0-9-]+\\.)*${RegExp.escape(domain)}/',
          ),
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
}
