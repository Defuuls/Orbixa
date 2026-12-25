import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/plugins/built_in/html_utils.dart';

void main() {
  test('htmlToPlainText decodes named and numeric entities', () {
    expect(
      PostHtmlUtils.htmlToPlainText(
        '"/vp/ - Pok&eacute;mon" is 4chan&#39;s imageboard.',
      ),
      '"/vp/ - Pokémon" is 4chan\'s imageboard.',
    );
    expect(PostHtmlUtils.htmlToPlainText('Hello &gt;world'), 'Hello >world');
    expect(PostHtmlUtils.decodeHtmlEntities('&#xE9;'), 'é');
    expect(PostHtmlUtils.decodeHtmlEntities('&amp;eacute;'), '&eacute;');
  });
}
