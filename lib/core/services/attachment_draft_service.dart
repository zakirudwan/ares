import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as image_lib;
import 'package:path_provider/path_provider.dart';

import '../../src/rust/api/attachment_draft.dart' as rust_adrf;
import '../../src/rust/api/image.dart' as rust_image;
import '../../src/rust/api/image_format.dart' as rust_format;
import '../../src/rust/frb_generated.dart';
import '../models/attachment_draft.dart';

/// Maximum number of mixed image/file drafts in a Remote Gateway composer.
const maxRemoteAttachmentDrafts = 10;

/// Aggregate Remote Gateway draft budget: exactly 64 MiB (67,108,864 bytes).
const maxRemoteAttachmentDraftBytes = 64 * 1024 * 1024;

/// Existing per-item limit for generic files: exactly 16 MiB.
const maxGenericAttachmentBytes = 16 * 1024 * 1024;

/// NextGen, like Kyllene: one file can be what the gateway's
/// `/api/files/upload-stream` accepts (`_MANAGED_FILE_MAX_BYTES`, 100 MiB).
const maxNextGenAttachmentBytes = 100 * 1000 * 1000;

/// NextGen draft total: ten files at the per-file cap, streamed one by one.
const maxNextGenAttachmentDraftBytes = 10 * maxNextGenAttachmentBytes;

/// The legacy REST transport remains single-image and proxy-budgeted.
const maxRestImageBytes = 680 * 1024;

/// Decoded-pixel cap for attachment images (50 MP). A small compressed
/// file can declare a decompression bomb, so dimensions are checked
/// before pixel allocation in both the Rust and Dart sanitizers.
/// Keep in sync with `MAX_PIXELS` in `rust/src/api/image.rs`.
const maxAttachmentImagePixels = 50 * 1000 * 1000;
const maxAttachmentImageDimension = 32768;

/// Below this size sanitizing inline is cheaper than spawning an isolate.
const attachmentImageInlineLimit = 64 * 1024;

/// Still images at least this large go to the Rust sanitizer first;
/// smaller ones and animated PNG/WebP use the Dart isolate path.
const attachmentImageRustLimit = 256 * 1024;

