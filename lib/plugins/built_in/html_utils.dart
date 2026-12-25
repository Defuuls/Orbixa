/// Shared HTML comment sanitization and quote-link extraction for imageboard posts.
class PostHtmlUtils {
  static final RegExp _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _tagRegex = RegExp(r'<[^>]+>');
  static final RegExp _quoteRegex = RegExp(r'>>(\d+)');
  static final RegExp _entityRegex = RegExp(
    r'&(#(?:x[0-9A-Fa-f]+|[0-9]+)|[A-Za-z][A-Za-z0-9]+);',
  );

  /// Named entities that show up in board titles, descriptions, and posts.
  static const Map<String, String> _namedEntities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'iexcl': '¡',
    'cent': '¢',
    'pound': '£',
    'curren': '¤',
    'yen': '¥',
    'brvbar': '¦',
    'sect': '§',
    'uml': '¨',
    'copy': '©',
    'ordf': 'ª',
    'laquo': '«',
    'not': '¬',
    'shy': '\u00AD',
    'reg': '®',
    'macr': '¯',
    'deg': '°',
    'plusmn': '±',
    'sup2': '²',
    'sup3': '³',
    'acute': '´',
    'micro': 'µ',
    'para': '¶',
    'middot': '·',
    'cedil': '¸',
    'sup1': '¹',
    'ordm': 'º',
    'raquo': '»',
    'frac14': '¼',
    'frac12': '½',
    'frac34': '¾',
    'iquest': '¿',
    'Agrave': 'À',
    'Aacute': 'Á',
    'Acirc': 'Â',
    'Atilde': 'Ã',
    'Auml': 'Ä',
    'Aring': 'Å',
    'AElig': 'Æ',
    'Ccedil': 'Ç',
    'Egrave': 'È',
    'Eacute': 'É',
    'Ecirc': 'Ê',
    'Euml': 'Ë',
    'Igrave': 'Ì',
    'Iacute': 'Í',
    'Icirc': 'Î',
    'Iuml': 'Ï',
    'ETH': 'Ð',
    'Ntilde': 'Ñ',
    'Ograve': 'Ò',
    'Oacute': 'Ó',
    'Ocirc': 'Ô',
    'Otilde': 'Õ',
    'Ouml': 'Ö',
    'times': '×',
    'Oslash': 'Ø',
    'Ugrave': 'Ù',
    'Uacute': 'Ú',
    'Ucirc': 'Û',
    'Uuml': 'Ü',
    'Yacute': 'Ý',
    'THORN': 'Þ',
    'szlig': 'ß',
    'agrave': 'à',
    'aacute': 'á',
    'acirc': 'â',
    'atilde': 'ã',
    'auml': 'ä',
    'aring': 'å',
    'aelig': 'æ',
    'ccedil': 'ç',
    'egrave': 'è',
    'eacute': 'é',
    'ecirc': 'ê',
    'euml': 'ë',
    'igrave': 'ì',
    'iacute': 'í',
    'icirc': 'î',
    'iuml': 'ï',
    'eth': 'ð',
    'ntilde': 'ñ',
    'ograve': 'ò',
    'oacute': 'ó',
    'ocirc': 'ô',
    'otilde': 'õ',
    'ouml': 'ö',
    'divide': '÷',
    'oslash': 'ø',
    'ugrave': 'ù',
    'uacute': 'ú',
    'ucirc': 'û',
    'uuml': 'ü',
    'yacute': 'ý',
    'thorn': 'þ',
    'yuml': 'ÿ',
    'ndash': '–',
    'mdash': '—',
    'lsquo': '‘',
    'rsquo': '’',
    'ldquo': '“',
    'rdquo': '”',
    'bull': '•',
    'hellip': '…',
    'trade': '™',
    'euro': '€',
  };

  static String htmlToPlainText(String raw) {
    if (raw.isEmpty) return '';
    var text = raw.replaceAll(_brRegex, '\n');
    text = text.replaceAll(_tagRegex, '');
    return decodeHtmlEntities(text).trim();
  }

  /// Turns `&eacute;`, `&#233;`, and `&#xE9;` into the characters they name.
  static String decodeHtmlEntities(String raw) {
    if (raw.isEmpty || !raw.contains('&')) return raw;
    return raw.replaceAllMapped(_entityRegex, (match) {
      final body = match.group(1)!;
      if (body.startsWith('#')) {
        final hex = body.length > 1 && (body[1] == 'x' || body[1] == 'X');
        final code = int.tryParse(
          hex ? body.substring(2) : body.substring(1),
          radix: hex ? 16 : 10,
        );
        return _characterFor(code) ?? match.group(0)!;
      }
      return _namedEntities[body] ?? match.group(0)!;
    });
  }

  static String? _characterFor(int? code) {
    if (code == null || code <= 0 || code > 0x10FFFF) return null;
    if (code >= 0xD800 && code <= 0xDFFF) return null;
    return String.fromCharCode(code);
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
