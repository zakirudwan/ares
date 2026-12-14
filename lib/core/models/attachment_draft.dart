import '../../src/rust/api/worker_owner.dart' as rust_worker;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class AttachmentDraftPlanError extends StateError {
  AttachmentDraftPlanError(super.message);
}

T _attachmentDraftPlan<T>(T Function() call) {
  try {
    return call();
  } on AttachmentDraftPlanError {
    rethrow;
  } catch (err) {
    throw AttachmentDraftPlanError('plan failed: $err');
  }
}

enum AttachmentDraftKind { image, genericFile }

enum AttachmentDraftStatus { ready, uploading, attached, failed }

enum AttachmentImageFormat { jpeg, png, webp }

/// A composer attachment backed by an app-private cache file.
///
/// Payload bytes and Base64 are intentionally absent. The upload service reads
/// and encodes only one [cachedPath] at a time.
class AttachmentDraft {
  final String id;
  final String cachedPath;
  final String name;
  final int byteLength;
  final String mediaType;
  final AttachmentDraftKind kind;
  final AttachmentImageFormat? sourceImageFormat;
  final bool sanitized;

  AttachmentDraftStatus status;
  String? refText;
  String? error;
  bool? atlasIntakeAccepted;

  /// 0..1 while a large file streams to the gateway's upload (NextGen).
  double? uploadProgress;

  AttachmentDraft({
    required this.id,
    required this.cachedPath,
    required this.name,
    required this.byteLength,
    required this.mediaType,
    required this.kind,
    this.sourceImageFormat,
    this.sanitized = false,
    this.status = AttachmentDraftStatus.ready,
    this.refText,
    this.error,
    this.atlasIntakeAccepted,
  });

  bool get isImage {
    final code = _attachmentDraftPlan(
      () => rust_worker.attachmentIsImageCode(kindIndex: kind.index),
    );
    final want = kind == AttachmentDraftKind.image;
    if (code != (want ? 1 : 0)) {
      throw AttachmentDraftPlanError('isImage mismatch: $code');
    }
    return want;
  }
}
