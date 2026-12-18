import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        TargetPlatform,
        defaultTargetPlatform,
        visibleForTesting;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../utils/media_byte_lru.dart';
import '../utils/media_tags.dart';
import 'connection_manager.dart' show DownloadSizeLimitException;
import 'remote_files_client.dart';
import '../../src/rust/api/voice_attachment.dart' as rust_va;

final class _VaPlanError extends StateError {
  _VaPlanError(super.message);
}

T _va<T>(T Function() f) {
  try {
    return f();
  } on _VaPlanError {
    rethrow;
  } catch (e) {
    throw _VaPlanError('attachment_controller.dart plan failed: $e');
  }
}

enum AttachmentFeedback {
  /// Over the in-memory preview budget; Save/Share can still stream it.
  downloadedTooLarge,

  /// Over [maxLargeAttachmentBytes] (1 GiB); only the dashboard can fetch it.
  overPhoneLimit,
  downloadFailed,
  saved,
  saveCancelled,
  saveFailed,
  shareFailed,
}

typedef AttachmentShareHandler =
    Future<void> Function({
      required Uint8List bytes,
      required MediaTagRef ref,
      required bool Function() isCurrent,
    });

typedef AttachmentFileShareHandler =
    Future<void> Function({
      required File file,
      required MediaTagRef ref,
      required bool Function() isCurrent,
    });

typedef AttachmentFileSaveHandler =
    Future<String?> Function({required File file, required MediaTagRef ref});

/// One immutable remote-file ownership scope, shared by a card and its popup.
/// The factory must create a client owned by this scope, not a shared client.
/// A different source/ref gets a new controller; no pending action can borrow
/// the replacement's filename, cached bytes or credentials.
class AttachmentController extends ChangeNotifier {
  /// Total retained preview bytes across all controllers. Individual
  /// downloads are already capped at [maxAttachmentDownloadBytes]; this
  /// bounds how many of them stay resident at once. It is a soft cap
  /// for pinned work: bytes pinned by a live dialog/save/share may
  /// hold retention over budget until unpinned, and a same-path fetch
  /// that cannot replace a pinned predecessor keeps its bytes
  /// unretained (outside the budget) until that controller is done.
  /// Unpinned retention never exceeds the cap.
  static const retainedBytesCapacity = 64 * 1024 * 1024;

  /// Retention registry keyed by (authority, path): the files-client
  /// factory identity is the authority scope, so the same path under a
  /// different connection never shares or evicts another scope's bytes.
  /// Pins are owned per controller: two controllers for the same
  /// factory+path can never evict, replace, or unpin each other's
  /// pinned bytes.
  static final MediaByteLru<(Object, String), AttachmentController> _retention =
      MediaByteLru(
        capacityBytes: retainedBytesCapacity,
        onEvict: (_, controller) => controller._evictRetainedBytes(),
      );

  (Object, String) get _retentionKey => (filesClient, ref.path);

  /// Pin retained bytes while a dialog/save/share/staging action uses
  /// them. Refcounted; may be taken before the download lands.
  var _ownPins = 0;

  void pinBytes() {
    _ownPins++;
    _retention.pin(_retentionKey, owner: this);
  }

  void unpinBytes() {
    if (_ownPins == 0) return;
    _ownPins--;
    _retention.unpin(_retentionKey, owner: this);
  }

  AttachmentController({
    required this.ref,
    required this.filesClient,
    this.isOwnerCurrent,
    AttachmentShareHandler? shareHandler,
    AttachmentFileShareHandler? fileShareHandler,
    this._fileSaveHandler,
  }) : _shareHandler = shareHandler ?? shareAttachmentBytes,
       _fileShareHandler = fileShareHandler ?? shareAttachmentFile;

  final MediaTagRef ref;
  final RemoteFilesDataSource Function() filesClient;
  final bool Function()? isOwnerCurrent;
  final AttachmentShareHandler _shareHandler;
  final AttachmentFileShareHandler _fileShareHandler;
  final AttachmentFileSaveHandler? _fileSaveHandler;
  Uint8List? _bytes;
  // Deliveries over the in-memory preview budget stream to this cache file
  // (up to [maxLargeAttachmentBytes]) for Save and Share.
  File? _largeFile;
  Directory? _largeDirectory;
  Future<File?>? _largeDownload;
  int? _largeReceived;
  int? _largeTotal;
  Completer<Uint8List?>? _download;
  RemoteFilesClient? _activeClient;
  var _generation = 0;
  var _active = true;
  var _acting = false;
  AttachmentFeedback? _feedback;
  Object? lastError;
  var _evictNotifyScheduled = false;

