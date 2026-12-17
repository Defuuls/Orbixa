import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Configures HTTP or SOCKS5 proxy settings on a [Dio] instance.
void configureDioProxy(
  Dio dio, {
  required bool enabled,
  required String type,
  required String host,
  required int port,
}) {
  final cleanHost = host.trim();
  if (!enabled || cleanHost.isEmpty || port <= 0) {
    return;
  }
  final scheme = type.toLowerCase() == 'socks5' ? 'SOCKS5' : 'PROXY';
  final adapter = dio.httpClientAdapter;
  if (adapter is IOHttpClientAdapter) {
    adapter.createHttpClient = () {
      final client = HttpClient();
      client.findProxy = (_) => '$scheme $cleanHost:$port; DIRECT';
      return client;
    };
  }
}
