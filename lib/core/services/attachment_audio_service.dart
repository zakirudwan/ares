import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import '../utils/attachment_types.dart';
import '../utils/latest_wins_throttle.dart';

export '../utils/latest_wins_throttle.dart'
    show ThrottleDisposedException, ThrottleOutcome, ThrottleResult;
import 'attachment_video_service.dart';

export 'attachment_video_service.dart' show StagingCancelledException;
import 'remote_files_client.dart' show maxAttachmentDownloadBytes;

import '../../src/rust/api/audio_voice.dart' as rust_av;

/// Rust attachment-audio plan failed/malformed. Fail-loud, fence callers.
final class AttachmentAudioPlanError extends StateError {
  AttachmentAudioPlanError(super.message);
}

int _avCode(int Function() call, int twin, String what) {
  final int code;
  try {
    code = call();
  } on AttachmentAudioPlanError {
    rethrow;
  } catch (_) {
    throw AttachmentAudioPlanError('attachment audio plan failed');
  }
  if (code != twin) throw AttachmentAudioPlanError('$what payload');
  return code;
}

/// Uses the existing locked, app-private staging protocol. Neither gateway
/// paths nor original filenames ever reach a native audio source.
class AttachmentAudioFileStore extends AttachmentVideoFileStore {
  const AttachmentAudioFileStore({super.temporaryDirectoryProvider});

  @override
  bool acceptsExtension(String extension) => attachmentIsAudio(extension);

  /// Only composer-owned cache paths may call this boundary, never remote refs.
  /// Streams the draft cache file into staging (see [stageStream]) so the
  /// whole file is never held in memory; deleting the draft afterwards
  /// cannot delete the staged native source.
  Stream<List<int>> openLocal(String path) => File(path).openRead();