  void _evictRetainedBytes() {
    if (_bytes == null) return;
    _bytes = null;
    // Coalesce: one microtask notify per controller, never synchronous
    // inside another controller's download completion.
    if (_evictNotifyScheduled) return;
    _evictNotifyScheduled = true;
    scheduleMicrotask(() {
      _evictNotifyScheduled = false;
      if (_active) notifyListeners();
    });
  }

  Uint8List? get bytes => _bytes;
  bool get active => _active && (isOwnerCurrent?.call() ?? true);
  bool get loading => _download != null;
  bool get acting => _acting;
  AttachmentFeedback? get feedback => _feedback;

  /// 0..1 while a large delivery streams to disk with a known length.
  double? get largeProgress {
    final received = _largeReceived, total = _largeTotal;
    final plan = _va(
      () => rust_va.attProgressPlan(
        hasDownload: _largeDownload != null,
        hasReceived: received != null,
        received: (received ?? 0).toDouble(),
        hasTotal: total != null,
        total: (total ?? 0).toDouble(),
      ),
    );
    if (plan.isEmpty ||
        plan.first < 0 ||
        plan.first > 1 ||
        (plan.first == 1 && plan.length < 2)) {
      throw _VaPlanError('progress plan invalid');
    }
    return plan.first == 1 ? plan[1] : null;
  }

  /// Bytes received so far by a large delivery, for an unknown-length label.
  int? get largeReceived => _largeDownload == null ? null : _largeReceived;
  bool get streamingLarge => _largeDownload != null;
  bool _current(int generation) => active && generation == _generation;

  Future<Uint8List?> ensureBytes() {
    final code = _va(
      () => rust_va.attEnsureCode(
        active: active,
        hasBytes: _bytes != null,
        hasDownload: _download != null,
      ),
    );
    if (code == 0) return Future.value();
    if (code == 1) {
      if (_bytes case final bytes?) {
        if (identical(_retention.peek(_retentionKey), this)) {
          _retention.get(_retentionKey);
        }
        return Future.value(bytes);
      }
    }
    if (code == 2) {
      if (_download case final download?) return download.future;
    }
    final download = Completer<Uint8List?>();
    _download = download;
    _feedback = null;
    lastError = null;
    notifyListeners();
    // Start the transfer in the tap's stack, not after a route transition.
    unawaited(_fetch(_generation, download));
    return download.future;
  }

  Future<void> _fetch(int generation, Completer<Uint8List?> download) async {
    Uint8List? bytes;
    RemoteFilesDataSource? client;
    try {
      client = filesClient();
      if (client is RemoteFilesClient) _activeClient = client;
      final result = await client.download(ref.path);
      if (!_current(generation)) return;
      // The real client caps the streaming response. This second check also
      // protects previews/native rendering from custom data sources.
      if ((_va(
            () => rust_va.attFetchResultCode(
              length: result.bytes.length.toDouble(),
              maxBytes: maxAttachmentDownloadBytes.toDouble(),
            ),
          )) ==
          1) {
        _feedback = AttachmentFeedback.downloadedTooLarge;
      } else {
        bytes = _bytes = result.bytes;
        final replaced = _retention.peek(_retentionKey);
        // Retain first: when a same-path predecessor is pinned by a
        // live dialog, put refuses and the predecessor's bytes+pin
        // stay intact; this controller keeps its bytes unretained
        // (soft cap) instead of evicting the dialog. Only a retained
        // replacement retires the predecessor it replaced.
        final retained = _retention.put(
          _retentionKey,
          this,
          result.bytes.length,
          owner: this,
        );
        if (retained && replaced != null && !identical(replaced, this)) {
          replaced._evictRetainedBytes();
        }
      }
    } on _VaPlanError {
      rethrow;
    } catch (error) {
      if (!_current(generation)) return;
      lastError = error;
      _feedback =
          AttachmentFeedback.values[_va(
            () => rust_va.attErrorFeedbackCode(
              kind: 0,
              isSizeLimit: error is DownloadSizeLimitException,
            ),
          )];
    } finally {
      if (client is RemoteFilesClient && identical(_activeClient, client)) {
        _activeClient = null;
        client.close();
      }
      if (_current(generation) && identical(_download, download)) {
        _download = null;
        notifyListeners();
      }
      if (!download.isCompleted) download.complete(bytes);
    }
  }

