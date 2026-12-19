import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../parked_automotive.dart';
import '../utils/attachment_types.dart';
import '../utils/latest_wins_throttle.dart';

export '../utils/latest_wins_throttle.dart'
    show ThrottleDisposedException, ThrottleOutcome, ThrottleResult;
import 'attachment_video_file_ownership.dart';
import 'remote_files_client.dart' show maxAttachmentDownloadBytes;

export '../utils/attachment_types.dart' show attachmentIsVideo;

/// Whether this build can play inline video previews. video_player has no
/// Linux implementation, so Linux falls through to save or share like PDF.
bool attachmentVideoPreviewSupported({TargetPlatform? platform, bool? isWeb}) {
  if (isWeb ?? kIsWeb) return false;
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    TargetPlatform.linux || TargetPlatform.fuchsia => false,
  };
}

/// Staging was cancelled by its owner (session close) before the
/// source finished. The staging directory is already cleaned up;
/// this is not a codec/format failure.
final class StagingCancelledException implements Exception {
  const StagingCancelledException();
  @override
  String toString() => 'Staging cancelled';
}

/// The one file/directory owned by a preview. Implementations must make close
/// idempotent; a fake can provide an inert File without doing widget-test I/O.
abstract interface class AttachmentVideoFile {
  File get file;
  Future<void> close();
}

/// Stages already-authorised, bounded bytes in app-private temporary storage.
/// No gateway path, original filename, URL or credentials enter this boundary.
class AttachmentVideoFileStore {
  const AttachmentVideoFileStore({
    this.temporaryDirectoryProvider = getTemporaryDirectory,
  });

  final Future<Directory> Function() temporaryDirectoryProvider;

  /// Subclasses may reuse the same native-reader-safe ownership protocol.
  bool acceptsExtension(String extension) => attachmentIsVideo(extension);

  Future<AttachmentVideoFile> stage(Uint8List bytes, String extension) async {
    if (bytes.isEmpty || bytes.length > maxAttachmentDownloadBytes) {
      throw const FormatException('Video exceeds preview bounds');
    }
    if (!acceptsExtension(extension)) {
      throw const FormatException('Unsupported video container');
    }
    // Snapshot before any await: callers cannot change a pending file write.
    final snapshot = Uint8List.fromList(bytes);
    final root = await temporaryDirectoryProvider();
    await AttachmentVideoDirectoryOwner.sweep(root);
    final owner = await AttachmentVideoDirectoryOwner.create(root);
    final owned = _OwnedAttachmentVideoFile(
      owner,
      File('${owner.directory.path}/attachment.${extension.toLowerCase()}'),
    );
    try {
      await owned.file.writeAsBytes(snapshot, flush: true);
      return owned;
    } catch (_) {
      try {
        await owned.close();
      } catch (_) {
        // Preserve the staging error; never widen cleanup to the cache root.
      }
      rethrow;
    }
  }

  /// Stream variant of [stage]: same owner directory, naming and
  /// [maxAttachmentDownloadBytes] cap, but the bytes never sit in memory
  /// whole. The extension is validated before the source is listened to.
  /// Chunks are counted as they pass; exceeding the cap (or an empty
  /// stream) aborts, deletes only this staging directory, and rethrows
  /// the original error. The sink is flushed and closed before the file
  /// is handed to a native player.
  ///
  /// [cancelled], when it completes, aborts staging at every stage:
  /// while resolving/sweeping/creating the staging directory (a hung
  /// provider or filesystem step must not hold session close, which
  /// joins opening, forever) and while draining a stuck source (the
  /// source subscription is cancelled). Only this staging directory
  /// is deleted and [StagingCancelledException] is thrown; a
  /// [cancelled] future that itself errors propagates that error
  /// honestly instead of becoming an unhandled async error. A
  /// directory created after cancellation won the race is closed
  /// before any native reader exists, so cancellation never deletes
  /// a file a native reader already owns: it only acts before
  /// handover. The source is not listened to until the staging
  /// directory is ready.
  Future<AttachmentVideoFile> stageStream(
    Stream<List<int>> source,
    String extension, {
    Future<void>? cancelled,
  }) async {
    if (!acceptsExtension(extension)) {
      throw const FormatException('Unsupported video container');
    }
    final root = await _awaitCancellable(
      temporaryDirectoryProvider(),
      cancelled,
    );
    await _awaitCancellable(
      AttachmentVideoDirectoryOwner.sweep(root),
      cancelled,
    );
    final owner = await _awaitCancellable(
      AttachmentVideoDirectoryOwner.create(root),
      cancelled,
      // Created after cancellation won: no reader was handed the
      // file, so closing our own owner directory is safe.
      onAbandoned: (owner) =>
          unawaited(owner.close().catchError((Object _) {})),
    );
    final owned = _OwnedAttachmentVideoFile(
      owner,
      File('${owner.directory.path}/attachment.${extension.toLowerCase()}'),
    );
    final sink = owned.file.openWrite();
    var total = 0;
    try {
      // addStream applies sink backpressure to the source; the counting
      // map aborts the subscription the moment the cap is exceeded.
      // The cancel gate forwards with pause/resume so backpressure
      // still reaches the real source.
      await sink.addStream(
        _cancellable(source, cancelled).map((chunk) {
          total += chunk.length;
          if (total > maxAttachmentDownloadBytes) {
            throw const FormatException('Video exceeds preview bounds');
          }
          return chunk;
        }),
      );
      if (total == 0) {
        throw const FormatException('Video exceeds preview bounds');
      }
      await sink.flush();
      await sink.close();
      return owned;
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {
        // Preserve the staging error.
      }
      try {
        await owned.close();
      } catch (_) {
        // Preserve the staging error; never widen cleanup to the cache root.
      }
      rethrow;
    }
  }
}

