# Changelog

All notable changes to **Orbixa** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Public versions are `major.minor` (`20.0`, `20.1`). Each major has one color shade, and a point release keeps that shade. The Android version code is `major * 100 + minor`. `pubspec.yaml` writes the same release as `major.minor.0+build`.

## [Unreleased]

### Changed
- **One design on every platform**: Android, Linux, and other wide windows now use the iPad reading layout: a centered column, starred-board tabs, a drawer menu, and a floating bottom bar. Android phones use the same floating bar, scrolling, and transitions as iPhone. Pinned reference media floats above the reading column on every screen size. The wide layout follows the light theme.
- **Wide thread reading**: Opening a thread in a wide window hides the catalog, so the posts fill the reading column. Back, a swipe, or the system back gesture returns to the catalog.
- **iPad Home**: iPad now uses a centered reading column, a top row of starred-board tabs, a leading menu, and a floating bottom bar. The side rail and Starred Boards column are gone. Opening a thread still slides the catalog away, and Back, a swipe, or the system back gesture still returns to the catalog.
- **Feed rows**: A thread in the feed leads with its subject, then the board and time. Portrait pictures and video stay tall in the column.
- **Media viewer**: Filmstrip thumbnails are larger on iPhone and iPad, the grid overview uses more columns on a wide screen, and the viewer decodes pictures to the screen size and prefetches two neighbors so a swipe lands on a ready frame. A video sits on a darkened blur of its own frame. When a thread has more than one video, a vertical swipe moves to the next or previous video.

### Fixed
- **Video seeking**: Seek, play, mute, and timestamps stay above the filmstrip and file actions while the viewer chrome is visible. The playback HUD no longer hides after a few seconds and leave those controls unreachable under the strip.

## [23.2] — Emerald Canopy (`#1F5E43`) - 2026-12-25

Point release. The shade stays Emerald Canopy.

### Fixed
- **Phone tab bar gap**: The catalog and other phone lists no longer leave a large empty band above the floating tab bar. The home-indicator inset was counted twice.
- **Opening animation**: The neon star now draws itself and opens on screen, and the opening lasts longer. A cold start used to stall on a blank frame, skip ahead, and then disappear.
- **Pull to refresh**: The star spins in the open gap while the feed reloads, and keeps turning for a full cycle even when the reload finishes immediately. On the catalog it sits below the new-threads pill, which had been covering it.

### Changed
- **TestFlight retries**: If the iOS release job fails or the `xcode-27` runner never picks it up, the release workflow restarts that job automatically, up to three attempts. TestFlight notes upload also retries the same way the IPA upload already did.

## [23.1] — Emerald Canopy (`#1F5E43`) - 2026-12-25

Point release. The shade stays Emerald Canopy.

### Added
- **Opening animation**: Light streaks past, the neon star draws itself, and then it opens like a window onto the app. It plays when Orbixa starts fresh, not when you switch back to it, and a tap skips it. When your device is set to reduce motion, you see the still mark for a moment instead. If it stutters on your device, pick the **Lighter** glow under Settings → About.
- **One-hand iPad layout**: The navigation rail and a bottom thumb dock can sit on the holding side, so Search, Refresh, Bookmark, Media only, and thread jumps stay in thumb reach. Playback settings choose the holding hand.
- **Apple Pencil Pro**: Hover previews follow roll and tilt. Squeeze, double-tap, and barrel roll drive a palette, media rotation, and Pencil haptics.

### Changed
- **Dark launch screen**: iPhone, iPad and Android open on the same dark color as the animation. Before, iPhone always flashed white first, and so did Android in the light theme.
- **Anonymous avatars**: A post with no poster ID shows the board name, such as `/g/`, in place of a person mark.
- **Reading**: The thread subject stays in the title. Anonymous and the full poster ID stay whole; on a narrow reply the age and post number move to the next line. Bookmark is back on the thread header. Media only shows its name while it is on. Reply actions stay together on the left. Continue names the post it opens.
- **Navigation**: Phone tabs show their names. The floating bar no longer covers the post being read. An active filter or layout marks the tune button. The download banner names the file being saved.
- **Lists and settings**: Board tabs show unread replies. The drawer opens Search with the keyboard up. Saved and History rows show the board. Clear History says how many threads it removes. The media library separates saved files from the cache size. Privacy is grouped into Safety, Storage, and Browser. Reduce Motion also stills the tab bar and the Continue jump.
- **Android phone layout**: Thread counts and tab names stay readable. Search sync and register, board stars, catalog refresh, thread bookmark and media-only, and the media cache button are a 48px touch target. Phone search stacks those source buttons under the site name so `4chan (Read-Only)` stays whole.
- **iPad split view**: Narrow panes keep the filter hint, the site name, and history titles readable. The split thread pane leaves the title to the column header.

### Fixed
- **Video seeking**: The playback timeline sits above the filmstrip and file actions, so a drag on the seek bar moves through the video.
- **Grid overview**: Choosing an item in the grid opens that item. The filename no longer changes while the previous picture stays on screen.
- **Phone and iPad chrome**: The catalog refresh pill no longer covers the first thread. Pinned video controls fit the small window. The thread minimap stays above the tab bar. Board titles show decoded text such as `Pokémon`. A finished download queue no longer offers Resume All and Pause All.
- **Stored file paths**: iOS can reopen the app in a new container path. Stored download and library paths are rewritten when the file moved with the app.

