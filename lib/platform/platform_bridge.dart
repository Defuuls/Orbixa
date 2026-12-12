import 'package:flutter/services.dart';

/// Platform integration bridge for Android (Kotlin) and iOS (Swift).
///
/// Handles MediaStore / Apple Photos export, background download scheduling,
/// and per-source isolated credential storage.
class PlatformBridge {
  const PlatformBridge();

  static const MethodChannel _channel = MethodChannel('com.orbixa/platform');

  Future<bool> exportToGallery(String localPath, String mimeType) async {
    try {
      final result = await _channel.invokeMethod<bool>('exportToGallery', {
        'localPath': localPath,
        'mimeType': mimeType,
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> scheduleBackgroundDownload({
    required String downloadId,
    required String url,
    required String destinationPath,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'scheduleBackgroundDownload',
        {
          'downloadId': downloadId,
          'url': url,
          'destinationPath': destinationPath,
        },
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> saveSourceCredential(String sourceId, String secret) async {
    try {
      await _channel.invokeMethod<void>('saveSourceCredential', {
        'sourceId': sourceId,
        'secret': secret,
      });
    } on MissingPluginException {
      // Fallback no-op on desktop/test runners without native channel.
    }
  }

  Future<String?> readSourceCredential(String sourceId) async {
    try {
      return await _channel.invokeMethod<String>('readSourceCredential', {
        'sourceId': sourceId,
      });
    } on MissingPluginException {
      return null;
    }
  }
}
