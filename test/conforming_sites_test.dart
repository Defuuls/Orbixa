import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/features/discovery/discovery_service.dart';

void main() {
  test('each adapter dropdown lists the sites that use it', () {
    final vichan = DiscoveryService.conformingSources(
      pluginId: 'builtin.vichan',
      registered: DiscoveryService.builtInDirectory,
    );
    expect(
      vichan.map((s) => s.name),
      containsAll(['420chan', '8kun (Vichan)']),
    );

    final lynxchan = DiscoveryService.conformingSources(
      pluginId: 'builtin.lynxchan',
      registered: const [],
    );
    expect(
      lynxchan.map((s) => s.name),
      containsAll([
        'Endchan (Lynxchan)',
        'Kohlchan (Lynxchan)',
        'BBW-chan (Lynxchan)',
      ]),
    );

    final archives = DiscoveryService.conformingSources(
      pluginId: 'builtin.foolfuuka',
      registered: const [],
    );
    expect(
      archives.map((s) => s.baseUrl),
      containsAll([
        'https://desuarchive.org',
        'https://archived.moe',
        'https://fireden.net',
      ]),
    );
  });
}