## [23.0] — Emerald Canopy (#1F5E43) - 2026-12-24

### Changed
- **New launcher icon**: A pink neon star with a violet orbit, on iPhone, iPad, Android and Linux. On Android 13 and later it also follows your wallpaper colors when themed icons are on.
- **New icons in the app**: Every icon is redrawn as one bent neon tube, with the breaks left in. The selected tab is pink, and glows in the dark theme.
- **New brand mark**: The header, the side rail and Settings show the star and orbit in pink and violet, in place of the compass.
- **Livelier pull-to-refresh**: Pulling down opens a clean header gap above the list while the star turns into place, then the orbit runs around it while refreshing and smoothly collapses when done. It stays still when your device is set to reduce motion.
- **Reader UI & stability fixes**: Full reply poster IDs on narrow phone widths, non-overlapping inline `Continue` pill under the thread header, wired `cacheRetentionDaysProvider` into the Storage Dashboard cleanup rule, and refreshed GitHub Pages with a neon hero SVG.

## [22.0] — Rosewood Ember (#8C3B4A) - 2026-12-24

### Changed
- **Reader UI overhaul**: Pure black (`#000000`) dark theme and pure white (`#FFFFFF`) light theme with `#1D9BF0` accent, 15 px body typography, full-width hairline dividers, and borderless 16 px rounded media.
- **Phone navigation & tab bar**: Floating translucent tab bar that collapses to Home and Search on scroll, X-style top bar with side drawer and scroll-to-top tap, and scrollable `All` + starred board tabs.
- **Catalog and thread**: Feed rows lead with a bold board name and compact age (`4m`, `3h`), multi-image collages with `+N` badges, inline `>>` quote links with tap/hover previews, reply-chain vertical connectors, full poster IDs colored by ID, and a spaced read-only action row (replies, media, bookmark, share).
- **Outline compass**: The phone header, the wide rail, Settings, and pull-to-refresh use the monochrome outline mark. The compact cut is the refresh glyph. The filled bitmap stays the app icon.
- **Media viewer & library**: Image-first black lightbox with swipe-down dismiss, thumbnail strip, bottom action bar, and quiet Grid/Wall Media library with long-press actions.
- **Wide shell**: The brand mark sits on the rail. Each column has its own header instead of a shared tool strip. Boards, catalog, and thread still sit side by side.
- **Quality of life**: Resume-last-post `Continue` pill, unread reply indicators, swipe-to-switch starred boards, search result hierarchy, History thumbnails, swipe-to-remove bookmarks with undo, reading text-size and spacing controls, and active download banner.

## [21.1] — Sapphire Nocturne (`#1C2E5E`) - 2026-12-24

Point release. The shade stays Sapphire Nocturne.

### Added
- **Undo for bookmarks**: Removing a bookmark offers **Undo** for a few seconds, and puts it back in its old place.

### Changed
- **Top of a thread**: One slim row has the post and media counts, the bookmark, **Media only** and the new replies button. Refresh, archive, download and the jumps to the top and bottom are in its **…** menu, and pulling down also refreshes. The title and the date of the first post no longer repeat. Your starred boards are in the side drawer and on Home, no longer above each thread.
- **Saved and Search**: Bookmarks, history and search results share one compact row with the board and the title. Bookmarks also show their picture. The reply count of a bookmark is gone, because it was the count from the day you saved it.
- **Home on phones**: The board tabs come first. The filter, layout and refresh buttons are behind one button beside them, and stay open while a filter is on.

### Fixed
- **Stealth Privacy Mode**: Every thumbnail is blurred now, also in threads, bookmarks, the media library and archives. Before, only feeds and the media wall were. Pictures you open full screen stay clear.
- **Blank screen after "new replies"**: The button now goes straight to the first new reply. Before, a long thread could flash an empty screen on the way, or stop before it got there. Jumps to a quoted post are fixed the same way.

## [21.0] — Sapphire Nocturne (`#1C2E5E`) - 2026-12-23

A redesign: new Home, Search, Saved and Media tabs, a new post row with avatars, a faster Home, and a new desktop layout. Settings are now in the side drawer.