bool _adrfNativeFailed = false;
void _adrfNoteFailure(Object error) {
  if (_adrfNativeFailed) return;
  _adrfNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _adrfNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _adrfNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
/// The latch is per isolate, so the sanitize worker falls back instead of
/// re-initializing the native library repeatedly.
int _adrfPlan(Object Function() call, int Function() fallback, int max) {
  if (_adrfNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _adrfNoteFailure(e);
    return fallback();
  }
}

final _mediaTypePattern = RegExp(
  r'^[a-zA-Z0-9][a-zA-Z0-9!#$&^_.+-]*/[a-zA-Z0-9][a-zA-Z0-9!#$&^_.+-]*$',
);

String _safeMediaType(String value) {
  final normalized = value.trim().toLowerCase();
  return _mediaTypePattern.hasMatch(normalized)
      ? normalized
      : 'application/octet-stream';
}

enum AttachmentDraftMode { remoteGateway, rest }

bool allowsMultipleImageSelection(AttachmentDraftMode mode) =>
    mode == AttachmentDraftMode.remoteGateway;

typedef AttachmentCacheDirectoryProvider = Future<Directory> Function();
typedef AttachmentCacheFileWriter =
    Future<void> Function(File destination, List<int> bytes);
typedef AttachmentUploadCallback =
    Future<AttachmentUploadReceipt> Function({
      required AttachmentDraft draft,
      required String dataUrl,
    });
typedef AttachmentDraftChanged = void Function(AttachmentDraft draft);
typedef AttachmentPromptSubmit = Future<void> Function(List<String> refTexts);

class AttachmentUploadReceipt {
  final String refText;
  final bool? atlasIntakeAccepted;

  const AttachmentUploadReceipt({
    required this.refText,
    this.atlasIntakeAccepted,
  });
}

class AttachmentDraftException implements Exception {
  final String message;

  const AttachmentDraftException(this.message);

  @override
  String toString() => message;
}

/// Testable boundary between ordered attachment upload and the single prompt
/// submission that follows it. Individual retry deliberately lives on a
/// separate method with no prompt callback.
class AttachmentDraftSendCoordinator {
  final AttachmentDraftService draftService;

  const AttachmentDraftSendCoordinator(this.draftService);

  Future<void> uploadThenSubmit({
    required Iterable<AttachmentDraft> drafts,
    bool retainUploadedFiles = false,
    required AttachmentUploadCallback upload,
    required AttachmentPromptSubmit submitPrompt,
    AttachmentDraftChanged? onChanged,
  }) async {
    final snapshot = drafts.toList(growable: false);
    await draftService.uploadSequential(
      drafts: snapshot,
      retainUploadedFiles: retainUploadedFiles,
      upload: upload,
      onChanged: onChanged,
    );
    final refs = snapshot
        .map((draft) => draft.refText)
        .whereType<String>()
        .where((ref) => ref.isNotEmpty)
        .toList(growable: false);
    final refsPlan = _adrfPlan(
      () => rust_adrf.adrfSubmitRefs(
        refsLen: refs.length,
        snapshotLen: snapshot.length,
      ),
      () => refs.length == snapshot.length ? 1 : 0,
      1,
    );
    if (refsPlan == 0) {
      throw const AttachmentDraftException(
        'Every attachment must have a gateway reference before prompt submit.',
      );
    }
    await submitPrompt(refs);
  }

  Future<AttachmentUploadReceipt> retryFailed({
    required AttachmentDraft draft,
    required AttachmentUploadCallback upload,
    AttachmentDraftChanged? onChanged,
  }) {
    return draftService.retryFailed(
      draft: draft,
      upload: upload,
      onChanged: onChanged,
    );
  }
}

/// Owns attachment cache I/O, image metadata sanitization, policy checks, and
/// sequential uploads. UI code only retains small [AttachmentDraft] records.
class AttachmentDraftService {
  final AttachmentCacheDirectoryProvider _cacheDirectoryProvider;
  final AttachmentCacheFileWriter _cacheFileWriter;
  final DateTime Function() _clock;
  int _sequence = 0;

  AttachmentDraftService({
    AttachmentCacheDirectoryProvider? cacheDirectoryProvider,
    AttachmentCacheFileWriter? cacheFileWriter,
    DateTime Function()? clock,
  }) : _cacheDirectoryProvider =
           cacheDirectoryProvider ?? _defaultCacheDirectory,
       _cacheFileWriter = cacheFileWriter ?? _defaultCacheFileWriter,
       _clock = clock ?? DateTime.now;

  static Future<void> _defaultCacheFileWriter(
    File destination,
    List<int> bytes,
  ) async {
    await destination.writeAsBytes(bytes, flush: true);
  }

  static Future<Directory> _defaultCacheDirectory() async {
    final root = await getTemporaryDirectory();
    return Directory('${root.path}${Platform.pathSeparator}attachment_drafts');
  }

  Future<AttachmentDraft> prepareImage({
    required String sourcePath,
    required String displayName,
    required Iterable<AttachmentDraft> existingDrafts,
    required AttachmentDraftMode mode,
    int maxTotalBytes = maxRemoteAttachmentDraftBytes,
  }) async {
    final source = File(sourcePath);
    final stat = await source.stat();
    final statPlan = _adrfPlan(
      () => rust_adrf.adrfPrepareImageStat(
        isFile: stat.type == FileSystemEntityType.file,
        size: stat.size,
      ),
      () => stat.type != FileSystemEntityType.file || stat.size <= 0
          ? 0
          : stat.size > maxRemoteAttachmentDraftBytes
          ? 1
          : 2,
      2,
    );
    if (statPlan == 0) {
      throw const AttachmentDraftException(
        'The selected image is empty or unreadable.',
      );
    }
    if (statPlan == 1) {
      throw const AttachmentDraftException(
        'The selected image exceeds the 64 MiB draft budget.',
      );
    }
    if (mode == AttachmentDraftMode.remoteGateway) {
      _ensureRemoteSlot(existingDrafts);
    }

    Uint8List? sourceBytes;
    File? destination;
    var committed = false;
    try {
      sourceBytes = await source.readAsBytes();
      final format = _detectImageFormat(sourceBytes);
      if (format == null) {
        throw const AttachmentDraftException(
          'Unsupported image format. Choose a JPEG, PNG, or WebP image.',
        );
      }
      final outputIsJpeg = format == AttachmentImageFormat.jpeg;
      // Decode/orientation/encode never run on the UI isolate for
      // non-trivial images: stills go to Rust, animated PNG/WebP and
      // fallbacks to a Dart isolate (see _sanitizeImageBytes).
      Uint8List? outputBytes = await _sanitizeImageBytes(sourceBytes, format);
      sourceBytes = null;

      final outputLength = outputBytes.length;
      final postPlan = _adrfPlan(
        () => rust_adrf.adrfPrepareImagePost(
          modeCode: mode.index,
          outputLen: outputLength,
        ),
        () =>
            mode == AttachmentDraftMode.rest && outputLength > maxRestImageBytes
            ? 0
            : mode == AttachmentDraftMode.remoteGateway
            ? 1
            : 2,
        2,
      );
      if (postPlan == 0) {
        throw const AttachmentDraftException(
          'The sanitized image is too large for the legacy REST limit.',
        );
      }
      if (postPlan == 1) {
        _ensureRemoteAggregate(existingDrafts, outputLength, maxTotalBytes);
      }

      final extension = outputIsJpeg ? 'jpg' : 'png';
      final outputName = _replaceExtension(displayName, extension);
      destination = await _newCacheFile(extension);
      await _cacheFileWriter(destination, outputBytes);
      outputBytes = null;
      final outputStat = await destination.stat();
      committed = true;
      return AttachmentDraft(
        id: _draftId(destination.path),
        cachedPath: destination.path,
        name: outputName,
        byteLength: outputStat.size,
        mediaType: outputIsJpeg ? 'image/jpeg' : 'image/png',
        kind: AttachmentDraftKind.image,
        sourceImageFormat: format,
        sanitized: true,
      );
    } on AttachmentDraftException {
      rethrow;
    } catch (_) {
      throw const AttachmentDraftException(
        'Unable to sanitize this image. Choose a valid JPEG, PNG, or WebP image.',
      );
    } finally {
      sourceBytes = null;
      if (!committed && destination != null) {
        await _deleteIfPresent(destination);
      }
    }
  }

  /// Captured preview pixels go through the same decoder, metadata scrub and
  /// aggregate limits as a picked photo. No page supplies a cache path.
  Future<AttachmentDraft> preparePreviewCrop({
    required Uint8List png,
    required int pin,
    required Iterable<AttachmentDraft> existingDrafts,
  }) async {
    final cropPlan = _adrfPlan(
      () => rust_adrf.adrfPreviewCrop(pngLen: png.length),
      () => png.isEmpty || png.length > 4 * 1024 * 1024 ? 0 : 1,
      1,
    );
    if (cropPlan == 0) {
      throw const AttachmentDraftException('Preview crop exceeds its limit.');
    }
    final source = await _newCacheFile('png');
    try {
      await _cacheFileWriter(source, png);
      return await prepareImage(
        sourcePath: source.path,
        displayName: 'preview-$pin.png',
        existingDrafts: existingDrafts,
        mode: AttachmentDraftMode.remoteGateway,
      );
    } finally {
      await _deleteIfPresent(source);
    }
  }

  Future<AttachmentDraft> prepareGenericFile({
    required String sourcePath,
    required String displayName,
    String mediaType = 'application/octet-stream',
    required Iterable<AttachmentDraft> existingDrafts,
    int maxFileBytes = maxGenericAttachmentBytes,
    int maxTotalBytes = maxRemoteAttachmentDraftBytes,
  }) async {
    _ensureRemoteSlot(existingDrafts);
    if (isSensitiveFileName(displayName)) {
      throw const AttachmentDraftException(
        'This filename is blocked because it may contain credentials.',
      );
    }
    final source = File(sourcePath);
    final stat = await source.stat();
    final statPlan = _adrfPlan(
      () => rust_adrf.adrfGenericStat(
        isFile: stat.type == FileSystemEntityType.file,
        size: stat.size,
        maxFile: maxFileBytes,
      ),
      () => stat.type != FileSystemEntityType.file || stat.size <= 0
          ? 0
          : stat.size > maxFileBytes
          ? 1
          : 2,
      2,
    );
    if (statPlan == 0) {
      throw const AttachmentDraftException(
        'The selected file is empty or unreadable.',
      );
    }
    if (statPlan == 1) {
      throw AttachmentDraftException(
        maxFileBytes == maxGenericAttachmentBytes
            ? 'Generic files are limited to 16 MiB each.'
            : 'Files are limited to ${maxFileBytes ~/ 1000000} MB each.',
      );
    }
    _ensureRemoteAggregate(existingDrafts, stat.size, maxTotalBytes);

    final destination = await _newCacheFile('bin');
    try {
      await source.openRead().pipe(destination.openWrite());
      final copiedSize = await destination.length();
      if (copiedSize != stat.size) {
        throw const AttachmentDraftException(
          'The selected file could not be copied completely.',
        );
      }
      return AttachmentDraft(
        id: _draftId(destination.path),
        cachedPath: destination.path,
        name: displayName,
        byteLength: copiedSize,
        mediaType: _safeMediaType(mediaType),
        kind: AttachmentDraftKind.genericFile,
      );
    } catch (_) {
      await _deleteIfPresent(destination);
      rethrow;
    }
  }

  /// Stage a paste exactly as UTF-8, without trimming or normalising newlines.
  Future<AttachmentDraft> preparePastedText({
    required String text,
    required Iterable<AttachmentDraft> existingDrafts,
  }) async {
    final existing = existingDrafts.toList(growable: false);
    _ensureRemoteSlot(existing);
    // UTF-8 uses at least one byte per valid UTF-16 code unit. Reject an
    // obviously oversized paste before allocating its encoded representation.
    final textPlan = _adrfPlan(
      () => rust_adrf.adrfPastedPhase(phase: 0, len: text.length),
      () => text.isEmpty || text.length > maxGenericAttachmentBytes ? 0 : 1,
      1,
    );
    if (textPlan == 0) {
      throw const AttachmentDraftException(
        'Paste exceeds the text file limit.',
      );
    }
    final bytes = utf8.encode(text);
    final bytesPlan = _adrfPlan(
      () => rust_adrf.adrfPastedPhase(phase: 1, len: bytes.length),
      () => bytes.length > maxGenericAttachmentBytes ? 0 : 1,
      1,
    );
    if (bytesPlan == 0) {
      throw const AttachmentDraftException(
        'Paste exceeds the text file limit.',
      );
    }
    _ensureRemoteAggregate(existing, bytes.length);
    final names = existing.map((draft) => draft.name).toSet();
    var name = 'paste.txt';
    for (var index = 2; names.contains(name); index++) {
      name = 'paste-$index.txt';
    }
    final destination = await _newCacheFile('txt');
    try {
      await _cacheFileWriter(destination, bytes);
      if (await destination.length() != bytes.length) {
        throw const AttachmentDraftException(
          'Paste could not be saved completely.',
        );
      }
      return AttachmentDraft(
        id: _draftId(destination.path),
        cachedPath: destination.path,
        name: name,
        byteLength: bytes.length,
        mediaType: 'text/plain',
        kind: AttachmentDraftKind.genericFile,
      );
    } catch (_) {
      await _deleteIfPresent(destination);
      rethrow;
    }
  }

  /// The send-time check of a whole draft. NextGen passes its own limits
  /// ([maxNextGenAttachmentBytes] per file, streamed past the inline size);
  /// the count and image sanitising rules are the same everywhere.
  void validateRemoteDrafts(
    Iterable<AttachmentDraft> drafts, {
    int maxFileBytes = maxGenericAttachmentBytes,
    int maxTotalBytes = maxRemoteAttachmentDraftBytes,
  }) {
    final snapshot = drafts.toList(growable: false);
    final total = snapshot.fold<int>(0, (sum, draft) => sum + draft.byteLength);
    final remotePlan = _adrfPlan(
      () => rust_adrf.adrfValidateRemote(
        count: snapshot.length,
        total: total,
        maxTotal: maxTotalBytes,
      ),
      () => snapshot.length > maxRemoteAttachmentDrafts
          ? 0
          : total > maxTotalBytes
          ? 1
          : 2,
      2,
    );
    if (remotePlan == 0) {
      throw const AttachmentDraftException(
        'You can attach up to 10 items to one Remote Gateway draft.',
      );
    }
    if (remotePlan == 1) {
      throw AttachmentDraftException(
        maxTotalBytes == maxRemoteAttachmentDraftBytes
            ? 'Attachments are limited to 64 MiB total per draft.'
            : 'Attachments are limited to ${maxTotalBytes ~/ 1000000} MB '
                  'total per draft.',
      );
    }
    for (final draft in snapshot) {
      final draftPlan = _adrfPlan(
        () => rust_adrf.adrfValidateDraft(
          kindCode: draft.kind.index,
          byteLen: draft.byteLength,
          maxFile: maxFileBytes,
          sanitized: draft.sanitized,
        ),
        () =>
            draft.kind == AttachmentDraftKind.genericFile &&
                draft.byteLength > maxFileBytes
            ? 0
            : draft.isImage && !draft.sanitized
            ? 1
            : 2,
        2,
      );
      if (draftPlan == 0) {
        throw AttachmentDraftException(
          maxFileBytes == maxGenericAttachmentBytes
              ? 'Generic files are limited to 16 MiB each.'
              : 'Files are limited to ${maxFileBytes ~/ 1000000} MB each.',
        );
      }
      if (draftPlan == 1) {
        throw const AttachmentDraftException(
          'Remote images must be sanitized before upload.',
        );
      }
    }
  }

  void validateRestDrafts(Iterable<AttachmentDraft> drafts) {
    final snapshot = drafts.toList(growable: false);
    final anyBad =
        snapshot.length <= 1 &&
        snapshot.any((draft) => !draft.isImage || !draft.sanitized);
    final restPlan = _adrfPlan(
      () => rust_adrf.adrfValidateRest(
        count: snapshot.length,
        anyBad: anyBad,
        singleLen: snapshot.length == 1 ? snapshot.single.byteLength : 0,
      ),
      () => snapshot.length > 1 || anyBad
          ? 0
          : snapshot.isNotEmpty &&
                snapshot.single.byteLength > maxRestImageBytes
          ? 1
          : 2,
      2,
    );
    if (restPlan == 0) {
      throw const AttachmentDraftException(
        'Legacy REST accepts exactly one sanitized image at most.',
      );
    }
    if (restPlan == 1) {
      throw const AttachmentDraftException(
        'The sanitized image exceeds the legacy REST limit.',
      );
    }
  }

  bool moveDraft(
    List<AttachmentDraft> drafts, {
    required int fromIndex,
    required int offset,
  }) {
    final toIndex = fromIndex + offset;
    final movePlan = _adrfPlan(
      () => rust_adrf.adrfMove(
        count: drafts.length,
        fromIndex: fromIndex,
        offset: offset,
      ),
      () =>
          fromIndex < 0 ||
              fromIndex >= drafts.length ||
              toIndex < 0 ||
              toIndex >= drafts.length ||
              offset == 0
          ? 0
          : 1,
      1,
    );
    if (movePlan == 0) {
      return false;
    }
    final draft = drafts.removeAt(fromIndex);
    drafts.insert(toIndex, draft);
    return true;
  }

  Future<String> readDataUrl(AttachmentDraft draft) async {
    final bytes = await File(draft.cachedPath).readAsBytes();
    try {
      return 'data:${draft.mediaType};base64,${base64Encode(bytes)}';
    } finally {
      // The byte array is scoped to this one file and is never stored in the
      // draft model. The returned Base64 value is handed directly to transport.
    }
  }

  Future<List<AttachmentUploadReceipt>> uploadSequential({
    required Iterable<AttachmentDraft> drafts,
    bool retainUploadedFiles = false,
    required AttachmentUploadCallback upload,
    AttachmentDraftChanged? onChanged,
  }) async {
    final snapshot = drafts.toList(growable: false);
    validateRemoteDrafts(snapshot);
    final receipts = <AttachmentUploadReceipt>[];
    for (final draft in snapshot) {
      final skipPlan = _adrfPlan(
        () => rust_adrf.adrfUploadSkip(
          statusCode: draft.status.index,
          refNonempty:
              draft.status == AttachmentDraftStatus.attached &&
              draft.refText?.isNotEmpty == true,
        ),
        () =>
            draft.status == AttachmentDraftStatus.attached &&
                draft.refText?.isNotEmpty == true
            ? 1
            : 0,
        1,
      );
      if (skipPlan == 1) {
        receipts.add(
          AttachmentUploadReceipt(
            refText: draft.refText!,
            atlasIntakeAccepted: draft.atlasIntakeAccepted,
          ),
        );
        continue;
      }
      receipts.add(
        await _uploadOne(
          draft,
          upload: upload,
          onChanged: onChanged,
          retainUploadedFile: retainUploadedFiles,
        ),
      );
    }
    return receipts;
  }

  /// Retries one failed `file.attach` only. This service has no prompt API, so
  /// retry cannot submit or replay the user's prompt.
  Future<AttachmentUploadReceipt> retryFailed({
    required AttachmentDraft draft,
    required AttachmentUploadCallback upload,
    AttachmentDraftChanged? onChanged,
  }) async {
    if (draft.status != AttachmentDraftStatus.failed) {
      throw const AttachmentDraftException(
        'Only a failed attachment can be retried.',
      );
    }
    return _uploadOne(draft, upload: upload, onChanged: onChanged);
  }

  Future<AttachmentUploadReceipt> _uploadOne(
    AttachmentDraft draft, {
    bool retainUploadedFile = false,
    required AttachmentUploadCallback upload,
    AttachmentDraftChanged? onChanged,
  }) async {
    draft
      ..status = AttachmentDraftStatus.uploading
      ..error = null;
    onChanged?.call(draft);
    String? dataUrl;
    try {
      dataUrl = await readDataUrl(draft);
      final receipt = await upload(draft: draft, dataUrl: dataUrl);
      draft
        ..status = AttachmentDraftStatus.attached
        ..refText = receipt.refText
        ..atlasIntakeAccepted = receipt.atlasIntakeAccepted;
      dataUrl = null;
      if (!retainUploadedFile) await removeCachedFile(draft);
      onChanged?.call(draft);
      return receipt;
    } catch (error) {
      dataUrl = null;
      draft
        ..status = AttachmentDraftStatus.failed
        ..error = error.toString();
      onChanged?.call(draft);
      rethrow;
    }
  }

  Future<void> removeCachedFile(AttachmentDraft draft) async {
    await _deleteIfPresent(File(draft.cachedPath));
  }

  Future<void> removeAll(Iterable<AttachmentDraft> drafts) async {
    for (final draft in drafts) {
      await removeCachedFile(draft);
    }
  }

  static bool isSensitiveFileName(String fileName) {
    final lower = fileName.trim().toLowerCase();
    final empty = lower.isEmpty;
    final envBad =
        !empty &&
        (lower == '.env' ||
            (lower.startsWith('.env.') &&
                !const {
                  'dist',
                  'example',
                  'sample',
                  'template',
                }.contains(lower.substring('.env.'.length))));
    final rcFile =
        !empty &&
        !envBad &&
        (lower == '.npmrc' || lower == '.netrc' || lower == '.pypirc');
    final keyExtension =
        !empty &&
        !envBad &&
        !rcFile &&
        (lower.endsWith('.kdbx') ||
            lower.endsWith('.p12') ||
            lower.endsWith('.pem') ||
            lower.endsWith('.pfx'));
    final idKeyRegex =
        !empty &&
        !envBad &&
        !rcFile &&
        !keyExtension &&
        RegExp(r'^id_(rsa|dsa|ecdsa|ed25519)(?:\..+)?$').hasMatch(lower);
    final plan = _adrfPlan(
      () => rust_adrf.adrfSensitiveName(
        empty: empty,
        envBad: envBad,
        rcFile: rcFile,
        keyExtension: keyExtension,
        idKeyRegex: idKeyRegex,
      ),
      () => empty || envBad || rcFile || keyExtension || idKeyRegex ? 1 : 0,
      1,
    );
    return plan == 1;
  }

  void _ensureRemoteSlot(Iterable<AttachmentDraft> drafts) {
    final count = drafts.length;
    final plan = _adrfPlan(
      () => rust_adrf.adrfRemoteBudget(
        phase: 0,
        countOrCurrent: count,
        candidate: 0,
        maxTotal: 0,
      ),
      () => count >= maxRemoteAttachmentDrafts ? 0 : 1,
      1,
    );
    if (plan == 0) {
      throw const AttachmentDraftException(
        'You can attach up to 10 items to one Remote Gateway draft.',
      );
    }
  }

  void _ensureRemoteAggregate(
    Iterable<AttachmentDraft> drafts,
    int candidateBytes, [
    int maxTotalBytes = maxRemoteAttachmentDraftBytes,
  ]) {
    final current = drafts.fold<int>(0, (sum, draft) => sum + draft.byteLength);
    final plan = _adrfPlan(
      () => rust_adrf.adrfRemoteBudget(
        phase: 1,
        countOrCurrent: current,
        candidate: candidateBytes,
        maxTotal: maxTotalBytes,
      ),
      () => current + candidateBytes > maxTotalBytes ? 0 : 1,
      1,
    );
    if (plan == 0) {
      throw AttachmentDraftException(
        maxTotalBytes == maxRemoteAttachmentDraftBytes
            ? 'Attachments are limited to 64 MiB total per draft.'
            : 'Attachments are limited to ${maxTotalBytes ~/ 1000000} MB '
                  'total per message.',
      );
    }
  }

  AttachmentImageFormat? _detectImageFormat(Uint8List bytes) {
    try {
      final code = rust_format.imageFormatCode(
        head: bytes.take(12).toList(),
        fileLength: bytes.length,
      );
      return switch (code) {
        0 => AttachmentImageFormat.jpeg,
        1 => AttachmentImageFormat.png,
        2 => AttachmentImageFormat.webp,
        _ => null,
      };
    } catch (_) {
      // Fall through to the Dart original below.
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return AttachmentImageFormat.jpeg;
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return AttachmentImageFormat.png;
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return AttachmentImageFormat.webp;
    }
    return null;
  }

  Future<File> _newCacheFile(String extension) async {
    final directory = await _cacheDirectoryProvider();
    await directory.create(recursive: true);
    final id = '${_clock().microsecondsSinceEpoch}-${_sequence++}';
    return File(
      '${directory.path}${Platform.pathSeparator}draft-$id.$extension',
    );
  }

  String _draftId(String path) {
    final separator = Platform.pathSeparator;
    return path.substring(path.lastIndexOf(separator) + 1);
  }

  String _replaceExtension(String name, String extension) {
    final normalized = name.trim().isEmpty ? 'image' : name.trim();
    final dot = normalized.lastIndexOf('.');
    final base = dot > 0 ? normalized.substring(0, dot) : normalized;
    return '$base.$extension';
  }

  Future<void> _deleteIfPresent(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Upload state must not be rewound after the gateway accepted the file.
      // The app-private OS cache remains bounded by platform cache eviction.
    }
  }
}