/// Races [future] against [cancelled]: cancellation (or its error)
/// wins honestly, and a late value is handed to [onAbandoned] for
/// cleanup instead of leaking; a late error is swallowed only
/// because cancellation already reported the outcome.
Future<T> _awaitCancellable<T>(
  Future<T> future,
  Future<void>? cancelled, {
  void Function(T value)? onAbandoned,
}) {
  if (cancelled == null) return future;
  final completer = Completer<T>();
  var done = false;
  unawaited(
    future.then<void>(
      (value) {
        if (done) {
          onAbandoned?.call(value);
          return;
        }
        done = true;
        completer.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (done) return;
        done = true;
        completer.completeError(error, stack);
      },
    ),
  );
  unawaited(
    cancelled.then<void>(
      (_) {
        if (done) return;
        done = true;
        completer.completeError(const StagingCancelledException());
      },
      onError: (Object error, StackTrace stack) {
        if (done) return;
        done = true;
        completer.completeError(error, stack);
      },
    ),
  );
  return completer.future;
}

/// Forwards [source] until [cancelled] completes, then cancels the
/// source subscription and errors with [StagingCancelledException]
/// (or with [cancelled]'s own error, propagated honestly).
/// Pause/resume (sink backpressure) is forwarded to the source.
Stream<List<int>> _cancellable(
  Stream<List<int>> source,
  Future<void>? cancelled,
) {
  if (cancelled == null) return source;
  late StreamController<List<int>> controller;
  StreamSubscription<List<int>>? subscription;
  var done = false;
  controller = StreamController<List<int>>(
    onListen: () {
      subscription = source.listen(
        controller.add,
        onError: (Object error, StackTrace stack) {
          if (done) return;
          done = true;
          controller.addError(error, stack);
          unawaited(controller.close());
        },
        onDone: () {
          if (done) return;
          done = true;
          unawaited(controller.close());
        },
      );
      unawaited(
        cancelled.then<void>(
          (_) {
            if (done) return;
            done = true;
            unawaited(subscription?.cancel());
            controller.addError(const StagingCancelledException());
            unawaited(controller.close());
          },
          onError: (Object error, StackTrace stack) {
            if (done) return;
            done = true;
            unawaited(subscription?.cancel());
            controller.addError(error, stack);
            unawaited(controller.close());
          },
        ),
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () async {
      done = true;
      await subscription?.cancel();
    },
  );
  return controller.stream;
}

class _OwnedAttachmentVideoFile implements AttachmentVideoFile {
  _OwnedAttachmentVideoFile(this._owner, this.file);

  final AttachmentVideoDirectoryOwner _owner;
  @override
  final File file;
  Future<void>? _closing;

  @override
  Future<void> close() => _closing ??= _delete();

  Future<void> _delete() => _owner.close();
}

/// Single-use ownership of staging, native creation, commands and teardown.
/// Close revokes commands synchronously, then joins outstanding writes/commands
/// before disposing the player and deleting only its owned temporary directory.
class AttachmentVideoSession {
  AttachmentVideoSession({this.fileStore = const AttachmentVideoFileStore()});

  final AttachmentVideoFileStore fileStore;
  AttachmentVideoFile? _file;
  VideoPlayerController? _controller;
  Future<bool>? _opening;
  Future<void>? _initializing;
  Future<void>? _closing;
  Future<void>? _releasing;
  Future<void> _commands = Future<void>.value();
  final _cancelOpening = Completer<void>();
  final _cancelStaging = Completer<void>();
  var _closed = false;
  var _ready = false;
  var _playbackAllowed = false;
  var _playbackEpoch = 0;

  /// Seek coalescing, same contract as the audio session: native seek
  /// runs directly from the throttle executor (never through
  /// [_commands]); pause/play/background drop only an *uncommitted*
  /// pending seek as stale and join a committed flush (scrub end /
  /// semantics step / restore) before their native command, so the
  /// final position always applies first; close disposes the throttle
  /// before the controller. A failed native seek reports
  /// [ThrottleOutcome.failed] and does not kill the session; an
  /// executor that finds the session closed reports disposed, never a
  /// fake applied.
  late final LatestWinsThrottle<Duration> _seekThrottle =
      LatestWinsThrottle<Duration>(
        execute: (position) async {
          final controller = _controller;
          if (_closed || controller == null) {
            throw const ThrottleDisposedException();
          }
          await controller.seekTo(position);
        },
      );

  VideoPlayerController? get controller => _closed ? null : _controller;

  Future<bool> open(Uint8List bytes, String extension) {
    if (isParkedAutomotive) {
      return Future.error(UnsupportedError('Video playback disabled'));
    }
    if (!attachmentVideoPreviewSupported()) {
      return Future<bool>.error(UnsupportedError('Video playback unsupported'));
    }
    if (_closed) {
      return Future<bool>.error(StateError('Video preview is closed'));
    }
    return _opening ??= _prepare(() => fileStore.stage(bytes, extension));
  }

  /// Stream variant of [open]: staging writes straight to disk under the
  /// same cap, so a gateway/local source never materializes whole in
  /// memory. [source] is only invoked once opening actually starts.
  Future<bool> openStream(
    Stream<List<int>> Function() source,
    String extension,
  ) {
    if (isParkedAutomotive) {
      return Future.error(UnsupportedError('Video playback disabled'));
    }
    if (!attachmentVideoPreviewSupported()) {
      return Future<bool>.error(UnsupportedError('Video playback unsupported'));
    }
    if (_closed) {
      return Future<bool>.error(StateError('Video preview is closed'));
    }
    return _opening ??= _prepare(
      () => fileStore.stageStream(
        source(),
        extension,
        cancelled: _cancelStaging.future,
      ),
    );
  }

  Future<bool> _prepare(Future<AttachmentVideoFile> Function() stageIt) async {
    var failed = false;
    try {
      _file = await stageIt();
      if (_closed) return false;
      final controller = _controller = VideoPlayerController.file(
        _file!.file,
        httpHeaders: const <String, String>{},
        // We own lifecycle gating, including inactive/covered routes. The
        // plugin's lifecycle observer automatically resumes on foregrounding,
        // which would violate explicit-play-only playback. In 2.11.1 this
        // option suppresses that observer; it does not start background audio.
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
      );
      _initializing = controller.initialize();
      await Future.any<void>([_initializing!, _cancelOpening.future]);
      if (_closed) return false;
      if (!controller.value.isInitialized || controller.value.hasError) {
        throw const FormatException('Video could not be initialized');
      }
      _ready = true;
      return true;
    } catch (_) {
      failed = true;
      _revoke();
      rethrow;
    } finally {
      if (_closed) {
        final releasing = _releaseResources();
        if (failed) {
          // The opening caller owns the original codec/staging failure. Cleanup
          // can fail or remain pending; close still joins its exact outcome.
          unawaited(
            releasing.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          );
        } else {
          await releasing;
        }
      }
    }
  }

  /// Re-enabling never resumes playback. Suspending also revokes a play/replay
  /// accepted before a held seek or native play command finished.
  Future<void> setPlaybackAllowed(bool allowed) {
    if (_closed || allowed == _playbackAllowed) return Future<void>.value();
    _playbackAllowed = allowed;
    if (allowed) return Future<void>.value();
    _playbackEpoch++;
    return pause();
  }

  Future<void> play() {
    // A tap accepted while hidden must not become playable merely because a
    // queued command starts after a later foreground transition.
    if (_closed || !_ready || !_playbackAllowed) return Future<void>.value();
    _seekThrottle.cancelPending();
    final epoch = _playbackEpoch;
    return _enqueue(() async {
      await _seekThrottle.joinCommitted();
      final controller = _controller!;
      if (!_canPlay(epoch) || controller.value.duration <= Duration.zero) {
        return;
      }
      if (controller.value.isCompleted ||
          controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
        if (!_canPlay(epoch)) return;
      }
      // Do not enter video_player's own asynchronous auto-replay seek: it
      // cannot be revoked if the route/app is suspended during that await.
      if (controller.value.position >= controller.value.duration ||
          controller.value.isPlaying) {
        return;
      }
      await controller.play();
      // video_player can finish a held play after suspension. Join and pause
      // it before close can dispose its timer/native player.
      if (!_canPlay(epoch)) await controller.pause();
    });
  }

  bool _canPlay(int epoch) =>
      !_closed && _playbackAllowed && epoch == _playbackEpoch;

  Future<void> pause() {
    _seekThrottle.cancelPending();
    return _enqueue(() async {
      await _seekThrottle.joinCommitted();
      await _controller!.pause();
    });
  }

  /// Throttled latest-wins seek, clamped to [0, duration] when the
  /// duration is known. Never throws for a native seek failure: the
  /// outcome reports it and the session survives. [flush] makes this a
  /// barrier (restore position, scrub end, semantics step).
  Future<ThrottleResult> seekTo(Duration position, {bool flush = false}) async {
    if (_closed || !_ready || _controller == null) {
      return const ThrottleResult(ThrottleOutcome.disposed);
    }
    final duration = _controller!.value.duration;
    var clamped = position < Duration.zero ? Duration.zero : position;
    if (duration > Duration.zero && clamped > duration) clamped = duration;
    // A flush seek is committed at submit time: no later pause/play/
    // background intent may drop it before it applies.
    final result = _seekThrottle.submit(clamped, committed: flush);
    if (flush) await _seekThrottle.flush();
    return result;
  }

  /// Drop an uncommitted pending seek (scrub cancelled). A committed
  /// final position is never dropped here.
  void cancelPendingSeek() => _seekThrottle.cancelPending();

  Future<void> setMuted(bool muted) =>
      _enqueue(() => _controller!.setVolume(muted ? 0 : 1));

  Future<void> setPlaybackSpeed(double speed) =>
      _enqueue(() => _controller!.setPlaybackSpeed(speed));

  Future<void> _enqueue(Future<void> Function() action) {
    if (_closed || !_ready) return Future<void>.value();
    final command = _commands.then((_) async {
      if (_closed) return;
      await action();
    });
    // Keep teardown joinable even when the UI handles a failed command.
    _commands = command.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return command;
  }

  void _revoke() {
    _closed = true;
    _ready = false;
    _playbackAllowed = false;
    _playbackEpoch++;
    if (!_cancelOpening.isCompleted) _cancelOpening.complete();
    // A stuck staging source must not hold close: abort it; cleanup
    // deletes only the staging directory, before any native reader.
    if (!_cancelStaging.isCompleted) _cancelStaging.complete();
  }

  Future<void> close() {
    _revoke();
    return _closing ??= _finishClose();
  }

  Future<void> _finishClose() async {
    try {
      await _opening;
    } catch (_) {
      // The opening caller owns its playback/staging error.
    }
    await _releaseResources();
  }

  Future<void> _releaseResources() => _releasing ??= _release();

  Future<void> _release() async {
    await _commands;
    // Join/cancel seeks before disposing the controller they target.
    await _seekThrottle.dispose();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        await controller.pause();
      } catch (_) {
        // Still dispose when a native pause fails.
      }
      // If native disposal fails, retain the source: the OS may still own a
      // reader. A rejected release is not proof that deleting it is safe.
      await _disposePlayer(controller);
    }
    final file = _file;
    _file = null;
    await file?.close();
  }

  Future<void> _disposePlayer(VideoPlayerController controller) async {
    // Do not await initialize here: native creation may succeed without ever
    // sending an initialized event. dispose joins creation, not initialization.
    // Only public disposal success proves release. In video_player 2.11.1 a
    // failed create can leave this pending: show the original error promptly,
    // but retain the locked source until process death rather than consulting
    // the plugin's testing-only playerId/private creation state.
    await controller.dispose();
  }
}
