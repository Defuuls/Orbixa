import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/core/networking/encrypted_dns.dart';

void main() {
  group('EncryptedDnsResolver', () {
    test('returns IP literals without querying DoH', () async {
      var dohCalls = 0;
      final resolver = EncryptedDnsResolver(
        enabled: true,
        dohFetch: (provider, host, type) async {
          dohCalls++;
          return '{"Status":0,"Answer":[]}';
        },
      );

      final addrs = await resolver.lookup('1.2.3.4');
      expect(addrs, hasLength(1));
      expect(addrs.first.address, '1.2.3.4');
      expect(dohCalls, 0);
    });

    test('parses DoH A and AAAA answers and caches them', () async {
      var fetches = 0;
      final resolver = EncryptedDnsResolver(
        enabled: true,
        fallbackToSystem: false,
        provider: EncryptedDnsProvider.cloudflare,
        clock: () => DateTime.utc(2026, 12, 21, 12),
        dohFetch: (provider, host, type) async {
          fetches++;
          expect(provider, EncryptedDnsProvider.cloudflare);
          expect(host, 'cdn.example.org');
          if (type == 1) {
            return '''
{"Status":0,"Answer":[{"name":"cdn.example.org.","type":1,"TTL":120,"data":"93.184.216.34"}]}
''';
          }
          return '''
{"Status":0,"Answer":[{"name":"cdn.example.org.","type":28,"TTL":90,"data":"2606:2800:220:1:248:1893:25c8:1946"}]}
''';
        },
      );

      final first = await resolver.lookup('cdn.example.org');
      expect(first.map((a) => a.address), contains('93.184.216.34'));
      expect(
        first.map((a) => a.address),
        contains('2606:2800:220:1:248:1893:25c8:1946'),
      );
      expect(fetches, 2);

      final second = await resolver.lookup('cdn.example.org');
      expect(second, hasLength(2));
      expect(fetches, 2);
      expect(resolver.cacheLength, 1);
    });

    test('falls back to system DNS when DoH fails', () async {
      final resolver = EncryptedDnsResolver(
        enabled: true,
        fallbackToSystem: true,
        systemLookup: (host) async => [InternetAddress('8.8.4.4')],
        dohFetch: (provider, host, type) async {
          throw const SocketException('DoH unreachable');
        },
      );

      final addrs = await resolver.lookup('example.com');
      expect(addrs.single.address, '8.8.4.4');
    });

    test('does not fall back when fallback is disabled', () async {
      final resolver = EncryptedDnsResolver(
        enabled: true,
        fallbackToSystem: false,
        dohFetch: (provider, host, type) async {
          throw const SocketException('DoH unreachable');
        },
      );

      await expectLater(
        () => resolver.lookup('example.com'),
        throwsA(isA<SocketException>()),
      );
    });

    test('uses system DNS when encrypted DNS is disabled', () async {
      var systemCalls = 0;
      final resolver = EncryptedDnsResolver(
        enabled: false,
        systemLookup: (host) async {
          systemCalls++;
          return [InternetAddress('9.9.9.9')];
        },
        dohFetch: (provider, host, type) async {
          fail('DoH should not run when disabled');
        },
      );

      final addrs = await resolver.lookup('example.com');
      expect(addrs.single.address, '9.9.9.9');
      expect(systemCalls, 1);
    });
  });

  group('SSRF still applies after DoH', () {
    const guard = PluginSecurityGuard();

    test('blocks private IPs returned by DoH', () async {
      final resolver = EncryptedDnsResolver(
        enabled: true,
        fallbackToSystem: false,
        dohFetch: (provider, host, type) async {
          if (type == 1) {
            return '''
{"Status":0,"Answer":[{"name":"evil.test.","type":1,"TTL":60,"data":"192.168.1.50"}]}
''';
          }
          return '{"Status":0,"Answer":[]}';
        },
      );

      await expectLater(
        () => guard.validateResolvedHost(
          Uri.parse('https://evil.test/meta'),
          lookup: resolver.lookup,
        ),
        throwsA(isA<PluginSecurityException>()),
      );
    });

    test('allows public IPs returned by DoH', () async {
      final resolver = EncryptedDnsResolver(
        enabled: true,
        fallbackToSystem: false,
        dohFetch: (provider, host, type) async {
          if (type == 1) {
            return '''
{"Status":0,"Answer":[{"name":"cdn.example.org.","type":1,"TTL":60,"data":"93.184.216.34"}]}
''';
          }
          return '{"Status":0,"Answer":[]}';
        },
      );

      final addrs = await guard.validateResolvedHost(
        Uri.parse('https://cdn.example.org/a.png'),
        lookup: resolver.lookup,
      );
      expect(addrs.single.address, '93.184.216.34');
    });
  });
}
