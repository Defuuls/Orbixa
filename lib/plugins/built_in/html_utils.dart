/// Shared HTML comment sanitization and quote-link extraction for imageboard posts.
class PostHtmlUtils {
  static final RegExp _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _tagRegex = RegExp(r'<[^>]+>');
  static final RegExp _quoteRegex = RegExp(r'>>(\d+)');

  static String htmlToPlainText(String raw) {
    if (raw.isEmpty) return '';
    var text = raw.replaceAll(_brRegex, '\n');
    text = text.replaceAll(_tagRegex, '');
    return text
        .replaceAll('&gt;', '>')
        .replaceAll('&lt;', '<')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&nbsp;', ' ')
        .trim();
  }

  static List<String> extractReplyIds(String plainText) {
    final ids = <String>{};
    for (final match in _quoteRegex.allMatches(plainText)) {
      final id = match.group(1);
      if (id != null && id.isNotEmpty) {
        ids.add(id);
      }
    }
    return ids.toList();
  }
}
