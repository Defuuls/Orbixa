import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';

/// Verifies remote attachment links against Orbixa security & content rules.
class VerificationService {
  VerificationService({
    required OrbixaDatabase database,
    required PluginHttpClient httpClient,
    PluginSecurityGuard securityGuard = const PluginSecurityGuard(),
    this.maxAllowedBytes = 250 * 1024 * 1024, // 250 MB safety cap
  }) : _db = database,
       _client = httpClient,
       _guard = securityGuard;

  final OrbixaDatabase _db;
  final PluginHttpClient _client;
  final PluginSecurityGuard _guard;
  final int maxAllowedBytes;

  Future<VerificationResult> verifyAttachment(Attachment attachment) async {
    final now = DateTime.now();
    try {
      final uri = Uri.parse(attachment.mediaUrl);
      _guard.validateRemoteUri(uri);

      final response = await _client.head(uri);
      final status = response.statusCode;
      final contentType = response.headers['content-type'];
      final length = int.tryParse(response.headers['content-length'] ?? '');

      if (length != null && length > maxAllowedBytes) {
        final blocked = VerificationResult(
          attachmentId: attachment.attachmentId,
          url: attachment.mediaUrl,
          state: VerificationState.invalidContent,
          checkedAt: now,
          httpStatus: status,
          contentType: contentType,
          contentLength: length,
          isSafe: false,
          errorMessage:
              'File exceeds maximum allowed size ($maxAllowedBytes bytes).',
        );
        _db.upsertVerificationResult(blocked);
        return blocked;
      }

      final VerificationState state;
      if (status >= 200 && status < 300) {
        state =
            (response.finalUrl != null &&
                response.finalUrl != attachment.mediaUrl)
            ? VerificationState.redirected
            : VerificationState.available;
      } else if (status == 404 || status == 410) {
        state = VerificationState.expired;
      } else {
        state = VerificationState.invalidContent;
      }

      final result = VerificationResult(
        attachmentId: attachment.attachmentId,
        url: attachment.mediaUrl,
        state: state,
        checkedAt: now,
        httpStatus: status,
        redirectDestination: response.finalUrl,
        contentType: contentType,
        contentLength: length,
        isSafe: true,
      );
      _db.upsertVerificationResult(result);
      return result;
    } on PluginSecurityException catch (e) {
      final unsafe = VerificationResult(
        attachmentId: attachment.attachmentId,
        url: attachment.mediaUrl,
        state: VerificationState.invalidContent,
        checkedAt: now,
        isSafe: false,
        errorMessage: e.message,
      );
      _db.upsertVerificationResult(unsafe);
      return unsafe;
    } catch (e) {
      final failed = VerificationResult(
        attachmentId: attachment.attachmentId,
        url: attachment.mediaUrl,
        state: VerificationState.unknown,
        checkedAt: now,
        isSafe: true,
        errorMessage: e.toString(),
      );
      _db.upsertVerificationResult(failed);
      return failed;
    }
  }
}
