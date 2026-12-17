import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Categorized failure kinds so UI screens can render honest copy and actions.
enum OrbixaErrorKind {
  offline,
  notFound,
  rateLimited,
  serverError,
  securityBlocked,
  parseError,
  pluginUnavailable,
  unknown,
}

/// Plain-language error description suitable for display in UI views and snackbars.
class OrbixaUserError {
  const OrbixaUserError({
    required this.kind,
    required this.title,
    required this.message,
    this.statusCode,
    this.canRetry = true,
  });

  final OrbixaErrorKind kind;
  final String title;
  final String message;
  final int? statusCode;
  final bool canRetry;

  /// Compact single-line summary for snackbars and banners.
  String get summary => '$title: $message';
}

/// Logs an otherwise handled or swallowed error in debug/profile builds.
void logOrbixaError(String context, Object error, [StackTrace? stackTrace]) {
  debugPrint('[Orbixa:$context] $error');
  if (stackTrace != null && kDebugMode) {
    debugPrintStack(stackTrace: stackTrace, maxFrames: 6);
  }
}

/// Maps low-level exceptions (Dio, PluginException, SocketException, etc.) to
/// consistent, user-readable titles, copy, and retryability.
OrbixaUserError describeOrbixaError(
  Object error, {
  String resource = 'content',
}) {
  if (error is PluginSecurityException) {
    return const OrbixaUserError(
      kind: OrbixaErrorKind.securityBlocked,
      title: 'Blocked by security guard',
      message:
          'This request was blocked because the address is unsafe or not allowed.',
      canRetry: false,
    );
  }

  if (error is PluginException) {
    final status = error.statusCode;
    if (status != null) {
      return _describeHttpStatus(status, resource: resource);
    }
    final lower = error.message.toLowerCase();
    if (lower.contains('disabled') || lower.contains('missing')) {
      return const OrbixaUserError(
        kind: OrbixaErrorKind.pluginUnavailable,
        title: 'Adapter unavailable',
        message: 'The plugin required for this source is disabled or missing.',
        canRetry: false,
      );
    }
    if (lower.contains('404') || lower.contains('not found')) {
      return _describeHttpStatus(404, resource: resource);
    }
    if (lower.contains('429') || lower.contains('rate limit')) {
      return _describeHttpStatus(429, resource: resource);
    }
    return OrbixaUserError(
      kind: OrbixaErrorKind.unknown,
      title: 'Unable to load $resource',
      message: error.message.isNotEmpty
          ? error.message
          : 'The source could not complete this request.',
    );
  }

  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status != null) {
      return _describeHttpStatus(status, resource: resource);
    }
    if (error.error is PluginSecurityException) {
      return describeOrbixaError(error.error!, resource: resource);
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const OrbixaUserError(
          kind: OrbixaErrorKind.offline,
          title: 'Connection timed out',
          message:
              'The source took too long to respond. Check your connection and try again.',
        );
      case DioExceptionType.connectionError:
      case DioExceptionType.badCertificate:
        return const OrbixaUserError(
          kind: OrbixaErrorKind.offline,
          title: 'Could not reach source',
          message: 'You appear to be offline or the host is unreachable.',
        );
      case DioExceptionType.cancel:
        return const OrbixaUserError(
          kind: OrbixaErrorKind.unknown,
          title: 'Request cancelled',
          message: 'The request was cancelled before finishing.',
        );
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
      default:
        if (error.error is SocketException ||
            error.error is HandshakeException) {
          return const OrbixaUserError(
            kind: OrbixaErrorKind.offline,
            title: 'Could not reach source',
            message: 'You appear to be offline or the host is unreachable.',
          );
        }
        return OrbixaUserError(
          kind: OrbixaErrorKind.offline,
          title: 'Network error',
          message: 'Could not load $resource from this source.',
        );
    }
  }

  if (error is SocketException || error is HandshakeException) {
    return const OrbixaUserError(
      kind: OrbixaErrorKind.offline,
      title: 'Could not reach source',
      message: 'You appear to be offline or the host is unreachable.',
    );
  }

  if (error is FormatException) {
    return OrbixaUserError(
      kind: OrbixaErrorKind.parseError,
      title: 'Unexpected data format',
      message: 'Could not read the $resource returned by this source.',
    );
  }

  return OrbixaUserError(
    kind: OrbixaErrorKind.unknown,
    title: 'Could not load $resource',
    message: 'Something went wrong while loading $resource. Try again shortly.',
  );
}

OrbixaUserError _describeHttpStatus(int status, {required String resource}) {
  if (status == 404 || status == 410) {
    if (resource == 'thread') {
      return OrbixaUserError(
        kind: OrbixaErrorKind.notFound,
        title: 'Thread expired or pruned',
        message: "Thread 404'd on live board — Tap to check external archives",
        statusCode: status,
        canRetry: false,
      );
    }
    return OrbixaUserError(
      kind: OrbixaErrorKind.notFound,
      title: 'Not found',
      message: 'The requested $resource could not be found on this source.',
      statusCode: status,
      canRetry: false,
    );
  }

  if (status == 429) {
    return OrbixaUserError(
      kind: OrbixaErrorKind.rateLimited,
      title: 'Source is busy',
      message:
          'The server is rate-limiting requests. Wait a moment and try again.',
      statusCode: status,
    );
  }

  if (status >= 500) {
    return OrbixaUserError(
      kind: OrbixaErrorKind.serverError,
      title: 'Source temporarily unavailable',
      message:
          'The server returned an error (HTTP $status). Try again shortly.',
      statusCode: status,
    );
  }

  return OrbixaUserError(
    kind: OrbixaErrorKind.unknown,
    title: 'Request rejected (HTTP $status)',
    message: 'The source declined this request for $resource.',
    statusCode: status,
  );
}