  /// The in-memory budget refused this delivery, but the source can stream it.
  bool _shouldStreamLarge() =>
      (_va(
        () => rust_va.attShouldStreamCode(
          hasBytes: _bytes != null,
          feedbackIsTooLarge:
              _feedback == AttachmentFeedback.downloadedTooLarge,
          errorIsSizeLimit: lastError is DownloadSizeLimitException,
        ),
      )) ==
      1;

  Future<File?> _ensureLargeFile(int generation, {int? maxBytes}) {
    if ((_va(() => rust_va.attEnsureLargeCode(hasFile: _largeFile != null))) ==
        1) {
      if (_largeFile case final file?) return Future.value(file);
    }
    return _largeDownload ??= _streamLarge(generation, maxBytes: maxBytes);
  }

  Future<File?> _streamLarge(int generation, {int? maxBytes}) async {
    RemoteFilesDataSource? client;
    Directory? directory;
    var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      client = filesClient();
      if (client is! RemoteFileStreamingSource) return null;
      final root = await getTemporaryDirectory();
      if (!_current(generation)) return null;
      directory = await root.createTemp('hermes-attachment-large-');
      final file = File('${directory.path}/${_safeFilename(ref.filename)}');
      _largeReceived = 0;
      _largeTotal = null;
      _feedback = null;
      lastError = null;
      notifyListeners();
      final name = await (client as RemoteFileStreamingSource).downloadToFile(
        ref.path,
        file,
        maxBytes: maxBytes,
        isCancelled: () => !_current(generation),
        onProgress: (received, total) {
          if (!_current(generation)) return;
          _largeReceived = received;
          _largeTotal = total;
          final now = DateTime.now();
          if ((_va(
                () => rust_va.attProgressNotifyCode(
                  elapsedMs: now
                      .difference(lastNotify)
                      .inMilliseconds
                      .toDouble(),
                ),
              )) ==
              1) {
            lastNotify = now;
            notifyListeners();
          }
        },
      );
      if ((_va(
            () => rust_va.attStreamFinishCode(
              current: _current(generation),
              hasName: name != null,
            ),
          )) ==
          1) {
        await _deleteDirectory(directory);
        return null;
      }
      _largeDirectory = directory;
      return _largeFile = file;
    } on _VaPlanError {
      if (directory != null) await _deleteDirectory(directory);
      rethrow;
    } catch (error) {
      if (directory != null) await _deleteDirectory(directory);
      if (!_current(generation)) return null;
      lastError = error;
      _feedback =
          AttachmentFeedback.values[_va(
            () => rust_va.attErrorFeedbackCode(
              kind: 1,
              isSizeLimit: error is DownloadSizeLimitException,
            ),
          )];
      return null;
    } finally {
      if (client is RemoteFilesClient) client.close();
      if (_current(generation)) {
        _largeDownload = null;
        _largeReceived = null;
        _largeTotal = null;
        notifyListeners();
      }
    }
  }

  Future<void> save({
    required String dialogTitle,
    bool Function()? isOwnerCurrent,
  }) async {
    if ((_va(
          () => rust_va.attActionGateCode(activeFlag: _active, acting: _acting),
        )) ==
        0) {
      return;
    }
    final generation = _generation;
    bool current() => _current(generation) && (isOwnerCurrent?.call() ?? true);
    if (!current()) return;
    _acting = true;
    _feedback = null;
    notifyListeners();
    pinBytes();
    try {
      final bytes = await ensureBytes();
      if (!current()) return;
      if (bytes == null) {
        if (!_shouldStreamLarge()) return;
        // iOS has no saver channel and its bytes picker is capped at
        // the preview budget: cap the stream itself at 25 MiB so a
        // 1 GiB delivery is refused early, not downloaded then
        // rejected. Other platforms stream the full 1 GiB budget.
        final file = await _ensureLargeFile(
          generation,
          maxBytes: defaultTargetPlatform == TargetPlatform.iOS
              ? maxAttachmentDownloadBytes
              : null,
        );
        if (!current() || file == null) return;
        final handler =
            _fileSaveHandler ??
            ({required file, required ref}) => saveAttachmentFile(
              file: file,
              ref: ref,
              dialogTitle: dialogTitle,
            );
        final destination = await handler(file: file, ref: ref);
        if (!current()) return;
        _feedback =
            AttachmentFeedback.values[_va(
              () => rust_va.attSaveFeedbackCode(
                hasDestination: destination != null,
                destinationEmpty: destination?.isEmpty ?? false,
              ),
            )];
        return;
      }
      // file_picker 10.3.3 writes these bytes (including on mobile). It is NOT
      // just a destination-path picker, and a null destination means Cancel.
      final destination = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: ref.filename,
        type: FileType.any,
        bytes: bytes,
      );
      if (!current()) return;
      _feedback =
          AttachmentFeedback.values[_va(
            () => rust_va.attSaveFeedbackCode(
              hasDestination: destination != null,
              destinationEmpty: destination?.isEmpty ?? false,
            ),
          )];
    } on _VaPlanError {
      rethrow;
    } catch (error) {
      if (!current()) return;
      lastError = error;
      // The saver refusing an over-cap file (iOS) is the honest
      // too-large feedback, not a generic save failure.
      _feedback = error is DownloadSizeLimitException
          ? AttachmentFeedback.overPhoneLimit
          : AttachmentFeedback.saveFailed;
    } finally {
      unpinBytes();
      if (_current(generation)) {
        _acting = false;
        notifyListeners();
      }
    }
  }

  Future<void> share({bool Function()? isOwnerCurrent}) async {
    if ((_va(
          () => rust_va.attActionGateCode(activeFlag: _active, acting: _acting),
        )) ==
        0) {
      return;
    }
    final generation = _generation;
    bool current() => _current(generation) && (isOwnerCurrent?.call() ?? true);
    if (!current()) return;
    _acting = true;
    _feedback = null;
    notifyListeners();
    pinBytes();
    try {
      final bytes = await ensureBytes();
      if (!current()) return;
      if (bytes == null) {
        if (!_shouldStreamLarge()) return;
        final file = await _ensureLargeFile(generation);
        if (!current() || file == null) return;
        await _fileShareHandler(file: file, ref: ref, isCurrent: current);
        return;
      }
      await _shareHandler(bytes: bytes, ref: ref, isCurrent: current);
      if (!current()) return;
    } on _VaPlanError {
      rethrow;
    } catch (error) {
      if (!current()) return;
      lastError = error;
      _feedback = AttachmentFeedback.shareFailed;
    } finally {
      unpinBytes();
      if (_current(generation)) {
        _acting = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    // Fence plain: dispose is idempotent; a second call must not reach
    // ChangeNotifier.dispose again.
    if (!_active) return;
    _active = false;
    _generation++;
    final client = _activeClient;
    _activeClient = null;
    try {
      client?.close();
    } catch (_) {}
    final download = _download;
    _download = null;
    if (download != null && !download.isCompleted) download.complete(null);
    _bytes = null;
    while (_ownPins > 0) {
      unpinBytes();
    }
    if (identical(_retention.peek(_retentionKey), this)) {
      // Owner-scoped: disposing this controller never drops another
      // controller's pin on the same factory+path.
      _retention.remove(_retentionKey, owner: this);
    }
    _largeFile = null;
    _largeDownload = null;
    final directory = _largeDirectory;
    _largeDirectory = null;
    if (directory != null) unawaited(_deleteDirectory(directory));
    super.dispose();
  }
}

/// Share only downloaded bytes, never a gateway path on the phone filesystem.
/// Own a unique private directory; never prune another live share's files.
Future<void> shareAttachmentBytes({
  required Uint8List bytes,
  required MediaTagRef ref,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return;
  final root = await getTemporaryDirectory();
  if (!isCurrent()) return;
  final directory = await root.createTemp('hermes-attachment-share-');
  try {
    if (!isCurrent()) return;
    final file = File('${directory.path}/${_safeFilename(ref.filename)}');
    await file.writeAsBytes(bytes, flush: true);
    if (!isCurrent()) return;
    await SharePlus.instance.share(
      ShareParams(
        subject: ref.filename,
        files: [XFile(file.path, mimeType: attachmentMimeType(ref.extension))],
      ),
    );
    if (!isCurrent()) return;
  } finally {
    // Android share_plus copies the input into its own provider cache before
    // handing it to another app. Delete only our own staging directory.
    try {
      await directory.delete(recursive: true);
    } catch (_) {
      // Cache cleanup must not disguise an otherwise successful share.
    }
  }
}

String _safeFilename(String name) =>
    _va(() => rust_va.attSafeFilename(name: name));

Future<void> _deleteDirectory(Directory directory) async {
  try {
    if (await directory.exists()) await directory.delete(recursive: true);
  } catch (_) {
    // Cache cleanup is best effort; the OS also trims the cache directory.
  }
}

/// Share a large delivery already streamed to this app's cache.
Future<void> shareAttachmentFile({
  required File file,
  required MediaTagRef ref,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return;
  await SharePlus.instance.share(
    ShareParams(
      subject: ref.filename,
      files: [XFile(file.path, mimeType: attachmentMimeType(ref.extension))],
    ),
  );
}

const _attachmentSaveChannel = MethodChannel(
  'com.hermesagent.hermes_android/attachment_save',
);

/// Destination picker seam for tests: returns the chosen path/URI, or
/// null on Cancel. [bytes] non-null means the picker writes them.
typedef SaveDestinationPicker =
    Future<String?> Function({
      required String dialogTitle,
      required String fileName,
      Uint8List? bytes,
    });

Future<String?> _pickSaveDestination({
  required String dialogTitle,
  required String fileName,
  Uint8List? bytes,
}) => FilePicker.saveFile(
  dialogTitle: dialogTitle,
  fileName: fileName,
  type: FileType.any,
  bytes: bytes,
);

/// Ask the platform for a destination and stream-copy the cached file
/// into it, so a 1 GiB delivery is never held in memory. Null means
/// Cancel. This is the ONE saver shared by the attachment controller
/// and FilesScreen:
///
/// - Android/Windows: the platform channel stream-copies.
/// - Desktop {macOS, Linux, Windows} (channel missing): a
///   destination-path picker, then a Dart stream copy via
///   [copyFileAtomically] — the previous file at the destination
///   survives any mid-copy error/cancel (except the macOS sandbox
///   direct-copy fallback documented there).
/// - iOS (channel missing): only a file within the 25 MiB preview
///   budget may go through the bytes picker; larger files are
///   refused with [tooLargeMessage] as a [StateError] when the
///   caller supplies a localized message, else
///   [DownloadSizeLimitException]. Callers cap the download stream
///   at 25 MiB on iOS so this refusal is early, not after 1 GiB.
/// - Any other platform (Android/Fuchsia) with a missing channel:
///   the [MissingPluginException] is rethrown honestly. The picker
///   there returns a content URI, not a filesystem path, so feeding
///   it to [File] would silently write nowhere useful.
Future<String?> saveCachedFileToDestination({
  required File file,
  required String filename,
  String? mimeType,
  String? dialogTitle,
  String? tooLargeMessage,
  bool Function()? isCancelled,
  @visibleForTesting TargetPlatform? platform,
  @visibleForTesting MethodChannel? channel,
  @visibleForTesting SaveDestinationPicker? pickDestination,
}) async {
  try {
    return await (channel ?? _attachmentSaveChannel)
        .invokeMethod<String>('saveFile', {
          'path': file.path,
          'filename': filename,
          'mimeType': mimeType ?? 'application/octet-stream',
        });
  } on MissingPluginException {
    final picker = pickDestination ?? _pickSaveDestination;
    final title = dialogTitle ?? filename;
    switch (platform ?? defaultTargetPlatform) {
      case TargetPlatform.iOS:
        if (await file.length() > maxAttachmentDownloadBytes) {
          if (tooLargeMessage != null) throw StateError(tooLargeMessage);
          throw const DownloadSizeLimitException();
        }
        return picker(
          dialogTitle: title,
          fileName: filename,
          bytes: await file.readAsBytes(),
        );
      case TargetPlatform.macOS ||
          TargetPlatform.linux ||
          TargetPlatform.windows:
        final destination = await picker(
          dialogTitle: title,
          fileName: filename,
        );
        if (destination == null || destination.isEmpty) return null;
        await copyFileAtomically(file, destination, isCancelled: isCancelled);
        return destination;
      case TargetPlatform.android || TargetPlatform.fuchsia:
        rethrow;
    }
  }
}

/// Stream-copy [source] to [destinationPath] without truncating an
/// existing destination: bytes land in a temp file in the
/// destination directory (sink backpressure via addStream), then an
/// atomic rename swaps it in. A mid-copy error or cancel deletes
/// only the temp file; the previous destination stays byte-for-byte
/// intact and no partial file is left behind. Platforms whose rename
/// cannot replace (Windows) go through a backup swap with restore
/// on failure, after the copy has fully succeeded.
///
/// One honest exception: when creating the temp sibling is refused
/// with a permission error — the macOS sandbox, where NSSavePanel
/// grants access to the chosen file only, not its directory — the
/// copy falls back to streaming directly into the destination.
/// That path is NOT atomic: a mid-copy error/cancel can leave a
/// partial destination, and the error still propagates honestly.
/// Any other temp-creation failure (missing directory, …) rethrows
/// without touching the destination.
Future<void> copyFileAtomically(
  File source,
  String destinationPath, {
  bool Function()? isCancelled,
  @visibleForTesting Future<void> Function(File temp)? createTempFile,
  @visibleForTesting Future<void> Function(File from, String to)? renameFile,
}) async {
  if (isCancelled?.call() == true) throw StateError('Save cancelled');
  final destination = File(destinationPath);
  final directory = destination.parent;
  final suffix =
      '$pid-${DateTime.now().microsecondsSinceEpoch}-'
      '${Random.secure().nextInt(1 << 32)}';
  final temp = File('${directory.path}/.hermes-save-$suffix.tmp');
  Future<void> rename(File from, String to) async {
    if (renameFile != null) return renameFile(from, to);
    await from.rename(to);
  }

  try {
    try {
      if (createTempFile != null) {
        await createTempFile(temp);
      } else {
        await temp.create(exclusive: true);
      }
    } on FileSystemException catch (error) {
      if (!_isPermissionError(error)) rethrow;
      await _copyDirectly(source, destination, isCancelled: isCancelled);
      return;
    }
    final sink = temp.openWrite();
    try {
      await sink.addStream(
        source.openRead().map((chunk) {
          if (isCancelled?.call() == true) {
            throw StateError('Save cancelled');
          }
          return chunk;
        }),
      );
      await sink.flush();
    } finally {
      // addStream closes on error; never mask the copy error.
      try {
        await sink.close();
      } catch (_) {}
    }
    if (isCancelled?.call() == true) throw StateError('Save cancelled');
    try {
      await rename(temp, destinationPath);
    } on FileSystemException {
      if (!await destination.exists()) rethrow;
      // Rename-over-existing unsupported: swap via backup, restoring
      // the old file if the swap itself fails.
      final backup = File('${directory.path}/.hermes-save-$suffix.bak');
      await rename(destination, backup.path);
      try {
        await rename(temp, destinationPath);
      } catch (_) {
        await rename(backup, destinationPath);
        rethrow;
      }
      try {
        await backup.delete();
      } catch (_) {
        // The save succeeded; a stale backup is cleanup, not failure.
      }
    }
  } catch (_) {
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {
      // Preserve the copy error.
    }
    rethrow;
  }
}

/// EPERM/EACCES (POSIX/macOS sandbox) and ERROR_ACCESS_DENIED
/// (Windows): the only temp-creation failures that may fall back to
/// a direct copy into the user-chosen destination file.
bool _isPermissionError(FileSystemException error) {
  final code = error.osError?.errorCode;
  return code == 1 || code == 13 || code == 5;
}

/// Non-atomic fallback for sandboxed destinations (see
/// [copyFileAtomically]): stream straight into [destination] with
/// sink backpressure. A pre-cancelled save never opens (truncates)
/// the destination; a mid-copy error/cancel propagates honestly
/// and may leave a partial file.
Future<void> _copyDirectly(
  File source,
  File destination, {
  bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() == true) throw StateError('Save cancelled');
  final sink = destination.openWrite();
  try {
    await sink.addStream(
      source.openRead().map((chunk) {
        if (isCancelled?.call() == true) {
          throw StateError('Save cancelled');
        }
        return chunk;
      }),
    );
    await sink.flush();
  } finally {
    try {
      await sink.close();
    } catch (_) {}
  }
  if (isCancelled?.call() == true) throw StateError('Save cancelled');
}

/// [saveCachedFileToDestination] for an attachment reference.
Future<String?> saveAttachmentFile({
  required File file,
  required MediaTagRef ref,
  String? dialogTitle,
}) => saveCachedFileToDestination(
  file: file,
  filename: ref.filename,
  mimeType: attachmentMimeType(ref.extension),
  dialogTitle: dialogTitle,
);

// Leave unmapped formats to share_plus's filename-based MIME inference; forcing
// generic binary here would hide compatible image/audio share recipients.
String? attachmentMimeType(String extension) {
  final plan = _va(() => rust_va.attMimePlan(extension_: extension));
  if (plan.isEmpty || (plan.first == '1' && plan.length < 2)) {
    throw _VaPlanError('mime plan invalid');
  }
  return plan.first == '1' ? plan[1] : null;
}
