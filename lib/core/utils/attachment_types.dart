/// Shared file-kind and preview candidate predicates. A container/extension is
/// not a guarantee that the device can decode its samples.
library;

import '../../src/rust/api/attachment.dart' as rust_attachment;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustAttachmentInitStarted = false;

void _noteRustAttachmentFailure() {
  if (!_rustAttachmentInitStarted) {
    _rustAttachmentInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

int? _rustKind(String extension) {
  try {
    final code = rust_attachment.attachmentKindCode(extension_: extension);
    return code < 0 ? null : code;
  } catch (_) {
    _noteRustAttachmentFailure();
    return null;
  }
}

bool attachmentIsImage(String extension) {
  final code = _rustKind(extension);
  return code == null ? _dartAttachmentIsImage(extension) : code == 1;
}

bool attachmentIsImageAsset(String extension) {
  final code = _rustKind(extension);
  return code == null ? _dartAttachmentIsImageAsset(extension) : code == 1 || code == 2;
}

bool attachmentIsAudio(String extension) {
  final code = _rustKind(extension);
  return code == null ? _dartAttachmentIsAudio(extension) : code == 3;
}

bool attachmentIsVideo(String extension) {
  final code = _rustKind(extension);
  return code == null ? _dartAttachmentIsVideo(extension) : code == 4;
}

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