  /// Bounded in-memory snapshot for callers that truly need bytes.
  Future<Uint8List> readLocal(String path) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in File(path).openRead()) {
      final over = builder.length + chunk.length > maxAttachmentDownloadBytes;
      _avCode(
        () => rust_av.audioChunkCode(
          current: builder.length.toDouble(),
          chunk: chunk.length.toDouble(),
          max: maxAttachmentDownloadBytes.toDouble(),
        ),
        over ? 0 : 1,
        'audioChunkCode',
      );
      if (over) {
        throw const FormatException('Audio exceeds preview bounds');
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

AudioPlayer _newAudioPlayer() => AudioPlayer();

/// One immutable audio source lifetime. Closing revokes commands immediately,
/// then joins native initialization and commands before disposal and deletion.
/// An initialization timeout in the UI does NOT grant permission to delete a
/// file still being read by native code.
class AttachmentAudioSession {
  AttachmentAudioSession({
    this.fileStore = const AttachmentAudioFileStore(),
    this.createPlayer = _newAudioPlayer,
  });

  final AttachmentAudioFileStore fileStore;
  final AudioPlayer Function() createPlayer;
  AudioPlayer? _player;
  AttachmentVideoFile? _file;
  Future<bool>? _opening;
  Future<void>? _closing;
  Future<void> _commands = Future<void>.value();
  bool _closed = false;
  bool _allowed = true;
  int _epoch = 0;
  final _cancelStaging = Completer<void>();

  /// Seek coalescing: native seek runs directly from the throttle
  /// executor (never through [_commands], so a drag cannot queue an
  /// unbounded chain). Pause/play/background drop only an *uncommitted*
  /// pending seek as stale and join a committed flush (scrub end /
  /// semantics step) before their native command, so the final
  /// position always applies first; close disposes the throttle
  /// before the player. A failed native seek reports
  /// [ThrottleOutcome.failed] and does not kill the session; an
  /// executor that finds the session closed reports disposed, never a
  /// fake applied.
  late final LatestWinsThrottle<Duration> _seekThrottle =
      LatestWinsThrottle<Duration>(
        execute: (position) async {
          final player = _player;
          if (_closed || player == null) {
            throw const ThrottleDisposedException();
          }
          await player.seek(position);
        },
      );
  static AttachmentAudioSession? _playing;
  static Future<void>? _playTail;
  static int _latestPlayIntent = 0;

  /// Reserve at the user gesture, before a possibly slow file download.
  static int claimPlayIntent() => ++_latestPlayIntent;

  AudioPlayer? get player => _closed ? null : _player;

  Future<bool> open(Future<Uint8List?> Function() bytes, String extension) =>
      _opening ??= _prepare(extension, () async {
        final data = await bytes();
        _avCode(
          () => rust_av.audioDataCode(closed: _closed, hasData: data != null),
          _closed ? 0 : (data == null ? 1 : 2),
          'audioDataCode',
        );
        if (_closed) return null;
        if (data == null) {
          throw const FormatException('Audio unavailable');
        }
        return fileStore.stage(data, extension);
      });

  /// Stream variant of [open] sharing the same preparation: staging
  /// writes straight to disk under the preview cap.
  Future<bool> openStream(
    Stream<List<int>> Function() source,
    String extension,
  ) => _opening ??= _prepare(
    extension,
    () => fileStore.stageStream(
      source(),
      extension,
      cancelled: _cancelStaging.future,
    ),
  );

  Future<bool> _prepare(
    String extension,
    Future<AttachmentVideoFile?> Function() stageIt,
  ) async {
    final isAudio = attachmentIsAudio(extension);
    _avCode(
      () => rust_av.audioOpenCode(closed: _closed, isAudio: isAudio),
      _closed ? 0 : (!isAudio ? 1 : 2),
      'audioOpenCode',
    );
    if (_closed) return false;
    if (!isAudio) {
      throw const FormatException('Unsupported audio container');
    }
    _file = await stageIt();
    if (_closed || _file == null) return false;
    final player = _player = createPlayer();
    await player.setReleaseMode(ReleaseMode.stop);
    if (_closed) return false;
    await player.setSource(DeviceFileSource(_file!.file.path));
    return !_closed;
  }

  Future<void> setAllowed(bool allowed) {
    _avCode(
      () => rust_av.audioAllowedCode(
        closed: _closed,
        allowed: allowed,
        current: _allowed,
      ),
      (_closed || allowed == _allowed) ? 0 : (allowed ? 1 : 2),
      'audioAllowedCode',
    );
    if (_closed || allowed == _allowed) {
      return Future<void>.value();
    }
    if (!allowed) _validateEnqueue();
    _allowed = allowed;
    if (allowed) return Future<void>.value();
    _epoch++;
    return pause();
  }

  Future<void> play({bool replay = false, int? playIntent}) {
    _avCode(
      () => rust_av.audioPlayGateCode(closed: _closed, allowed: _allowed),
      (_closed || !_allowed) ? 0 : 1,
      'audioPlayGateCode',
    );
    if (_closed || !_allowed) {
      return Future<void>.value();
    }
    // An uncommitted pending seek from before this play intent is
    // stale; a committed final position is joined inside the command
    // before resume/replay.
    _seekThrottle.cancelPending();
    final intent = playIntent ?? claimPlayIntent();
    final epoch = _epoch;
    final command = (_playTail ?? Future<void>.value()).then(
      (_) => _enqueue(() async {
        await _seekThrottle.joinCommitted();
        if (!_canPlay(epoch, intent)) return;
        final previous = _playing;
        final prevTwin = (previous == null || identical(previous, this))
            ? 0
            : (previous._closed ? 1 : 2);
        _avCode(
          () => rust_av.audioPreviousCode(
            hasPrev: previous != null,
            identical: identical(previous, this),
            prevClosed: previous?._closed ?? false,
          ),
          prevTwin,
          'audioPreviousCode',
        );
        if (prevTwin != 0 && previous != null) {
          // Do not relinquish the old owner if native pause fails: another
          // claimant must retry that stop rather than overlap an unknown reader.
          if (previous._closed) {
            await previous.close();
          } else {
            await previous.pause();
            // Closing may have revoked that queued pause before it reached
            // native code. Join the old owner, not merely its skipped command.
            if (previous._closed) await previous.close();
          }
        }
        if (!_canPlay(epoch, intent)) return;
        _playing = this;
        if (replay) {
          await _player!.seek(Duration.zero);
          if (!_canPlay(epoch, intent) || !identical(_playing, this)) return;
        }
        await _player!.resume();
        if (!_canPlay(epoch, intent) || !identical(_playing, this)) {
          await _player!.pause();
        }
      }),
    );
    final settled = command.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _playTail = settled;
    unawaited(
      settled.then((_) {
        if (identical(_playTail, settled)) _playTail = null;
      }),
    );
    return command;
  }

  bool _canPlay(int epoch, int intent) {
    final twin =
        !_closed && _allowed && epoch == _epoch && intent == _latestPlayIntent;
    _avCode(
      () => rust_av.audioCanPlayCode(
        closed: _closed,
        allowed: _allowed,
        epochEq: epoch == _epoch,
        intentEq: intent == _latestPlayIntent,
      ),
      twin ? 1 : 0,
      'audioCanPlayCode',
    );
    return twin;
  }

  void _validateEnqueue() {
    _avCode(
      () =>
          rust_av.audioEnqueueCode(closed: _closed, hasPlayer: _player != null),
      (_closed || _player == null) ? 0 : 1,
      'audioEnqueueCode',
    );
  }

  Future<void> pause() {
    _validateEnqueue();
    _epoch++;
    _seekThrottle.cancelPending();
    return _enqueue(() async {
      await _seekThrottle.joinCommitted();
      await _player!.pause();
    });
  }

  /// Throttled latest-wins seek. Negative positions clamp to zero; the
  /// widget clamps the fraction to the known duration. Never throws for
  /// a native seek failure: the outcome reports it and the session (and
  /// its previous position) survives. [flush] makes this a barrier
  /// (scrub end / semantics step): the value is applied before return
  /// unless superseded or the session closed meanwhile.
  Future<ThrottleResult> seek(Duration position, {bool flush = false}) async {
    if (_closed || _player == null) {
      return const ThrottleResult(ThrottleOutcome.disposed);
    }
    final clamped = position < Duration.zero ? Duration.zero : position;
    // A flush seek is committed at submit time: no later pause/play/
    // background intent may drop it before it applies.
    final result = _seekThrottle.submit(clamped, committed: flush);
    if (flush) await _seekThrottle.flush();
    return result;
  }

  /// Drop an uncommitted pending seek (scrub cancelled). A committed
  /// final position is never dropped here.
  void cancelPendingSeek() => _seekThrottle.cancelPending();

  Future<void> _enqueue(Future<void> Function() action) {
    _avCode(
      () =>
          rust_av.audioEnqueueCode(closed: _closed, hasPlayer: _player != null),
      (_closed || _player == null) ? 0 : 1,
      'audioEnqueueCode',
    );
    if (_closed || _player == null) {
      return Future<void>.value();
    }
    final command = _commands.then((_) async {
      if (!_closed) await action();
    });
    _commands = command.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return command;
  }

  Future<void> close() {
    _closed = true;
    _epoch++;
    // Abort a stuck staging source so close cannot hang joining it.
    if (!_cancelStaging.isCompleted) _cancelStaging.complete();
    return _closing ??= _release();
  }

  Future<void> _release() async {
    try {
      await _opening;
    } catch (_) {
      // The initiating UI owns the sanitized loading/codec error.
    }
    await _commands;
    // Join/cancel seeks before disposing the player they target.
    await _seekThrottle.dispose();
    final player = _player;
    if (player != null) {
      try {
        await player.pause();
      } catch (_) {
        // Native disposal must still be attempted when pause fails.
      }
      await player.dispose(); // Retain the locked file if disposal fails.
      _player = null;
    }
    if (identical(_playing, this)) _playing = null;
    await _file?.close();
    _file = null;
  }
}