Future<void>? _rustImageInit;

/// Sanitize one attachment image without blocking the UI isolate.
///
/// Still JPEG/PNG/WebP at least [attachmentImageRustLimit] bytes go to the
/// Rust sanitizer (`rust/src/api/image.rs`) on flutter_rust_bridge's
/// thread pool. Animated PNG/WebP stay on Dart because the Dart decoder
/// preserves them as APNG, and any Rust failure (including a native
/// library that cannot load) falls back to the same Dart code on another
/// isolate. Both paths enforce [maxAttachmentImagePixels] before pixel
/// allocation, bake EXIF orientation, and re-encode without metadata:
/// JPEG stays JPEG (quality 85), PNG/WebP become PNG.
Future<Uint8List> _sanitizeImageBytes(
  Uint8List bytes,
  AttachmentImageFormat format,
) async {
  final animated =
      bytes.length >= attachmentImageRustLimit &&
      _isAnimatedImage(bytes, format);
  final route = _adrfPlan(
    () =>
        rust_adrf.adrfSanitizeRoute(byteLen: bytes.length, animated: animated),
    () => bytes.length <= attachmentImageInlineLimit
        ? 0
        : bytes.length >= attachmentImageRustLimit && !animated
        ? 1
        : 2,
    2,
  );
  if (route == 0) {
    return _sanitizeImageDart(bytes, format);
  }
  if (route == 1) {
    try {
      await (_rustImageInit ??= RustLib.init());
      return await rust_image.sanitizeAttachmentImage(
        input: bytes,
        jpegOutput: format == AttachmentImageFormat.jpeg,
      );
    } catch (_) {
      _rustImageInit = null;
      // Fall through to the Dart isolate; it enforces the same limits,
      // so a Rust limit rejection is not bypassed.
    }
  }
  final transfer = TransferableTypedData.fromList([bytes]);
  final result = await Isolate.run(() {
    final input = transfer.materialize().asUint8List();
    return TransferableTypedData.fromList([_sanitizeImageDart(input, format)]);
  });
  return result.materialize().asUint8List();
}

