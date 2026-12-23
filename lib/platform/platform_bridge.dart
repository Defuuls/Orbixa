import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Represents a user-selected download folder on Android (SAF tree URI) or iOS (folder path).
class DownloadLocation {
  const DownloadLocation({required this.uri, required this.label});

  final String uri;
  final String label;
}

/// Outcome of [PlatformBridge.exportTextFile].
enum TextFileExportResult {
  /// User chose a destination and the file was written (desktop save dialog).
  saved,

  /// System share sheet was presented (mobile).
  shared,

  /// User dismissed the picker / share sheet without completing.
  cancelled,

  /// Native write or share failed.
  failed,
}

/// Platform integration bridge for Android (Kotlin) and iOS (Swift).
///
/// Handles MediaStore / Apple Photos export, download location picking/saving,
/// Portable Vault text-file save/share/import, and per-source credentials.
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

  /// Saves or shares a UTF-8 text file via the platform-appropriate UI.
  ///
  /// Desktop (Linux) opens a save-file dialog. Android and iOS present the
  /// system share sheet with a temporary `.json` (or given) file.
  Future<TextFileExportResult> exportTextFile({
    required String filename,
    required String contents,
    String mimeType = 'application/json',
  }) async {
    final trimmed = filename.trim();
    final safeName = p.basename(trimmed);
    // Reject traversal / nested paths; only a bare filename is accepted.
    if (safeName.isEmpty ||
        safeName != trimmed ||
        safeName == '.' ||
        safeName == '..') {
      return TextFileExportResult.failed;
    }
    try {
      final raw = await _channel.invokeMethod<String>('exportTextFile', {
        'filename': safeName,
        'contents': contents,
        'mimeType': mimeType,
      });
      switch (raw) {
        case 'saved':
          return TextFileExportResult.saved;
        case 'shared':
          return TextFileExportResult.shared;
        case 'cancelled':
          return TextFileExportResult.cancelled;
        default:
          return TextFileExportResult.failed;
      }
    } on MissingPluginException {
      // Tests / hosts without a channel: write beside the process cwd only when
      // an explicit ORBIXA_VAULT_EXPORT_DIR is set (never invent a destination).
      final overrideDir = Platform.environment['ORBIXA_VAULT_EXPORT_DIR'];
      if (overrideDir == null || overrideDir.isEmpty) {
        return TextFileExportResult.failed;
      }
      try {
        final dir = Directory(overrideDir);
        if (!await dir.exists()) return TextFileExportResult.failed;
        await File(p.join(dir.path, safeName)).writeAsString(contents);
        return TextFileExportResult.saved;
      } catch (_) {
        return TextFileExportResult.failed;
      }
    } on PlatformException {
      return TextFileExportResult.failed;
    }
  }

  /// Opens a platform file picker and returns the UTF-8 contents, or `null`
  /// when the user cancels.
  Future<String?> importTextFile({
    String mimeType = 'application/json',
    List<String> extensions = const ['json'],
  }) async {
    try {
      return await _channel.invokeMethod<String>('importTextFile', {
        'mimeType': mimeType,
        'extensions': extensions,
      });
    } on MissingPluginException {
      final overridePath = Platform.environment['ORBIXA_VAULT_IMPORT_PATH'];
      if (overridePath == null || overridePath.isEmpty) return null;
      try {
        final file = File(overridePath);
        if (!await file.exists()) return null;
        return await file.readAsString();
      } catch (_) {
        return null;
      }
    } on PlatformException {
      return null;
    }
  }

  /// True when this host prefers a save dialog over a share sheet for text
  /// exports (Linux desktop). Mobile uses the share sheet.
  static bool get prefersSaveDialogForTextExport {
    if (kIsWeb) return false;
    return Platform.isLinux || Platform.isWindows || Platform.isMacOS;
  }

  /// Opens the native folder picker (Android SAF or iOS UIDocumentPicker)
  /// and returns the selected location, or `null` if canceled.
  Future<DownloadLocation?> pickDownloadLocation() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'pickDownloadLocation',
      );
      if (result == null) return null;
      final uri = result['uri']?.toString() ?? '';
      if (uri.isEmpty) return null;
      final label = result['label']?.toString() ?? uri;
      return DownloadLocation(uri: uri, label: label);
    } on MissingPluginException {
      return null;
    }
  }

  /// Copies a completed download file from app sandbox storage to the
  /// user-selected [destinationUri] folder.
  Future<bool> saveToCustomLocation({
    required String localPath,
    required String filename,
    required String mimeType,
    required String destinationUri,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('saveToCustomLocation', {
        'localPath': localPath,
        'filename': filename,
        'mimeType': mimeType,
        'destinationUri': destinationUri,
      });
      return result ?? false;
    } on MissingPluginException {
      if (destinationUri.startsWith('content://')) return false;
      try {
        final source = File(localPath);
        final targetDir = Directory(destinationUri);
        if (!await source.exists() || !await targetDir.exists()) return false;
        final safeName = p.basename(filename);
        await source.copy(p.join(targetDir.path, safeName));
        return true;
      } catch (_) {
        return false;
      }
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

  /// Returns the installed native app version (`versionName+versionCode` on Android,
  /// `CFBundleShortVersionString+CFBundleVersion` on iOS), or `null` if unavailable.
  Future<String?> getAppVersion() async {
    try {
      final version = await _channel.invokeMethod<String>('getAppVersion');
      if (version == null || version.isEmpty) return null;
      return version;
    } on MissingPluginException {
      return null;
    }
  }

  /// Opens the system share sheet with [link]. Returns false when this device
  /// has none, as on Linux.
  Future<bool> shareLink(Uri link) async {
    try {
      final opened = await _channel.invokeMethod<bool>('shareLink', {
        'url': link.toString(),
      });
      return opened ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens an external HTTP/HTTPS [url] in the system browser.
  Future<bool> openExternalUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme.toLowerCase() != 'https' &&
            uri.scheme.toLowerCase() != 'http')) {
      return false;
    }
    try {
      final opened = await _channel.invokeMethod<bool>('openExternalUrl', {
        'url': uri.toString(),
      });
      return opened ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