### Added
- **Home, Search, Saved and Media tabs**: Home shows the newest threads of your starred boards, with a tab for each board. Search finds boards and saved posts. Saved holds bookmarked threads and reading history. Each tab stays where you left it. On a wide screen the tabs are the left menu.
- **Board picker**: Home asks you to pick boards when you haven't starred any.
- **Sorted search**: Results show the best matches first, with a **Latest** choice for the newest posts.
- **Share a thread or post**: A share button opens the system share sheet with the link, or copies it on Linux. It is hidden for sites whose thread addresses aren't known.
- **Theme that follows your device**: Pick Device under Settings → About to switch between dark and light when your device does.
- **Encrypted DNS (DoH)**: API, image, download, and video preflight lookups use DNS-over-HTTPS by default (Cloudflare, with Quad9 and Google as options). Resolver IPs are hardcoded; SSRF checks and DNS IP pinning still run on the answers. Settings can disable DoH or fall back to system DNS.
- **Sources hub**: Settings → Sources adds **Add Manual HTTPS Source** and **Sync from imageboards.net**, with the same CTAs when a plugin has no conforming sites yet.
- **dHash → filter bridge**: Media metadata and long-press expose **Copy dHash** and **Add filter rule** for perceptual-hash Filter Manager rules.
- **Discoverable image retry**: Failed `OrbixaCachedImage` loads always show a refresh badge and “Tap to retry” tooltip, even when a custom `errorWidget` is supplied. Thread attachment strips report “N thumbs failed” with Retry all.
- **Cellular thumbnail honesty**: When Thumbnails-Only on Cellular is serving a board thumb in the fullscreen viewer, a persistent “Thumbnail · Load full” chip upgrades the current item.
- **Real hover keyframe scrub**: On wide layouts, catalog/Reels video thumbs lazily seek with media_kit, capture a short JPEG strip, and scrub real frames on hover (cached in memory + disk). “Keyframe n/N” is shown only when frames exist.
- **What's New notes**: The update banner and Settings → About → What's New open the bundled `CHANGELOG.md` notes for the installed version (and Unreleased when present), instead of a vague Settings dead end.
- **Portable Vault file backup**: With Archives enabled, Vault export uses a desktop save dialog or the mobile share sheet, and import picks a JSON file — no clipboard-only path.
- **Live download progress**: Queue rows update `bytesReceived` during transfer (not only at start/end). Non-range hosts that discard a partial show **Restarting (no resume)**.
- **Pull-to-refresh compass**: Catalog and thread pull-to-refresh draw the Orbixa compass outline. The outline fills with the pull, glows while the refresh is in flight, and hides when the refresh ends.
- **In-app media routes**: Opening media from a thread, quote preview, archive, or the library uses `/thread/:sourceId/:boardId/:threadId/media/:attachmentId`. Catalog and thread panes stay mounted, and opening that path directly rebuilds the viewer from the cached thread.

### Changed
- **New post row**: Posts have an avatar and a row with replies, media, bookmark and share. In feeds the avatar is the board. In threads its colour follows the poster ID, and it is grey when the site gives none. Posts show their age, and holding it shows the full date.
- **Faster Home**: Home shows each starred board as soon as it answers, instead of waiting for the slowest. New threads wait behind the pill, which now also takes you to the top. Boards loaded in the last minute aren't asked again, and a thread you tap goes ahead of them.
- **Bookmarks**: Saved threads are called bookmarks everywhere, instead of favorites.
- **Bottom bar**: On iPhone, scrolling down leaves only Home and Search, so more of the page shows. Scrolling up brings every tab back. The Android bar still shrinks, now also on the first scroll from the top.
- **Desktop**: From 600 pixels wide the tabs are a side menu. Home, Search and Saved are one centred column between the menu and a panel with your starred boards. A thread opens beside the column instead of leaving an empty pane.
- **Font**: Text uses the Inter font on every device.
- **Side drawer**: Settings, the privacy switches and your starred boards are in the side drawer. The header shows an icon while a privacy switch is on.
- **Settings**: Favorites, history and the search over saved posts moved out of Settings, to the Saved and Search tabs. Settings are flat rows instead of cards.
- **Less memory on phones**: A page under another one is unloaded, and a thread in a hidden tab stops refreshing itself. Both come back where you left them.
- **Cache-first first paint**: Previously visited boards, catalogs, pages, and threads paint from SQLite immediately with the existing cache notice, then replace with the live payload. The pane stays filled while revalidating. A pruned 404 or security block still shows recovery actions instead of a silent stale thread. Offline Mode still reads cache only.
- **Settings destinations**: Settings is a hub with Privacy, Network, Sources, Playback, About, and gated Archives & Backup destinations. Hub search still surfaces matching controls across destinations; dual “Privacy” homes are one Privacy destination.
- **Archive settings gating**: Auto-archive, quota, filename template, and Portable Vault settings appear only when **Enable Archive Feature** is on.
- **Proxy honesty**: README troubleshooting points at Settings → Built-In HTTP/SOCKS5 Proxy; the in-app proxy switch explains that DNS pinning is skipped and the proxy is trusted.
- **Hover scrub honesty**: Until real frames are ready, the HUD stays a duration/position preview (or “Preview”) — never a fake “Keyframe n/10”. Touch drag scrub stays disabled on narrow layouts.
- **Slim first-run browser page**: Onboarding keeps a short optional Browser step (adblocker only). Start page presets and custom URL setup stay in Settings so archive-first users are not buried in browser chrome.
- **Library media parity**: Local library images use the same decode-budget and visible retry affordance as remote `OrbixaCachedImage`. Downloaded videos store a board-thumb sidecar poster for grid/wall previews.
- **macOS decode budgets**: Large Apple windows (≥ 1400×900) share the Debian desktop image-cache and decode caps instead of phone/pad limits.
- **Resume All**: Fans work through `maxConcurrentDownloads` instead of a serial 350 ms loop.
- **Download errors**: Failures use `describeOrbixaError` / `OrbixaError` copy instead of raw exception strings.
- **Pinned reference media**: Wide layouts use the locked side-pane; floating PiP remains on phone-width windows.
- **Debian / desktop chrome honesty**: Wide windows no longer claim the phone tab bar as the desktop UX; Save to Folder stays the desktop export path.
- **Media decode discipline**: The viewer paints a disk-cached thumbnail while the original downloads, placeholder and full decodes honor `DevicePerformance.maxDecodeEdge`, and catalog/thread tiles cancel unfinished image fetches when they leave the cache extent.