Uint8List _sanitizeImageDart(Uint8List bytes, AttachmentImageFormat format) {
  final image_lib.Decoder decoder = switch (format) {
    AttachmentImageFormat.jpeg => image_lib.JpegDecoder(
      maxPixels: maxAttachmentImagePixels,
    ),
    AttachmentImageFormat.png => image_lib.PngDecoder(
      maxPixels: maxAttachmentImagePixels,
    ),
    AttachmentImageFormat.webp =>
      image_lib.WebPDecoder()..maxPixels = maxAttachmentImagePixels,
  };
  final image_lib.DecodeInfo? info;
  try {
    info = decoder.startDecode(bytes);
  } on image_lib.ImageException catch (error) {
    if (error.message.contains('pixels')) {
      throw const AttachmentDraftException(
        'The selected image dimensions exceed the attachment limit.',
      );
    }
    throw const AttachmentDraftException(
      'The selected JPEG, PNG, or WebP image could not be decoded safely.',
    );
  }
  final infoPlan = _adrfPlan(
    () => rust_adrf.adrfSanitizeInfo(
      hasInfo: info != null,
      width: info?.width ?? 0,
      height: info?.height ?? 0,
      numFrames: info?.numFrames ?? 0,
    ),
    () => info == null
        ? 0
        : info.width <= 0 ||
              info.height <= 0 ||
              info.width > maxAttachmentImageDimension ||
              info.height > maxAttachmentImageDimension ||
              info.width * info.height > maxAttachmentImagePixels
        ? 1
        : info.numFrames > 1
        ? 2
        : 3,
    3,
  );
  if (infoPlan == 0) {
    throw const AttachmentDraftException(
      'The selected JPEG, PNG, or WebP image could not be decoded safely.',
    );
  }
  if (infoPlan == 1) {
    throw const AttachmentDraftException(
      'The selected image dimensions exceed the attachment limit.',
    );
  }
  // Animated images decode every frame (preserved as APNG on encode);
  // stills decode the single frame directly.
  final image_lib.Image? decoded;
  try {
    decoded = infoPlan == 2 ? decoder.decode(bytes) : decoder.decodeFrame(0);
  } on image_lib.ImageException catch (error) {
    if (error.message.contains('pixels')) {
      throw const AttachmentDraftException(
        'The selected image dimensions exceed the attachment limit.',
      );
    }
    throw const AttachmentDraftException(
      'The selected JPEG, PNG, or WebP image could not be decoded safely.',
    );
  }
  if (decoded == null) {
    throw const AttachmentDraftException(
      'The selected JPEG, PNG, or WebP image could not be decoded safely.',
    );
  }
  final sanitized = image_lib.bakeOrientation(decoded)
    ..exif.clear()
    ..iccProfile = null
    ..textData = null;
  return format == AttachmentImageFormat.jpeg
      ? image_lib.encodeJpg(sanitized, quality: 85)
      : image_lib.encodePng(sanitized, level: 6);
}

