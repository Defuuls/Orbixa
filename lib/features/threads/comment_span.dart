import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/theme.dart';
import '../../app/widgets/linkified_text.dart';

/// Draws a comment with green quoted lines, links and tappable `>>123` quotes.
TextSpan buildCommentSpan(
  BuildContext context,
  String text,
  Map<String, Post> postById,
  void Function(Post target) onQuoteTap, {
  List<String> highlightKeywords = const <String>[],
  bool isOp = false,
}) {
  final baseStyle =
      (isOp
              ? Theme.of(context).textTheme.bodyLarge
              : Theme.of(context).textTheme.bodyMedium)
          ?.copyWith(height: 1.35);
  final quoteColor = Theme.of(context).colorScheme.primary;
  final greentextStyle = TextStyle(
    color: OrbixaThemeColors.of(context).greentext,
    height: 1.35,
  );
  final quoteRegex = RegExp(r'>>(\d+)');

  final lines = text.split('\n');
  final spans = <InlineSpan>[];

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    final isGreentext = trimmed.startsWith('>') && !trimmed.startsWith('>>');
    final lineStyle = isGreentext ? greentextStyle : null;

    var cursor = 0;
    for (final match in quoteRegex.allMatches(line)) {
      if (match.start > cursor) {
        spans.addAll(
          buildLinkifiedSpans(
            line.substring(cursor, match.start),
            baseStyle: lineStyle,
            linkColor: quoteColor,
            highlightKeywords: highlightKeywords,
            onLinkTap: (url) => unawaited(openOrbixaHyperlink(context, url)),
          ),
        );
      }
      final targetId = match.group(1)!;
      final target = postById[targetId];
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            color: quoteColor,
            fontWeight: FontWeight.w500,
            decoration: target != null ? TextDecoration.underline : null,
          ),
          recognizer: target != null
              ? (TapGestureRecognizer()..onTap = () => onQuoteTap(target))
              : null,
        ),
      );
      cursor = match.end;
    }

    if (cursor < line.length) {
      spans.addAll(
        buildLinkifiedSpans(
          line.substring(cursor),
          baseStyle: lineStyle,
          linkColor: quoteColor,
          highlightKeywords: highlightKeywords,
          onLinkTap: (url) => unawaited(openOrbixaHyperlink(context, url)),
        ),
      );
    }
    if (i < lines.length - 1) {
      spans.add(const TextSpan(text: '\n'));
    }
  }

  return TextSpan(style: baseStyle, children: spans);
}