### Fixed
- **Buttons over thread text**: **Media only** and the new replies button are now in the thread's header, so they no longer cover posts.
- **Clock and battery in the light theme**: They are dark again instead of white on white.
- **Highlighted keywords in the light theme**: They can be read again instead of being pale gold on white.
- **Tab names**: A screen reader says each tab's name once.
- **"New threads" count**: Threads that only moved down because others came in above them are no longer counted.
- **Request limit behind a proxy**: The limit on requests per site now also applies when the built-in proxy is on.
- **iPhone header**: On iPhone and narrow Linux windows, the header no longer covers the top of each page. The source picker, board and catalog filters, refresh, and board tabs can be tapped again.
- **Slow long threads**: The database now has an index for looking up images. Redrawing a long thread stays much faster as more posts are saved.
- **"Seen in other threads"**: Opening a match now also switches to its source and board, even when that board isn't loaded yet.
- **Reading position**: Each thread keeps its own reading position. A thread opened for the first time starts at the top, even when the previous thread was scrolled down.
- **Videos that can't play**: A video that fails to open, or has no playable picture, now shows an error with **Retry**. Before, it kept loading forever.
- **Boards from other sites**: A starred board now loads from its own site. Before, a board tab could ask the site picked in the list of boards instead.
- **Narrowing a window**: A board or thread picked in the wide layout now stays open when the window becomes narrow. Before, the narrow layout went back to its last page.

## [20.5] — Prismatic Pearl (`#E6E2DC`) - 2026-12-21

Point release. The shade stays Prismatic Pearl.

### Fixed
- **Vault import key isolation**: Imported preference maps only restore `orbixa_*` keys, matching export filtering.
- **Blocklist fetch redirects**: Remote EasyList-style updates no longer follow HTTP redirects off the allowlisted hosts.
- **Browser/onboarding start URLs**: Initial and onboarding browser URLs are validated against the security guard before the first load; HTTP is upgraded to HTTPS.
- **Download DNS pinning**: Media downloads reuse the same DNS-pinned socket path as API requests when DNS resolution is enabled.
- **Alternate private IP literals**: Decimal, octal, hex, and abbreviated IPv4 host forms that map to loopback or private ranges are blocked.
- **User-Agent version**: HTTP clients identify as `Orbixa/20.5`.

## [20.4] — Prismatic Pearl (`#E6E2DC`) - 2026-12-20

Point release. The shade stays Prismatic Pearl.

### Added
- **Several sites in onboarding**: The first setup step is a checklist. Every site left checked stays available together. Unchecking one turns only that site off. One of the checked sites opens first.

### Fixed
- **Thumbnails keep their orientation**: Catalog and thread pictures decode on one edge, so a portrait clip is no longer stretched into the card. On iPad, a tall video sits in the center of a full-height card instead of a strip on the right. A failed resized decode retries once without that resize before the broken-image icon is shown.

## [20.3] — Prismatic Pearl (`#E6E2DC`) - 2026-12-20

Point release. The shade stays Prismatic Pearl.

### Added
- **Plugin and site switches**: Each installed adapter has a switch, and the sites that use it are listed under it. Each site has its own switch. Turning a plugin off disables that adapter. Turning a site off hides it from the source list and from onboarding. 420chan is included under Vichan, with the other sites that match each adapter.

## [20.2] — Prismatic Pearl (`#E6E2DC`) - 2026-12-20

Point release. The shade stays Prismatic Pearl.

### Added
- **Debian package**: Releases include an amd64 `.deb` for Debian and Ubuntu, built beside the Android APK and the iOS TestFlight upload. The APK and the `.deb` stay separate files. The window, colors, tab bar, lists, scrolling, and page changes match the iPhone and iPad. Android keeps its own bar and scroll. Images decode up to 5120 px. Frames render with Impeller on the GPU, on a separate thread from the window, and the session prefers a dedicated GPU when the machine has one. Video uses that GPU when it can decode the clip. Save to Folder copies one file into a folder you choose, and the viewer can also copy a file into the Downloads folder. In-app downloads stay in the app until you ask for that copy.
- **Subscribed boards on the thread**: The thread view has a row of chips for All Starred and each subscribed board.
- **Status-bar scroll to top**: On iPhone and iPad, tapping the status bar scrolls the catalog or the thread to the top.

### Changed
- **iPad chrome**: iPad uses the same breadcrumbs, bottom bar, catalog grid, and page drill-down as the phone. Archives, downloads, the thread, and settings use that page.

### Fixed
- **Thread and media stay together**: Scrolling an image or video walks the thread until that post is on screen.
- **Clear cache drops thumbnails**: Settings, the Media library, and the end of an ephemeral session delete the cached files and the decoded thumbnails still on screen.

## [20.1] — Prismatic Pearl (`#E6E2DC`) - 2026-12-19

Point release. The shade stays Prismatic Pearl.

### Added
- **Download control**: The media viewer uses white controls on its black bar. Still images have a labeled Download button beside the page count. Video controls include Download once the clip is ready.

### Changed
- **In-app downloads**: A download stays in the app. Choosing a device folder does not copy every file there. Save to Folder copies one item and leaves the in-app file in place.

## [20.0] — Prismatic Pearl (`#E6E2DC`) - 2026-12-19

### Changed
- **One palette on both platforms**: Light is sepia paper with orange accents. Dark is AMOLED black with the same orange. iOS and Android bars use those solid colors.
- **Phone chrome**: One breadcrumb row, a compact Browse / Media / Settings tab bar, and a More menu in the media viewer so the controls fit a narrow screen.
- **Reading defaults**: Boards, catalogs, and threads are shown without an NSFW switch or blur. Onboarding asks only for the choices a new session needs.
- **Dependencies**: `go_router` is 18.2.1. CI and release use `subosito/flutter-action` 2.24.0, and Pages uploads use `actions/upload-pages-artifact` 5.0.1.