/// True for animated PNG (acTL before IDAT) and animated WebP (ANIM
/// chunk or the VP8X animation flag). Malformed containers return false
/// and fail later in the decoder.
bool _isAnimatedImage(Uint8List bytes, AttachmentImageFormat format) {
  switch (format) {
    case AttachmentImageFormat.jpeg:
      return false;
    case AttachmentImageFormat.png:
      var offset = 8;
      while (offset + 8 <= bytes.length) {
        final length =
            (bytes[offset] << 24) |
            (bytes[offset + 1] << 16) |
            (bytes[offset + 2] << 8) |
            bytes[offset + 3];
        final type = String.fromCharCodes(
          bytes.sublist(offset + 4, offset + 8),
        );
        if (type == 'acTL') return true;
        if (type == 'IDAT' || length < 0) return false;
        offset += 12 + length;
      }
      return false;
    case AttachmentImageFormat.webp:
      if (bytes.length >= 21 &&
          String.fromCharCodes(bytes.sublist(12, 16)) == 'VP8X' &&
          bytes[20] & 0x02 != 0) {
        return true;
      }
      var offset = 12;
      while (offset + 8 <= bytes.length) {
        final type = String.fromCharCodes(bytes.sublist(offset, offset + 4));
        if (type == 'ANIM') return true;
        final length =
            bytes[offset + 4] |
            (bytes[offset + 5] << 8) |
            (bytes[offset + 6] << 16) |
            (bytes[offset + 7] << 24);
        if (length < 0) return false;
        offset += 8 + length + (length.isOdd ? 1 : 0);
      }
      return false;
  }
}
