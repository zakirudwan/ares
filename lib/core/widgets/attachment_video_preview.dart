import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hermes_android/core/l10n/l10n.dart';
import 'package:video_player/video_player.dart';

import '../render/video_playback_memory.dart';
import '../services/attachment_video_file_ownership.dart'
    show VideoOwnerPlanError;
import '../services/attachment_video_service.dart';
import '../utils/attachment_types.dart' show AttachmentTypesPlanError;
import '../utils/seek_catch_up.dart';

import '../../src/rust/api/attachment_video_preview.dart' as rust_avp;

final class _AvpPlanError extends StateError {
  _AvpPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _avpBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _AvpPlanError('attachment_video_preview plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _avpInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _AvpPlanError('attachment_video_preview plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _AvpPlanError(
      'attachment_video_preview plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Plays only the bytes already fetched by an explicit attachment tap. This
/// widget cannot fetch a remote URL, read a gateway path or access credentials.
class AttachmentVideoPreview extends StatefulWidget {
  const AttachmentVideoPreview({
    super.key,
    required this.bytes,
    required this.extension,
    this.filename,
    this.fileStore = const AttachmentVideoFileStore(),
    this.playbackScope,
    this.playbackSource,
  });

  final Uint8List bytes;
  final String extension;

  /// Display name for semantics labels only; null keeps the generic
  /// localized labels. Never used to fetch or stage anything.
  final String? filename;

  /// The chat the video belongs to ([RenderScope.chatKey]) and the source
  /// within it. With both, the position and speed are remembered for that
  /// chat and restored when the player opens again; without, nothing is.
  final String? playbackScope;
  final String? playbackSource;

  /// Per-instance staging seam; widget tests never need real filesystem I/O.
  final AttachmentVideoFileStore fileStore;

  @override
  State<AttachmentVideoPreview> createState() => _AttachmentVideoPreviewState();
}

class _AttachmentVideoPreviewState extends State<AttachmentVideoPreview>
    with WidgetsBindingObserver {
  AttachmentVideoSession? _session;
  VideoPlayerController? _listening;
  Future<void> _cleanup = Future<void>.value();
  var _generation = 0;
  var _loading = true;
  var _failed = false;
  var _foreground = true;
  var _routeCurrent = true;

  /// Local scrub fraction (thumb/label/semantics follow the finger;
  /// native seek is throttled latest-wins in the session). Retained
  /// after scrub end / semantics step until the committed seek
  /// fails/is disposed, or the native position direction-aware
  /// catches up after it applies — applied alone never clears it,
  /// so the thumb never flickers back to the pre-seek position.
  double? _scrubFraction;

  /// Native position fraction when the committed seek was submitted;
  /// the catch-up direction (forward/backward) is judged from it.
  double? _scrubOriginFraction;
  bool _scrubbing = false;
  int _scrubEpoch = 0;

  /// Latest seek submission epoch: only its outcome may change the
  /// seek-failed banner (see audio preview for the stale-banner race).
  int _seekEpoch = 0;

  /// Scrub epoch whose committed seek settled; catch-up release only
  /// after that, with a duration-relative threshold.
  int _settledScrubEpoch = -1;

  /// A native seek failed; the session stays alive at its old position.
  var _seekFailed = false;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    // Plan before attach: initState failure must not leak the observer.
    _foreground = _avpBool(
      () => rust_avp.avpForegroundInit(
        lifecycleIsNull: binding.lifecycleState == null,
        resumed: binding.lifecycleState == AppLifecycleState.resumed,
      ),
    );
    final allowed = _avpBool(
      () => rust_avp.avpPlaybackAllowed(
        foreground: _foreground,
        routeCurrent: _routeCurrent,
      ),
    );
    binding.addObserver(this);
    _start(allowed: allowed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Unlike a global RouteObserver, this also follows PopupRoutes above the
    // preview without requiring changes to the app's Navigator configuration.
    final routeValue = ModalRoute.isCurrentOf(context);
    final bool routeCurrent;
    try {
      routeCurrent = _avpBool(
        () => rust_avp.avpRouteCurrent(
          routePresent: routeValue != null,
          routeValue: routeValue ?? false,
        ),
      );
    } on _AvpPlanError {
      // Plain revoke: covered route must not keep playback permitted
      // just because the route plan failed.
      if (routeValue == false) _routeCurrent = false;
      final session = _session;
      if (session != null && routeValue == false) {
        unawaited(_command(session, () => session.setPlaybackAllowed(false)));
      }
      rethrow;
    } on VideoPlaybackPlanError {
      // Plain revoke: covered route must not keep playback permitted
      // just because the route plan failed.
      if (routeValue == false) _routeCurrent = false;
      final session = _session;
      if (session != null && routeValue == false) {
        unawaited(_command(session, () => session.setPlaybackAllowed(false)));
      }
      rethrow;
    }
    _syncPlaybackPermission(routeCurrent: routeCurrent);
  }

  @override
  void didUpdateWidget(covariant AttachmentVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_avpBool(
      () => rust_avp.avpRestartNeeded(
        bytesIdentical: identical(oldWidget.bytes, widget.bytes),
        extensionEqual: oldWidget.extension == widget.extension,
        storeIdentical: identical(oldWidget.fileStore, widget.fileStore),
      ),
    )) {
      final allowed = _avpBool(
        () => rust_avp.avpPlaybackAllowed(
          foreground: _foreground,
          routeCurrent: _routeCurrent,
        ),
      );
      try {
        _retire();
      } on _AvpPlanError {
        _start(allowed: allowed);
        rethrow;
      } on VideoPlaybackPlanError {
        _start(allowed: allowed);
        rethrow;
      }
      _start(allowed: allowed);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncPlaybackPermission(foreground: state == AppLifecycleState.resumed);
  }

  void _syncPlaybackPermission({
    bool? foreground,
    bool? routeCurrent,
    bool? allowedOverride,
  }) {
    final nextForeground = foreground ?? _foreground;
    final nextRoute = routeCurrent ?? _routeCurrent;
    final session = _session;
    final bool allowed;
    try {
      allowed =
          allowedOverride ??
          _avpBool(
            () => rust_avp.avpPlaybackAllowed(
              foreground: nextForeground,
              routeCurrent: nextRoute,
            ),
          );
    } on _AvpPlanError {
      // Plain revoke: a plan failure must not leave playback permitted
      // while backgrounded or covered. Record only the restrictive
      // direction so a later restart cannot re-permit from stale state.
      if (!nextForeground) _foreground = false;
      if (!nextRoute) _routeCurrent = false;
      if (session != null && (!nextForeground || !nextRoute)) {
        unawaited(_command(session, () => session.setPlaybackAllowed(false)));
      }
      rethrow;
    } on VideoPlaybackPlanError {
      // Plain revoke: a plan failure must not leave playback permitted
      // while backgrounded or covered. Record only the restrictive
      // direction so a later restart cannot re-permit from stale state.
      if (!nextForeground) _foreground = false;
      if (!nextRoute) _routeCurrent = false;
      if (session != null && (!nextForeground || !nextRoute)) {
        unawaited(_command(session, () => session.setPlaybackAllowed(false)));
      }
      rethrow;
    }
    _foreground = nextForeground;
    _routeCurrent = nextRoute;
    if (session == null) return;
    unawaited(_command(session, () => session.setPlaybackAllowed(allowed)));
  }

  void _start({bool? allowed}) {
    final session = _session = AttachmentVideoSession(
      fileStore: widget.fileStore,
    );
    _loading = true;
    _failed = false;
    unawaited(
      _open(session, _generation, widget.bytes, widget.extension, _cleanup),
    );
    _syncPlaybackPermission(allowedOverride: allowed);
  }

  bool _current(AttachmentVideoSession session, int generation) => _avpBool(
    () => rust_avp.avpCurrent(
      mounted: mounted,
      generationEqual: generation == _generation,
      sessionIdentical: identical(session, _session),
    ),
  );

  /// Plain fence twin of [_current] for cleanup paths.
  bool _currentPlain(AttachmentVideoSession session, int generation) =>
      mounted && generation == _generation && identical(session, _session);

  Future<void> _open(
    AttachmentVideoSession session,
    int generation,
    Uint8List bytes,
    String extension,
    Future<void> previousCleanup,
  ) async {
    try {
      // A late write/creation from a retired preview must be released before
      // the replacement starts staging, not merely ignored after completion.
      await previousCleanup;
      if (_avpBool(
        () => rust_avp.avpOpenStale(current: _current(session, generation)),
      )) {
        await _closeQuietly(session);
        return;
      }
      final ready = await session.open(bytes, extension);
      if (_avpBool(
        () => rust_avp.avpOpenStale(current: _current(session, generation)),
      )) {
        await _closeQuietly(session);
        return;
      }
      if (_avpBool(() => rust_avp.avpOpenNotReady(ready: ready))) {
        return;
      }
      final controller = session.controller!;
      await _restorePlayback(session, generation);
      if (_avpBool(
        () => rust_avp.avpOpenStale(current: _current(session, generation)),
      )) {
        return;
      }
      _listening = controller;
      controller.addListener(_videoChanged);
      setState(() => _loading = false);
      _videoChanged();
    } on _AvpPlanError {
      if (_currentPlain(session, generation)) {
        _fail(session, generation);
      } else {
        await _closeQuietly(session);
      }
      rethrow;
    } on VideoPlaybackPlanError {
      if (_currentPlain(session, generation)) {
        _fail(session, generation);
      } else {
        await _closeQuietly(session);
      }
      rethrow;
    } on VideoOwnerPlanError {
      if (_currentPlain(session, generation)) {
        _fail(session, generation);
      } else {
        await _closeQuietly(session);
      }
      rethrow;
    } on AttachmentTypesPlanError {
      if (_currentPlain(session, generation)) {
        _fail(session, generation);
      } else {
        await _closeQuietly(session);
      }
      rethrow;
    } catch (_) {
      _fail(session, generation);
    }
  }

  String? get _memoryChat {
    final scope = widget.playbackScope;
    final source = widget.playbackSource;
    return _avpBool(
          () => rust_avp.avpMemoryAvailable(
            scopePresent: scope != null,
            scopeEmpty: scope?.isEmpty ?? true,
            sourcePresent: source != null,
            sourceEmpty: source?.isEmpty ?? true,
          ),
        )
        ? scope
        : null;
  }

  /// The speed this player runs at; restored from the chat's memory.
  var _speed = 1.0;

  /// Puts the player back where this chat last left this source, at its
  /// speed. Playback itself still needs Play.
  Future<void> _restorePlayback(
    AttachmentVideoSession session,
    int generation,
  ) async {
    final chat = _memoryChat;
    if (_avpBool(() => rust_avp.avpRestoreBlocked(chatPresent: chat != null))) {
      return;
    }
    final source = widget.playbackSource!;
    final remembered = VideoPlaybackMemory.recall(chat!, source);
    final speed = VideoPlaybackMemory.startSpeed(chat, source);
    final duration = session.controller?.value.duration ?? Duration.zero;
    final position = remembered?.position ?? Duration.zero;
    // All plans before mutating _speed or issuing session commands.
    final speedApply = _avpBool(
      () => rust_avp.avpSpeedApply(speedIsOne: speed == 1),
    );
    final seekRestore = _avpBool(
      () => rust_avp.avpSeekRestore(
        positionPositive: position > Duration.zero,
        positionBeforeDuration: position < duration,
      ),
    );
    _speed = speed;
    if (speedApply) {
      await session.setPlaybackSpeed(_speed);
    }
    if (seekRestore) {
      // Restore is a committed barrier: applied before playback can
      // start, and a background pause cannot drop it. A failed restore
      // is shown in the seek-error live region; playback still needs
      // Play and starts from the un-restored position.
      final seekEpoch = ++_seekEpoch;
      final result = await session.seekTo(position, flush: true);
      if (result.outcome == ThrottleOutcome.failed &&
          seekEpoch == _seekEpoch &&
          _currentPlain(session, generation)) {
        setState(() => _seekFailed = true);
      }
    }
  }

  void _rememberPlayback(VideoPlayerController? controller) {
    final chat = _memoryChat;
    if (!_avpBool(
      () => rust_avp.avpRememberAllowed(
        chatPresent: chat != null,
        controllerPresent: controller != null,
        initialized: controller?.value.isInitialized ?? false,
      ),
    )) {
      return;
    }
    final value = controller!.value;
    VideoPlaybackMemory.remember(
      chat!,
      widget.playbackSource!,
      position: value.position,
      speed: _speed,
    );
  }

  void _setSpeed(AttachmentVideoSession session, double speed) {
    if (!_avpBool(
      () => rust_avp.avpSpeedAccepted(valid: isVideoPlaybackSpeed(speed)),
    )) {
      return;
    }
    final chat = _memoryChat;
    final rememberChat = _avpBool(
      () => rust_avp.avpSpeedRememberChat(chatPresent: chat != null),
    );
    // Pre-evaluate remember plans before mutating _speed.
    final controller = session.controller;
    _avpBool(
      () => rust_avp.avpRememberAllowed(
        chatPresent: chat != null,
        controllerPresent: controller != null,
        initialized: controller?.value.isInitialized ?? false,
      ),
    );
    setState(() => _speed = speed);
    if (rememberChat) {
      VideoPlaybackMemory.rememberSpeed(chat!, speed);
    }
    _rememberPlayback(session.controller);
    unawaited(_command(session, () => session.setPlaybackSpeed(speed)));
  }

  void _videoChanged() {
    // Plain gate first: a stale/failed listener must not evaluate plans.
    if (!mounted || _failed) return;
    final session = _session;
    final controller = session?.controller;
    if (session == null || controller == null) return;
    try {
      if (_avpBool(
        () =>
            rust_avp.avpVideoChangedBlocked(mounted: mounted, failed: _failed),
      )) {
        return;
      }
      if (_avpBool(
        () => rust_avp.avpVideoChangedMissing(
          sessionPresent: true,
          controllerPresent: true,
        ),
      )) {
        return;
      }
      final hasError = controller.value.hasError;
      if (_avpBool(() => rust_avp.avpVideoError(hasError: hasError))) {
        _fail(session, _generation);
        return;
      }
      _rememberPlayback(controller);
      // Native position caught up with the retained scrub target
      // (direction-aware, only for the settled epoch — a newer scrub
      // is never released by this listener): the thumb can follow
      // the player again.
      final fraction = _scrubFraction;
      final duration = controller.value.duration;
      if (!_scrubbing &&
          _settledScrubEpoch == _scrubEpoch &&
          fraction != null &&
          seekCatchUpReached(
            positionMs: controller.value.position.inMilliseconds,
            targetMs: (fraction * duration.inMilliseconds).round(),
            originMs:
                ((_scrubOriginFraction ?? fraction) * duration.inMilliseconds)
                    .round(),
            durationMs: duration.inMilliseconds,
            playing: controller.value.isPlaying,
          )) {
        _scrubFraction = null;
        _scrubOriginFraction = null;
      }
    } on _AvpPlanError {
      _fail(session, _generation);
      rethrow;
    } on VideoPlaybackPlanError {
      _fail(session, _generation);
      rethrow;
    }
    setState(() {});
  }

  Future<void> _command(
    AttachmentVideoSession session,
    Future<void> Function() action,
  ) async {
    final generation = _generation;
    try {
      await action();
    } on _AvpPlanError {
      if (_currentPlain(session, generation)) _fail(session, generation);
      rethrow;
    } on VideoPlaybackPlanError {
      if (_currentPlain(session, generation)) _fail(session, generation);
      rethrow;
    } on VideoOwnerPlanError {
      if (_currentPlain(session, generation)) _fail(session, generation);
      rethrow;
    } catch (_) {
      _fail(session, generation);
    }
  }

  void _stopListening() {
    _listening?.removeListener(_videoChanged);
    _listening = null;
  }

  void _fail(AttachmentVideoSession session, int generation) {
    // Plain fence: cleanup must complete even when the plan layer failed.
    if (!_currentPlain(session, generation) || _failed) {
      return;
    }
    _stopListening();
    setState(() {
      _loading = false;
      _failed = true;
    });
    _joinCleanup(session);
  }

  void _joinCleanup(AttachmentVideoSession session) {
    // Invoke close now to revoke accepted commands synchronously; only the
    // asynchronous resource join waits for earlier teardown.
    final closing = _closeQuietly(session);
    _cleanup = Future.wait<void>([_cleanup, closing]).then<void>((_) {});
  }

  static Future<void> _closeQuietly(AttachmentVideoSession session) async {
    try {
      await session.close();
    } catch (_) {
      // Teardown remains best-effort when the OS rejects removal. No fallback
      // may delete the shared app cache or another preview's resources.
    }
  }

  void _retire() {
    // Scrub/session change cancels any uncommitted scrub. A committed
    // seek belongs to the retiring session and reports disposed on
    // close; it is never carried into the replacement.
    _scrubFraction = null;
    _scrubOriginFraction = null;
    _scrubbing = false;
    _scrubEpoch++;
    _seekFailed = false;
    _session?.cancelPendingSeek();
    Object? planError;
    try {
      _rememberPlayback(_session?.controller);
    } on _AvpPlanError catch (e) {
      planError = e;
    } on VideoPlaybackPlanError catch (e) {
      planError = e;
    }
    _generation++;
    _stopListening();
    final session = _session;
    _session = null;
    if (session != null) {
      _joinCleanup(session);
    }
    if (planError != null) throw planError;
  }

  @override
  void dispose() {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } finally {
      try {
        _retire();
      } finally {
        super.dispose();
      }
    }
  }

  /// Label gabungan konteks filename; null/kosong = label generik lama.
  String _withFilename(String base) {
    final filename = widget.filename;
    return filename == null || filename.isEmpty ? base : '$base · $filename';
  }

  /// Jalur seek tunggal slider visual + semantics increase/decrease.
  /// Hanya dipanggil saat slider enabled (durasi positif); fence polos
  /// menjaga panggilan basi tidak melempar. Seek native gagal TIDAK
  /// membunuh session: posisi lama bertahan + live region kegagalan;
  /// plan error ditangani di sini supaya tidak unhandled.
  void _seekFraction(double fraction, {bool flush = false}) {
    final session = _session;
    final controller = session?.controller;
    if (session == null || controller == null) return;
    if (!fraction.isFinite) return;
    final duration = controller.value.duration;
    if (duration.inMilliseconds <= 0) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final generation = _generation;
    // A committed (flush) seek owns the retained scrub fraction until
    // native catch-up releases it; a newer scrub/semantics step bumps
    // the epoch and takes ownership, so a superseded result never
    // clears its thumb.
    final epoch = flush ? ++_scrubEpoch : _scrubEpoch;
    if (flush) {
      _scrubOriginFraction =
          controller.value.position.inMilliseconds / duration.inMilliseconds;
    }
    final originFraction = _scrubOriginFraction ?? clamped;
    final seekEpoch = ++_seekEpoch;
    unawaited(() async {
      try {
        final result = await session.seekTo(
          Duration(milliseconds: (clamped * duration.inMilliseconds).round()),
          flush: flush,
        );
        if (!_currentPlain(session, generation) || _failed) return;
        // Banner: only the LATEST seek epoch may change it.
        final seekFailed = seekEpoch != _seekEpoch
            ? _seekFailed
            : switch (result.outcome) {
                ThrottleOutcome.applied => false,
                ThrottleOutcome.failed => true,
                ThrottleOutcome.superseded ||
                ThrottleOutcome.disposed => _seekFailed,
              };
        // Applied only marks the epoch settled: the retained
        // fraction is released by native catch-up (the controller
        // listener, or right here when the known position already
        // is the target — paused with no further emit must not
        // stick). Failed/disposed clear it.
        final ownsScrub = flush && epoch == _scrubEpoch && !_scrubbing;
        if (ownsScrub && result.outcome != ThrottleOutcome.superseded) {
          _settledScrubEpoch = epoch;
        }
        final liveController = _session?.controller;
        final releaseScrub =
            ownsScrub &&
            switch (result.outcome) {
              ThrottleOutcome.applied =>
                liveController != null &&
                    seekCatchUpReached(
                      positionMs: liveController.value.position.inMilliseconds,
                      targetMs: (clamped * duration.inMilliseconds).round(),
                      originMs: (originFraction * duration.inMilliseconds)
                          .round(),
                      durationMs: duration.inMilliseconds,
                      playing: liveController.value.isPlaying,
                    ),
              ThrottleOutcome.failed || ThrottleOutcome.disposed => true,
              ThrottleOutcome.superseded => false,
            };
        if (seekFailed != _seekFailed || releaseScrub) {
          setState(() {
            _seekFailed = seekFailed;
            if (releaseScrub) {
              _scrubFraction = null;
              _scrubOriginFraction = null;
            }
          });
        }
      } on _AvpPlanError {
        if (_currentPlain(session, generation)) _fail(session, generation);
      } on VideoPlaybackPlanError {
        if (_currentPlain(session, generation)) _fail(session, generation);
      } catch (_) {
        if (_currentPlain(session, generation)) _fail(session, generation);
      }
    }());
  }

  void _scrubStart(double value) {
    if (!value.isFinite) return;
    _scrubbing = true;
    _scrubEpoch++;
    _scrubOriginFraction = null;
    setState(() => _scrubFraction = value.clamp(0.0, 1.0));
  }

  void _scrubChanged(double value) {
    if (!value.isFinite) return;
    final fraction = value.clamp(0.0, 1.0);
    setState(() => _scrubFraction = fraction);
    _seekFraction(fraction);
  }

  void _scrubEnd(double value) {
    _scrubbing = false;
    if (!value.isFinite) {
      _scrubOriginFraction = null;
      setState(() => _scrubFraction = null);
      return;
    }
    final fraction = value.clamp(0.0, 1.0);
    // Retain the fraction until native catch-up after the committed
    // flush applies: clearing it here (or on applied alone) would
    // flicker the thumb back to the old position.
    setState(() => _scrubFraction = fraction);
    _seekFraction(fraction, flush: true);
  }

  /// Semantics increase/decrease: same retained-fraction + committed
  /// flush path as scrub end.
  void _stepFraction(double value) {
    if (!value.isFinite) return;
    final fraction = value.clamp(0.0, 1.0);
    setState(() => _scrubFraction = fraction);
    _seekFraction(fraction, flush: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_avpBool(() => rust_avp.avpFailedShown(failed: _failed))) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Semantics(
            container: true,
            liveRegion: true,
            label: _withFilename(l10n.attachment_video_failed),
            child: ExcludeSemantics(
              child: Text(
                l10n.attachment_video_failed,
                key: const Key('attachment-video-error'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final session = _session;
    final controller = session?.controller;
    if (_avpBool(
      () => rust_avp.avpLoadingShown(
        loading: _loading,
        sessionPresent: session != null,
        controllerPresent: controller != null,
      ),
    )) {
      return Center(
        // Name the file and announce loading as a live region, like
        // the audio preview, instead of an anonymous spinner.
        child: Semantics(
          container: true,
          liveRegion: true,
          label: _withFilename(l10n.attachment_loading),
          child: const ExcludeSemantics(child: CircularProgressIndicator()),
        ),
      );
    }
    final value = controller!.value;
    final aspectRatio =
        _avpBool(
          () => rust_avp.avpAspectValid(
            finite: value.aspectRatio.isFinite,
            positive: value.aspectRatio > 0,
          ),
        )
        ? value.aspectRatio
        : 1.0;
    final scheme = Theme.of(context).colorScheme;
    // Label/handler tunggal: semantics onTap dan tombol visual
    // memanggil jalur yang sama persis.
    final playLabel =
        _avpInt(
              () => rust_avp.avpPlayTooltipCode(playing: value.isPlaying),
              1,
            ) ==
            1
        ? l10n.attachment_video_pause
        : l10n.attachment_video_play;
    void togglePlay() => unawaited(
      _command(session!, value.isPlaying ? session.pause : session.play),
    );
    final muteLabel =
        _avpInt(
              () => rust_avp.avpMuteTooltipCode(volumeZero: value.volume == 0),
              1,
            ) ==
            1
        ? l10n.attachment_video_unmute
        : l10n.attachment_video_mute;
    void toggleMute() {
      final muted = _avpBool(
        () => rust_avp.avpMuteAction(volumeZero: value.volume == 0),
      );
      unawaited(_command(session!, () => session.setMuted(muted)));
    }

    final seekEnabled = _avpBool(
      () => rust_avp.avpSliderEnabled(
        durationPositive: value.duration.inMilliseconds > 0,
      ),
    );
    final positionFraction =
        _avpInt(
              () => rust_avp.avpSliderValueCode(
                durationPositive: value.duration.inMilliseconds > 0,
              ),
              1,
            ) ==
            1
        ? (value.position.inMilliseconds / value.duration.inMilliseconds).clamp(
            0.0,
            1.0,
          )
        : 0.0;
    final seekFraction = seekEnabled && _scrubFraction != null
        ? _scrubFraction!
        : positionFraction;
    final displayPosition = seekEnabled && _scrubFraction != null
        ? Duration(
            milliseconds: (_scrubFraction! * value.duration.inMilliseconds)
                .round(),
          )
        : value.position;
    String seekValueAt(double fraction) {
      if (value.duration.inMilliseconds <= 0) {
        return _timestamp(value.position);
      }
      final at = Duration(
        milliseconds: (fraction * value.duration.inMilliseconds).round(),
      );
      return '${_timestamp(at)} / ${_timestamp(value.duration)} · '
          '${(fraction * 100).round()}%';
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final height =
            _avpBool(
              () => rust_avp.avpHeightBounded(
                bounded: constraints.hasBoundedHeight,
              ),
            )
            ? constraints.maxHeight
            : 360.0;
        return SizedBox(
          height: height,
          child: Column(
            children: [
              Expanded(
                child: ColoredBox(
                  color: scheme.surfaceContainerHighest,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: aspectRatio,
                      child: VideoPlayer(
                        controller,
                        key: const Key('attachment-video-preview'),
                      ),
                    ),
                  ),
                ),
              ),
              // Controls wrap at narrow widths and scroll independently at
              // short heights/large text scales rather than overflowing.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height / 2),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        children: [
                          Semantics(
                            container: true,
                            button: true,
                            enabled: true,
                            label: _withFilename(playLabel),
                            onTap: togglePlay,
                            child: ExcludeSemantics(
                              child: IconButton(
                                key: const Key('attachment-video-play-pause'),
                                tooltip: playLabel,
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: togglePlay,
                                icon: Icon(switch (_avpInt(
                                  () => rust_avp.avpPlayIconCode(
                                    playing: value.isPlaying,
                                    completed: value.isCompleted,
                                    positionAtDuration:
                                        value.position >= value.duration,
                                  ),
                                  2,
                                )) {
                                  0 => Icons.pause,
                                  1 => Icons.replay,
                                  _ => Icons.play_arrow,
                                }, color: scheme.onSurface),
                              ),
                            ),
                          ),
                          Semantics(
                            container: true,
                            button: true,
                            enabled: true,
                            label: _withFilename(muteLabel),
                            onTap: toggleMute,
                            child: ExcludeSemantics(
                              child: IconButton(
                                key: const Key('attachment-video-mute'),
                                tooltip: muteLabel,
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: toggleMute,
                                icon: Icon(
                                  _avpInt(
                                            () => rust_avp.avpMuteIconCode(
                                              volumeZero: value.volume == 0,
                                            ),
                                            1,
                                          ) ==
                                          1
                                      ? Icons.volume_off
                                      : Icons.volume_up,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Node slider adjustable tunggal pola audio: label +
                      // value posisi/durasi/persen + increase/decrease
                      // 10% lewat _seekFraction yang sama dengan visual.
                      Semantics(
                        container: true,
                        slider: true,
                        enabled: seekEnabled,
                        label: _withFilename(l10n.attachment_video_seek),
                        value: seekValueAt(seekFraction),
                        increasedValue: seekEnabled && seekFraction < 1
                            ? seekValueAt((seekFraction + 0.1).clamp(0.0, 1.0))
                            : null,
                        decreasedValue: seekEnabled && seekFraction > 0
                            ? seekValueAt((seekFraction - 0.1).clamp(0.0, 1.0))
                            : null,
                        onIncrease: seekEnabled && seekFraction < 1
                            ? () => _stepFraction(seekFraction + 0.1)
                            : null,
                        onDecrease: seekEnabled && seekFraction > 0
                            ? () => _stepFraction(seekFraction - 0.1)
                            : null,
                        child: ExcludeSemantics(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Slider(
                              key: const Key('attachment-video-seek'),
                              value: seekFraction,
                              onChangeStart: seekEnabled ? _scrubStart : null,
                              onChanged: seekEnabled ? _scrubChanged : null,
                              onChangeEnd: seekEnabled ? _scrubEnd : null,
                            ),
                          ),
                        ),
                      ),
                      if (_seekFailed)
                        Semantics(
                          container: true,
                          liveRegion: true,
                          label: _withFilename(
                            l10n.attachment_video_seek_failed,
                          ),
                          child: ExcludeSemantics(
                            child: Text(
                              l10n.attachment_video_seek_failed,
                              key: const Key('attachment-video-seek-error'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        children: [
                          for (final speed in videoPlaybackSpeeds)
                            Semantics(
                              container: true,
                              button: true,
                              enabled: true,
                              selected: _avpBool(
                                () => rust_avp.avpSpeedSelected(
                                  equal: _speed == speed,
                                ),
                              ),
                              label: _withFilename(
                                '${l10n.attachment_video_speed} · '
                                '${_speedLabel(speed)}×',
                              ),
                              onTap: () => _setSpeed(session!, speed),
                              child: ExcludeSemantics(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  child: ChoiceChip(
                                    key: Key('attachment-video-speed-$speed'),
                                    label: Text('${_speedLabel(speed)}×'),
                                    selected: _avpBool(
                                      () => rust_avp.avpSpeedSelected(
                                        equal: _speed == speed,
                                      ),
                                    ),
                                    onSelected: (_) =>
                                        _setSpeed(session!, speed),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      // Terbaca saat difokus, TANPA liveRegion: posisi
                      // berubah tiap detik, pengumuman = spam.
                      Semantics(
                        container: true,
                        label: _withFilename(
                          '${l10n.attachment_video_seek} · '
                          '${_timestamp(displayPosition)} / '
                          '${_timestamp(value.duration)}',
                        ),
                        child: ExcludeSemantics(
                          child: Text(
                            '${_timestamp(displayPosition)} / '
                            '${_timestamp(value.duration)}',
                            key: const Key('attachment-video-position'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _speedLabel(double speed) =>
      _avpInt(
            () => rust_avp.avpSpeedLabelCode(
              isWhole: speed == speed.roundToDouble(),
            ),
            1,
          ) ==
          1
      ? speed.toStringAsFixed(0)
      : '$speed';

  static String _timestamp(Duration duration) {
    final seconds = _avpInt(
      () => rust_avp.avpTimestampSeconds(seconds: duration.inSeconds),
      duration.inSeconds < 0 ? 0 : duration.inSeconds,
    );
    final hours = _avpInt(
      () => rust_avp.avpTimestampHours(seconds: seconds),
      seconds ~/ 3600,
    );
    final minutes = _avpInt(
      () => rust_avp.avpTimestampMinutes(seconds: seconds),
      59,
    );
    final remainder = _avpInt(
      () => rust_avp.avpTimestampRemainder(seconds: seconds),
      59,
    ).toString().padLeft(2, '0');
    if (_avpBool(() => rust_avp.avpTimestampHasHours(hours: hours))) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$remainder';
    }
    final totalMinutes = _avpInt(
      () => rust_avp.avpTimestampTotalMinutes(seconds: seconds),
      seconds ~/ 60,
    );
    return '$totalMinutes:$remainder';
  }
}