### Added
- **US ad blocking**: The internal browser loads EasyList, EasyPrivacy, Peter Lowe, AdGuard DNS, and Dan Pollock.
- **Device budgets**: Apple phones and iPads keep a larger image cache and prefetch window. An iPad uses a 384 MB cache, 700 decoded images, and a 2560 px decode edge. Tensor and GrapheneOS phones use a smaller decode cap and request 120 Hz.
- **iPad reading**: The tablet browse row is resizable boards, catalog, and thread panes.
- **Splooge Mode**: In Settings → Playback, finishing a video moves the viewer to the next video.
- **Video containers**: Playback accepts MP4, MOV, WebM, MKV, AVI, WMV, MPEG, FLV, and the other containers the inspector recognizes, and waits until a real video track is present.

### Fixed
- **Downloads**: Simultaneous downloads stay within the configured cap. Files that share a name each get their own copy instead of deleting one shared temporary file.
- **Fast playback**: A clip that fails to decode does not cancel the next clip in a quick swipe.
- **Crashes**: Corrupt settings, missing boards, duplicate catalog rows, bad vault imports, and jumps off a disposed thread no longer take the app down.

## [19.0] — Garnet Shadow (`#631D2D`) - 2026-12-17

### Added
- **Adaptive Layout, Themes & Readability**: Added responsive master-detail two-pane layout on desktop/tablet, dense masonry grid vs. compact list catalog toggle, inline/popover backlink quote previews, and true OLED Black + Sepia Slate themes.
- **Media Viewing & Archival UX**: Added thread-wide lightbox with filmstrip & grid overview, Pinned Reference Media (draggable mobile PiP / locked desktop side-pane), hover/drag video thumbnail scrubbing, adaptive ambient backdrops, slide-up metadata inspector with copyable palette hex swatches, background thread archiving with progress pill, Storage Dashboard, rule-based auto-archiving, custom filename templates, LRU storage quotas, and JSON Vault export/import.
- **Discovery, Privacy & Filtering**: Added SQLite v4 64-bit dHash perceptual hashing (`PerceptualHashService`) for duplicate dimming and cross-thread `"Seen in X other threads"` linking, `ThreadMinimapRail`, cross-archive `MasonryWallPane`, Stealth & app-switcher privacy with optional PIN gate, Zero-Trace Ephemeral Mode, `FilterRulesScreen` (keyword/regex/filename/dHash), per-board NSFW blur overrides, nested quote-jump breadcrumbs, and `"New since last visit"` divider.
- **Curation, Resilience & Ergonomics**: Added Smart Aspect-Ratio Collections, `MediaDiffViewerScreen` (split slider + sync pan/zoom), `ContactSheetExporter` PNG moodboards, dead-thread archive fallback chain, download concurrency & built-in HTTP/SOCKS5 proxy settings, per-board layout profiles, custom desktop keybindings, catalog card swipe actions, one-time coach marks, and Settings search + `"Modified"` badges + per-section reset.

## [18.0] — Saffron Glow (`#E0A43B`) - 2026-12-14

The `18.0` tag is in git. GitHub Releases has no 18.0 assets because the Android job failed and publishing was skipped.

### Added
- **HTTP Coordinator & Resilient Networking**: Added `HttpCoordinator` with per-host concurrency caps, rate-limit backoff, circuit breaking, and `OrbixaError` typed error mapping across `AppHttpClient` and `BoardThreadService`.
- **SQLite WAL & Offline Cache Fallback**: Enabled SQLite WAL mode with offline cache fallback, `CacheStatusBanner`, and configurable cache retention & source scoping in `OrbixaDatabase`.
- **Point Releases & Accessibility**: Added point-release (`x.y`) support in `tool/release_metadata.dart` and `.github/workflows/release.yml`, plus semantics/accessibility improvements and expanded resilience, HTTP, database, and accessibility test suites.

## [17.0] — Midnight Teal (`#134F5C`) - 2026-12-14

### Added
- **Internal Browser Onboarding**: Added an **Internal Browser** setup page (`_BrowserSetupPage`) to `OnboardingScreen` for toggling the built-in ad & tracker blocker (`browserAdblockEnabledProvider`), choosing a default start page (`DuckDuckGo`, `Wikipedia`, `4chan`, `GitHub`, or custom HTTPS URL), and reviewing persistent browser memory & swipe-back gestures.
- **Keyword Highlighting**: Added `highlightedKeywordsProvider` (`SharedPreferences`-backed) with onboarding setup on **Privacy & Safety**, Settings management (`SettingsScreen`), and case-insensitive gold text highlighting across `LinkifiedText`, `ThreadPane`, and `CatalogPane`.

## [16.0] — Orchid Dusk (`#8A4E7D`) - 2026-12-14

The `16.0` tag is in git. GitHub Releases has no 16.0 assets because the Android job failed and publishing was skipped.

