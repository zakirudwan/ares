/// Shared file-kind and preview candidate predicates. A container/extension is
/// not a guarantee that the device can decode its samples.
library;

import '../../src/rust/api/attachment.dart' as rust_attachment;

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud;
/// Dart keeps only documented declines.
final class AttachmentTypesPlanError extends StateError {
  AttachmentTypesPlanError(super.message);
}

int _kindCode(String extension) {
  final want = _dartAttachmentIsImage(extension)
      ? 1
      : _dartAttachmentIsImageAsset(extension)
      ? 2
      : _dartAttachmentIsAudio(extension)
      ? 3
      : _dartAttachmentIsVideo(extension)
      ? 4
      : 0;
  // Non-ASCII decline: Dart Unicode toLowerCase stays authoritative.
  if (extension.codeUnits.any((c) => c > 0x7f)) return want;
  final int code;
  try {
    code = rust_attachment.attachmentKindCode(extension_: extension);
  } catch (_) {
    throw AttachmentTypesPlanError('attachment kind plan failed');
  }
  if (code != want) {
    throw AttachmentTypesPlanError('attachment kind plan mismatch: $code');
  }
  return want;
}

bool attachmentIsImage(String extension) => _kindCode(extension) == 1;

bool attachmentIsImageAsset(String extension) {
  final code = _kindCode(extension);
  return code == 1 || code == 2;
}

bool attachmentIsAudio(String extension) => _kindCode(extension) == 3;

bool attachmentIsVideo(String extension) => _kindCode(extension) == 4;

bool _dartAttachmentIsImage(String extension) => const {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'tif',
  'tiff',
  'avif',
  'heic',
}.contains(extension.toLowerCase());

/// SVG is an image *asset*, but only inert source text may be previewed.
bool _dartAttachmentIsImageAsset(String extension) =>
    _dartAttachmentIsImage(extension) || extension.toLowerCase() == 'svg';

bool _dartAttachmentIsAudio(String extension) => const {
  'mp3',
  'm2a',
  'aac',
  'aif',
  'aiff',
  'caf',
  'wma',
  'wav',
  'ogg',
  'opus',
  'm4a',
  'flac',
}.contains(extension.toLowerCase());

/// Local progressive containers with an Android Media3 extractor. ASF/WMV have
/// no extractor; FLV does, and F4V is ISO BMFF/MP4 (not the FLV container).
/// Playlists/manifests and remote paths are deliberately not accepted.
bool _dartAttachmentIsVideo(String extension) => const {
  'mp4',
  'm4v',
  'mov',
  'webm',
  'mkv',
  'avi',
  '3gp',
  '3gpp',
  '3g2',
  'mpeg',
  'mpg',
  'mpe',
  'm2v',
  'mts',
  'm2ts',
  'ogv',
  'flv',
  'f4v',
}.contains(extension.toLowerCase());
