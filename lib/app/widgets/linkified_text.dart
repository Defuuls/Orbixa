import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/browser/orbixa_browser_screen.dart';
import '../../platform/platform_bridge.dart';

/// Matches HTTP/HTTPS URLs in plain text.
final RegExp orbixaUrlRegex = RegExp(
  r'https?://[^\s<>"{}|\\^\[\]`]+',
  caseSensitive: false,
);

/// Opens [url] in Orbixa's internal adblocking browser ([OrbixaBrowserScreen]),
/// or falls back to [PlatformBridge.openExternalUrl] / clipboard when no
/// [Navigator] is available.
Future<void> openOrbixaHyperlink(
  BuildContext context,
  String url, {
  PlatformBridge bridge = const PlatformBridge(),
  bool useInternalBrowser = true,
}) async {
  final nav = useInternalBrowser ? Navigator.maybeOf(context) : null;
  if (nav != null) {
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => OrbixaBrowserScreen(initialUrl: url),
      ),
    );
    return;
  }
  final opened = await bridge.openExternalUrl(url);
  if (opened || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: url));
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('Copied link to clipboard: $url')));
}

/// Trims trailing punctuation that is commonly adjacent to URLs in prose
/// while preserving balanced parentheses inside Wikipedia-style URLs.
({String url, String trailing}) splitTrailingUrlPunctuation(String raw) {
  var end = raw.length;
  while (end > 0) {
    final ch = raw[end - 1];
    if (ch == '.' ||
        ch == ',' ||
        ch == ';' ||
        ch == ':' ||
        ch == '!' ||
        ch == '?') {
      end--;
      continue;
    }
    if (ch == ')' || ch == ']') {
      final open = ch == ')' ? '(' : '[';
      final prefix = raw.substring(0, end);
      final openCount = open.allMatches(prefix).length;
      final closeCount = ch.allMatches(prefix).length;
      if (closeCount > openCount) {
        end--;
        continue;
      }
    }
    break;
  }
  return (url: raw.substring(0, end), trailing: raw.substring(end));
}

/// Splits [text] into plain and clickable hyperlink [TextSpan]s for any
/// detected `http://` or `https://` URLs.
List<InlineSpan> buildLinkifiedSpans(
  String text, {
  TextStyle? baseStyle,
  required Color linkColor,
  required void Function(String url) onLinkTap,
}) {
  if (text.isEmpty) return const <InlineSpan>[];

  final spans = <InlineSpan>[];
  var cursor = 0;
  final linkStyle = (baseStyle ?? const TextStyle()).copyWith(
    color: linkColor,
    decoration: TextDecoration.underline,
    decorationColor: linkColor,
    fontWeight: FontWeight.w500,
  );

  for (final match in orbixaUrlRegex.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, match.start), style: baseStyle),
      );
    }
    final raw = match.group(0)!;
    final split = splitTrailingUrlPunctuation(raw);
    if (split.url.isNotEmpty) {
      spans.add(
        TextSpan(
          text: split.url,
          style: linkStyle,
          recognizer: TapGestureRecognizer()
            ..onTap = () => onLinkTap(split.url),
        ),
      );
    }
    if (split.trailing.isNotEmpty) {
      spans.add(TextSpan(text: split.trailing, style: baseStyle));
    }
    cursor = match.end;
  }

  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
  }
  return spans;
}

/// Renders plain text with any detected HTTP/HTTPS URLs automatically
/// turned into clickable hyperlinks.
class LinkifiedText extends StatelessWidget {
  const LinkifiedText(
    this.text, {
    super.key,
    this.style,
    this.selectable = false,
    this.maxLines,
    this.overflow,
    this.onLinkTap,
  });

  final String text;
  final TextStyle? style;
  final bool selectable;
  final int? maxLines;
  final TextOverflow? overflow;
  final void Function(String url)? onLinkTap;

  @override
  Widget build(BuildContext context) {
    final linkColor = Theme.of(context).colorScheme.primary;
    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    final span = TextSpan(
      style: effectiveStyle,
      children: buildLinkifiedSpans(
        text,
        baseStyle: effectiveStyle,
        linkColor: linkColor,
        onLinkTap: (url) {
          if (onLinkTap != null) {
            onLinkTap!(url);
          } else {
            unawaited(openOrbixaHyperlink(context, url));
          }
        },
      ),
    );

    if (selectable) {
      return SelectableText.rich(span, maxLines: maxLines);
    }
    return Text.rich(span, maxLines: maxLines, overflow: overflow);
  }
}