### Fixed
- **Image Caching & Format Inspection**: Switched `DiskMediaCache` keys to UTF-8, added atomic temp-file writes and re-entrant eviction, distinguished `ftypavif`/`ftypavis` and `heic` brands from MP4 in `MediaInspector`, added `file://` support and corrupt cache cleanup in `OrbixaCachedImage`, and added `gifv` support across `MediaInspector` and `VideoPlaybackRegistry`.
- **Video Player Lifecycle & Gestures**: Paused instead of tearing down `Player` when overlays or `AppLifecycleState.inactive` appear, saved positions under `oldWidget.attachment.attachmentId` on media changes, cleaned up `Player` and stream subscriptions on errors/retries, reset near-EOF positions, and absorbed bottom HUD horizontal drags so `Slider` scrubbing never triggers swipe-back.
- **Media Viewer, Thread Sync & Library**: Added `mounted` guards, local `file://` gallery export support, `InteractiveViewer(minScale: 1.0, panEnabled: _isZoomed)`, serialized `_jumpToPost` thread syncing, and SQLite `deleteMediaFile` + `markMediaFileExportedByPath` persistence.
- **Downloads & Native Gallery Exports**: Added active `CancelToken` abort on pause/cancel, SSRF-validated `HEAD` redirects, filename collision uniquification, updated `destinationPath` on SHA-256 deduplication, Android `Movies/Orbixa` + `IS_PENDING` video exports, and iOS stale bookmark refresh + `.addOnly` Photos permission requests.

## [15.0] — Twilight Slate (`#3F4A5C`) - 2026-12-14

### Fixed
- **Multi-Site Connectivity & IPv6 Fallback**: Updated `AppPluginHttpClient._connectPinned` to await `Socket.connect` with a 6-second timeout per resolved address so unreachable IPv6 addresses cleanly fall back to IPv4 on mobile networks.
- **Vichan & Directory Sync Compatibility**: Updated `VichanAdapter.probeSource` to accept `{"boards": [...]}` responses, filtered out archive-only entries without an `ImageboardAdapter` during `imageboards.net` sync, and added `ValueKey` + `Retry` state to `BoardsPane`.

## [14.0] — Burnished Copper (`#B5633A`) - 2026-12-14

### Added
- **Thread Persistence Memory**: Persisted `selectedBoardProvider`, `selectedThreadSummaryProvider`, and per-thread scroll offsets (`threadScrollPositionsProvider`) in `SharedPreferences` so reopened threads and app restarts resume at the exact scroll position where you stopped.
- **Media-to-Thread Position Sync**: Added `onAttachmentChanged` syncing between `MediaViewerScreen` and `ThreadPane` so scrolling vertically through media automatically tracks and scrolls the thread to the corresponding post.

## [13.0] — Jade Horizon (`#287A62`) - 2026-12-14

### Added
- **Universal Swipe-Back Navigation**: Added horizontal swipe-right back gestures across Phone navigation (`OrbixaShell`: `Thread -> Catalog -> Boards`, `Media`/`Settings -> Browse`) and `MediaViewerScreen` so users can navigate back without tapping the back arrow.

### Changed
- **Vertical Media Scrolling**: Switched `MediaViewerScreen` `PageView` to `Axis.vertical` for vertical scrolling through pictures and videos, and added `ArrowUp` / `ArrowDown` keyboard shortcuts.

## [12.0] — Velvet Carmine (`#7E1E3A`) - 2026-12-13

### Added
- **Per-Update Onboarding**: `OnboardingController` began tracking `orbixa_onboarding_completed_version` against the installed app version. Later releases replaced forced per-update onboarding with schema-gated first-run setup (`kOnboardingSchemaVersion`) plus a dismissible What's New banner for routine updates.
- **Archive Feature Switch**: Added `archivesEnabledProvider` (off by default, persisted in `SharedPreferences`) and an **Enable Archive Feature** toggle in `SettingsScreen`.

### Changed
- **Toolbar & Navigation Cleanup**: Hidden the **Archives** tab from the Phone Media segmented bar and Tablet `NavigationRail`, and hidden **Preserve Thread** (`Icons.archive_outlined`) from `ThreadPane` when the Archive feature is disabled.

## [11.0] — Cobalt Eclipse (`#223B7A`) - 2026-12-13

### Added
- Native **Download Location Selector** for both Android (`ACTION_OPEN_DOCUMENT_TREE` SAF picker with persistable URI permissions) and iOS (`UIDocumentPickerViewController` folder picker with security-scoped `UserDefaults` bookmarks).
- Persisted `downloadLocationProvider` in `SharedPreferences` with automatic export of completed downloads via `DownloadService` (`onFileCompleted`), plus **Download Location** controls (`Choose` / `Change` and `Reset to Default`) in `SettingsScreen` and `DownloadsScreen`.
- New **Icon & Controls Guide** page in `OnboardingScreen` documenting navigation, board/catalog, thread/post, and media/storage toolbar icons across the app.

## [10.0] — Starlight Silver (`#C9CED6`) - 2026-12-13

### Added
- 2-tier iPad/tablet breakpoints (`600–1099px` 2-pane adaptive `NavigationRail` and `>= 1100px` 3-pane workspace) with persisted panel widths/collapse states and unified Phone/Tablet rotation state.
- Magic Keyboard shortcuts (`Cmd+1..5`, `Cmd+R` in `OrbixaShell`; `ArrowLeft`/`ArrowRight`/`Escape` in `MediaViewerScreen`; `Space`/`M`/`L` in `OrbixaVideoPlayer`) and `file://` local media playback in `MediaViewerScreen` from `MediaLibraryPane`.
- Phone `AppBar` Back navigation & contextual board/thread indicator, plus `SafeArea` horizontal/bottom inset protection across Phone and Tablet layouts.

### Changed
- Unified global `MaterialTapTargetSize.padded` (`48×48dp` minimum touch targets) across `OrbixaTheme`, `_ResizeDivider`, `_QuotePill`, `_SourceHealthIndicator`, `OrbixaVideoPlayer`, `OrbixaCachedImage`, and `MediaLibraryPane`, and aligned `ArchivesScreen` & `DownloadsScreen` split-view thresholds to `>= 480px`.
- Improved small-phone (`320×568`) and landscape (`844×390`, `667×375`) responsiveness: scrollable `AlertDialog`s and `OrbixaStatusView`, stacked compact card actions on `< 380px`, `Wrap` bulk download controls, and non-overlapping `MediaViewerScreen` video HUD/AppBar title.

## [9.0] — Gilded Umber (`#7A542E`) - 2026-12-13

### Added
- Tablet GUI overhaul in `OrbixaShell`: `NavigationRail` navigation, contextual AppBar breadcrumbs, collapsible Catalog panel (`Ctrl+\` / `Cmd+\`), double-tap divider reset, 2-column `CatalogPane` grid on wide panes, `ThreadPane` Jump to Top/Bottom + `820px` reading width, and master-detail split views in `ArchivesScreen` and `DownloadsScreen`.
- Persisted UI preferences via `SharedPreferences` (`selectedSourceProvider`, `showNsfwBoardsProvider`, `mutedKeywordsProvider`, `hiddenThreadIdsProvider`, `catalogCardStyleProvider`) and `GoRouter` deep-link routes (`/board/:sourceId/:boardId`, `/thread/:sourceId/:boardId/:threadId`).
- `BoardsPane` `SourceHealthState` indicator, `CatalogPane` per-thread hiding + restore chip, and `ThreadPane` 45s auto-refresh with `"N new replies"` jump pill and per-post quick-mute menu.
- Adjacent image prefetching in `MediaViewerScreen` and binary `AppPluginHttpClient.getBytes` unifying `OrbixaCachedImage` onto DNS-pinned `SecureSocket.secure` transport.

### Changed
- `DiscoveryService.registerManualSource` now rejects incompatible URLs instead of falling back to `FourChanAdapter`.
- Synced Wiki documentation (`docs/wiki/`) with 8.0/9.0 architecture, UI, and media updates.

## [8.0] — Amethyst Dusk (`#5C3478`) - 2026-12-13

### Added
- Full `OrbixaVideoPlayer` auto-hiding HUD (play/pause, seekbar with duration, mute, loop, playback speed) and tap-to-load when `autoPlay` is off.
- Immersive `MediaViewerScreen` chrome toggle, double-tap zoom, scale-aware swipe locking, and Gallery export action.
- `ThreadPane` rich `>greentext` and clickable `>>postId` jump-to-post links, post timestamps/tripcodes/subjects, compact quote pills, and attachment metadata badges.
- Reactive `mediaFilesProvider` in `MediaLibraryPane`, unified `Local Media` tab and bulk queue controls in `DownloadsScreen`, and snapshot search/delete/attachment previews in `ArchivesScreen`.
- Shared `OrbixaStatusView` for consistent empty/error/retry states, plus board search, starred pinning, and `Show NSFW Boards` filtering in `BoardsPane` and `SettingsScreen`.

### Changed
- Completed `OrbixaTheme` component themes, preserved tablet 3-panel state via `IndexedStack`, widened `_ResizeDivider` drag handles, removed duplicate onboarding CTAs, and made Settings FTS5 search hits and history items tappable.

### Fixed
- Fixed full-height catalog card images (`_FullHeightThreadCard`) using `thumbnailUrl` for video/non-image attachments, `fallbackUrl` recovery, and `LayoutBuilder`-bounded decode sizes in `OrbixaCachedImage`.

## [7.0] — Abyssal Cerulean (`#164B73`) - 2026-12-13

### Added
- Unified `CatalogPane` aggregation across all starred/favorited boards (`starredBoardsProvider`, `starredCatalogProvider`) with `All Starred` and per-board filter chips, plus cross-source `activeThreadProvider` resolution.

### Changed
- Removed spoiler and NSFW thumbnail masking across `ThreadPane`, `SettingsScreen`, and `OnboardingScreen` so all media thumbnails display uncensored.

## [6.0] — Solaris Ochre (`#C88A2E`) - 2026-12-13

### Added
- First-launch `OnboardingScreen` with guided 3-step setup, skip support, and persisted completion state in `OrbixaDatabase`.
- Toggleable full-height image card view (`CatalogCardStyle.fullHeightMedia` / `_FullHeightThreadCard`) in `CatalogPane` alongside the compact row view.

### Changed
- Streamlined Phone navigation to 3 tabs (`Browse`, `Media`, `Settings`) by removing the Reels tab.
- Updated GitHub Pages and Wiki documentation to reflect onboarding, full-height catalog cards, and `DiskMediaCache` optimizations.

### Performance
- Added exact byte-usage tracking in `DiskMediaCache` for faster bounded LRU eviction without full directory scans, and optimized `OrbixaCachedImage` and `OrbixaVideoPlayer` lifecycles.

## [5.0] — Astral Viridian (`#1E6B5C`) - 2026-12-13

### Fixed
- Upgraded DNS-pinned `https://` sockets in `AppPluginHttpClient` with `SecureSocket.secure` and multi-IP fallback so board, catalog, thread, and media requests succeed on both Android and iOS.
- Added `Orbixa/4.0` `User-Agent` headers to `OrbixaCachedImage` and `OrbixaVideoPlayer` media requests, and properly closed per-hop `Dio` clients in `AppPluginHttpClient`.
- Fixed `tool/upload_testflight_notes.py` App Store Connect `betaBuildLocalizations` query by removing the unsupported `filter[locale]` query parameter so TestFlight "What to Test" notes sync cleanly.

### Added
- Static GitHub Pages site (`docs/`) and multi-page technical Wiki (`docs/wiki/`) deployed via `.github/workflows/pages.yml`.

## [4.0] — Crimson Nebula (`#9E2A4B`) - 2026-12-12

### Added
- `media_kit` (`libmpv`) video playback for WebM (VP8/VP9/AV1), MP4, MKV, and HLS on both iOS and Android, with serialized lifecycle and adjacent Reels pre-buffering.
- `ITSAppUsesNonExemptEncryption = false` in iOS `Info.plist` for TestFlight export compliance, and `xcode-27` runner support for iOS 27 SDK (`ITMS-90725`).
- Mandatory `CHANGELOG.md` release notes validation and automatic publishing to both GitHub Releases and TestFlight ("What to Test").
- `WRITE_EXTERNAL_STORAGE` (`maxSdkVersion="28"`) for Android 9 and below gallery export, and iOS `PHAssetChangeRequest.creationRequestForAssetFromVideo` support.

### Changed
- Consolidated Phone bottom navigation to 4 tabs (`Browse`, `Reels`, `Media` [Library/Archives/Downloads], `Settings`) and removed the NSFW board gate so all boards display by default.
- Updated `VichanAdapter` for 8kun integer `sfw` values, `FutabaAdapter` for single-quoted HTML attributes, and removed broken `lainchan`.
- Removed Incognito mode completely; `clearHistoryAndSearch()` now purges `posts` and runs `VACUUM`.

### Security
- Pinned validated DNS IPs in `AppPluginHttpClient`, enforced per-hop `enforceDomainAccess`, switched `DownloadService` and `OrbixaCachedImage` to streaming with incremental byte caps, added SVG/XML/BOM rejection in `MediaInspector`, hardened IPv6/multicast checks in `PluginSecurityGuard`, and pinned GitHub Actions to commit SHAs with least-privilege permissions.

## [3.0] — Nebula Indigo (`#3B2D7A`) - 2026-12-12

### Added
- Built-in directory entries for **8kun**, **Endchan**, **Kohlchan**, **2chan / Futaba**, and **BBW-chan**, plus wrapped Lynxchan JSON support.
- One-tap **Sync from `imageboards.net`** directory import in `BoardsPane`.
- Board subscribe/unsubscribe (`FavoriteKind.board`) with pinned ordering, thread favorite toggle in `CatalogPane` / `ThreadPane` / `Reels`, and clickable Favorites navigation from `SettingsScreen`.
- Dedicated full-bleed **Reels** tab in the streamlined 5-tab phone navigation bar (`Browse`, `Reels`, `Media`, `Saved`, `Settings`).

### Changed
- Android `PopScope` back-navigation steps `Thread → Catalog → Boards` before exiting; switching boards clears catalog filter and page state.
- Release workflow publishes only the signed Android APK to GitHub Releases while keeping iOS builds on TestFlight.

### Security
- Device-only iOS Keychain accessibility (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), Android IPv6/CGNAT native URI filtering, per-hop redirect SSRF validation in `OrbixaVideoPlayer`, 50 MB cached image cap, and `RAW_VER` env isolation in `release.yml`.

## [2.0] — Celestial Amber (`#F2C57C`) - 2026-12-12

### Added
- Signed iOS builds in the release workflow (manual `.p12` + App Store profile, or App Store Connect API cloud signing) with automatic TestFlight upload.

### Changed
- Releases are now major-only (`2.0`, `3.0`, …); point releases are no longer produced.
- The release workflow verifies the Android keystore up front and refuses to publish a debug-signed APK.

### Fixed
- Android release APK was never published: the keystore secret was corrupt, so the 1.01 build failed at signing. The upload keystore has been regenerated.

## [1.01] — Obsidian Plum (`#1A102B`) - 2026-12-12

### Added
- Production Android release signing via GitHub Actions keystore secrets and ProGuard minification.
- Support for `.01` point releases alongside `1.0`–`99.0` color-shade codenames.

## [1.0] — Obsidian Plum (`#1A102B`) - 2026-12-12

### Added
- Universal read-only data models (`packages/imageboard_models`) and plugin API (`packages/imageboard_plugin_api`).
- SQLite + FTS5 persistence (`packages/imageboard_database`), media inspector & bounded LRU disk cache (`packages/imageboard_media`), and plugin compatibility suite (`packages/imageboard_testing`).
- Built-in adapters for 4chan, Vichan/Tinyboard, Lynxchan, Futaba, Textboards, FoolFuuka archives, and declarative `ConfigDrivenAdapter`.
- Responsive Phone (7-tab) and Tablet (resizable 3-panel) UI with `ThreadReelsScreen` vertical reels browsing, `MediaViewerScreen`, `OrbixaVideoPlayer`, persistent `DownloadService`, and `ArchiveService`.
- Security & privacy hardening: `SECURITY.md`, `PRIVACY.md`, DNS-rebinding & executable payload protection, Android Keystore AES-256-GCM credential encryption, iOS backup exclusion, Incognito mode, and spoiler/NSFW masking.
