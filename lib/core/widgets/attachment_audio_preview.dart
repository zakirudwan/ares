import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../l10n/l10n.dart';
import '../models/attachment_draft.dart';
import '../services/attachment_audio_service.dart';
import '../utils/attachment_types.dart';
import '../utils/seek_catch_up.dart';
import '../../src/rust/api/attachment_audio_preview.dart' as rust_aap;

final class _AapPlanError extends StateError {
  _AapPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _aapBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _AapPlanError('attachment_audio_preview plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _aapInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _AapPlanError('attachment_audio_preview plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _AapPlanError(
      'attachment_audio_preview plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust signed code validated to min..max (sentinel values are valid).
int _aapSigned(Object Function() call, int min, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _AapPlanError('attachment_audio_preview plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < min || code > max) {
    throw _AapPlanError(
      'attachment_audio_preview plan decline/out-of-range: $code ($min..$max)',
    );
  }
  return code;
}

bool _aapValidity(ValueListenable<bool>? v) => _aapBool(
  () => rust_aap.aapPlayEnabled(present: v != null, value: v?.value ?? false),
);

/// Injection boundary for native/file adapters, not a second playback engine.
class AttachmentAudioEnvironment extends InheritedWidget {
  const AttachmentAudioEnvironment({
    super.key,
    required this.createSession,
    required super.child,
  });
  final AttachmentAudioSession Function() createSession;
  @override
  bool updateShouldNotify(AttachmentAudioEnvironment oldWidget) => _aapBool(
    () => rust_aap.aapEnvNotify(
      changed: oldWidget.createSession != createSession,
    ),
  );
}

String attachmentAudioExtension(String filename, [String? mime]) {
  final extension = filename.contains('.')
      ? filename.split('.').last.toLowerCase()
      : '';
  if (_aapBool(
    () =>
        rust_aap.aapExtensionUseFilename(isAudio: attachmentIsAudio(extension)),
  )) {
    return extension;
  }
  final normalized = mime?.split(';').first.trim().toLowerCase();
  final code = _aapSigned(
    () => rust_aap.aapMimeCode(
      mpeg: normalized == 'audio/mpeg',
      wav:
          normalized == 'audio/wav' ||
          normalized == 'audio/x-wav' ||
          normalized == 'audio/wave',
      ogg: normalized == 'audio/ogg',
      opus: normalized == 'audio/opus',
      mp4: normalized == 'audio/mp4' || normalized == 'audio/x-m4a',
      flac: normalized == 'audio/flac' || normalized == 'audio/x-flac',
      aac: normalized == 'audio/aac',
      aiff: normalized == 'audio/aiff' || normalized == 'audio/x-aiff',
    ),
    -1,
    7,
  );
  return switch (code) {
    0 => 'mp3',
    1 => 'wav',
    2 => 'ogg',
    3 => 'opus',
    4 => 'm4a',
    5 => 'flac',
    6 => 'aac',
    7 => 'aiff',
    _ => '',
  };
}

/// Shared by both composers. The identity includes the immutable cached source,
/// not an index, status or upload progress. Playback never uploads/sends a draft.
class AttachmentDraftAudioPreview extends StatelessWidget {
  const AttachmentDraftAudioPreview({
    super.key,
    required this.draft,
    this.showName = false,
    this.owner,
  });
  final AttachmentDraft draft;
  final bool showName;
  final Object? owner;
  @override
  Widget build(BuildContext context) {
    final extension = attachmentAudioExtension(draft.name, draft.mediaType);
    if (!_aapBool(
      () => rust_aap.aapDraftVisible(extensionEmpty: extension.isEmpty),
    )) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_aapBool(() => rust_aap.aapShowName(showName: showName)))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              '${draft.name} • ${context.l10n.assets_audio}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        AttachmentAudioPreview(
          sourceIdentity: (owner, draft.id, draft.cachedPath),
          extension: extension,
          localPath: draft.cachedPath,
          filename: draft.name,
        ),
      ],
    );
  }
}

/// Lazy, explicit-play-only audio. Remote callers supply already-authorized,
/// bounded bytes; only composer drafts may supply a local app-cache path.
class AttachmentAudioPreview extends StatefulWidget {
  const AttachmentAudioPreview({
    super.key,
    required this.sourceIdentity,
    required this.extension,
    this.loadBytes,
    this.localPath,
    this.ownerValidity,
    this.filename,
  }) : assert((loadBytes == null) != (localPath == null));

  final Object sourceIdentity;
  final String extension;

  /// Context for play/seek semantics labels, like the video preview.
  final String? filename;
  final Future<Uint8List?> Function()? loadBytes;
  final String? localPath;
  final ValueListenable<bool>? ownerValidity;
  @override
  State<AttachmentAudioPreview> createState() => _AttachmentAudioPreviewState();
}

class _AttachmentAudioPreviewState extends State<AttachmentAudioPreview>
    with WidgetsBindingObserver {
  AttachmentAudioSession? _session;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Future<void> _cleanup = Future<void>.value();
  bool _loading = false;
  bool _failed = false;
  bool _playing = false;
  bool _foreground = true;
  bool _routeCurrent = true;
  int _generation = 0;
  int _playIntentEpoch = 0;
  Duration _position = Duration.zero;
  Duration? _duration;

  /// Local scrub fraction: thumb, label and semantics value follow the
  /// finger immediately; the native seek itself is throttled
  /// latest-wins in the session. Retained after scrub end / semantics
  /// step until the committed seek fails/is disposed, or the native
  /// position direction-aware catches up after it applies — applied
  /// alone never clears it, so a player that has not emitted the new
  /// position yet (paused players may not emit) cannot flicker the
  /// thumb back to the old position. Null when idle.
  double? _scrubFraction;

  /// Native position fraction when the committed seek was submitted;
  /// the catch-up direction (forward/backward) is judged from it.
  double? _scrubOriginFraction;
  bool _scrubbing = false;
  int _scrubEpoch = 0;

  /// Latest seek submission epoch: only its outcome may change the
  /// seek-failed banner. An older gated seek settling after a newer
  /// seek applied/failed must not resurrect or clear the banner.
  int _seekEpoch = 0;

  /// Scrub epoch whose committed seek has settled; native catch-up may
  /// only release the retained fraction after that, never before the
  /// seek applies (short media: 250 ms is most of the clip).
  int _settledScrubEpoch = -1;

  /// A native seek failed; the session stays alive at its old position.
  bool _seekFailed = false;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    // Plan before attach: initState failure must not leak observer/listener.
    _foreground = _aapBool(
      () => rust_aap.aapForegroundInit(
        isNull: binding.lifecycleState == null,
        isResumed: binding.lifecycleState == AppLifecycleState.resumed,
      ),
    );
    binding.addObserver(this);
    widget.ownerValidity?.addListener(_authorityChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeValue = ModalRoute.isCurrentOf(context);
    final routeCurrent = _aapBool(
      () => rust_aap.aapRouteCurrent(
        present: routeValue != null,
        value: routeValue ?? false,
        ticker: TickerMode.valuesOf(context).enabled,
      ),
    );
    _syncPermission(routeCurrent: routeCurrent);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _aapBool(
      () => rust_aap.aapForegroundState(
        isResumed: state == AppLifecycleState.resumed,
      ),
    );
    _syncPermission(foreground: foreground);
  }

  void _authorityChanged() {
    // Plain fence: revocation cleanup must never be gated by a plan.
    if (widget.ownerValidity != null && !widget.ownerValidity!.value) {
      _retire();
      if (mounted) setState(() {});
    }
  }

  void _syncPermission({bool? foreground, bool? routeCurrent}) {
    final nextForeground = foreground ?? _foreground;
    final nextRoute = routeCurrent ?? _routeCurrent;
    // Every plan first: a failure must not record new permission state
    // (or bump the intent epoch) without sending setAllowed.
    final allowed = _aapBool(
      () => rust_aap.aapAllowed(foreground: nextForeground, route: nextRoute),
    );
    final epochBump = _aapBool(() => rust_aap.aapEpochBump(allowed: allowed));
    final session = _session;
    final syncCommand = _aapBool(
      () => rust_aap.aapSyncCommand(hasSession: session != null),
    );
    _foreground = nextForeground;
    _routeCurrent = nextRoute;
    if (epochBump) _playIntentEpoch++;
    if (syncCommand) {
      unawaited(_command(session!, () => session.setAllowed(allowed)));
    }
  }

  bool _current(AttachmentAudioSession session, int generation) => _aapBool(
    () => rust_aap.aapCurrent(
      mounted: mounted,
      present: widget.ownerValidity != null,
      value: widget.ownerValidity?.value ?? false,
      identical: identical(_session, session),
      generationEq: generation == _generation,
    ),
  );

  /// Plain fence twin of [_current] for cleanup paths: a plan failure must
  /// never strand subscriptions/session or mask the original error.
  bool _currentPlain(AttachmentAudioSession session, int generation) =>
      mounted &&
      (widget.ownerValidity?.value ?? true) &&
      identical(_session, session) &&
      generation == _generation;

  Future<void> _toggle() async {
    if (!_aapBool(
      () => rust_aap.aapToggleAdmitted(
        foreground: _foreground,
        route: _routeCurrent,
        present: widget.ownerValidity != null,
        value: widget.ownerValidity?.value ?? false,
      ),
    )) {
      return;
    }
    final playIntent = _playIntentEpoch;
    final existing = _session;
    if (_aapBool(
      () => rust_aap.aapExistingBranch(
        hasExisting: existing != null,
        failed: _failed,
      ),
    )) {
      final replay = _aapBool(
        () => rust_aap.aapReplay(
          hasDuration: _duration != null,
          positionGe: _duration != null && _position >= _duration!,
        ),
      );
      final actionCode = _aapInt(
        () => rust_aap.aapToggleActionCode(playing: _playing),
        1,
      );
      await _command(
        existing!,
        actionCode == 0 ? existing.pause : () => existing.play(replay: replay),
      );
      return;
    }
    final arbitrationIntent = AttachmentAudioSession.claimPlayIntent();
    final create = context
        .getInheritedWidgetOfExactType<AttachmentAudioEnvironment>()
        ?.createSession;
    final session = _session = create?.call() ?? AttachmentAudioSession();
    final generation = _generation;
    final path = widget.localPath;
    final extension = widget.extension;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Inside the fenced try: a plan failure here must _fail+rethrow,
      // never strand _loading/session outside any catch.
      _syncPermission();
      await _cleanup.timeout(const Duration(seconds: 20));
      if (!_aapBool(
        () =>
            rust_aap.aapCleanupProceed(current: _current(session, generation)),
      )) {
        return;
      }
      // Local drafts stream file -> staging disk; remote callers keep
      // the bounded-bytes path. Neither materializes a second copy.
      final ready =
          await (path != null
                  ? session.openStream(
                      () => session.fileStore.openLocal(path),
                      extension,
                    )
                  : session.open(widget.loadBytes!, extension))
              .timeout(const Duration(seconds: 20));
      if (!_aapBool(
        () => rust_aap.aapOpenProceed(
          current: _current(session, generation),
          ready: ready,
        ),
      )) {
        return;
      }
      final player = session.player!;
      void changed(VoidCallback change) {
        // Plain fence: listener cleanup/gating must not throw plan errors
        // into the stream zone or strand state.
        if (_currentPlain(session, generation) && !_failed) {
          setState(change);
        }
      }

      void streamError(Object _, StackTrace _) {
        if (_currentPlain(session, generation)) _fail(session);
      }

      _subscriptions.addAll([
        player.onPlayerStateChanged.listen((state) {
          // Plain gate first: a retired/stale session must not evaluate
          // plans (and throw) into the stream zone.
          if (!_currentPlain(session, generation) || _failed) return;
          final playing = _aapBool(
            () => rust_aap.aapPlayingState(
              isPlaying: state == PlayerState.playing,
            ),
          );
          final completed = _aapBool(
            () => rust_aap.aapCompleted(
              isCompleted: state == PlayerState.completed,
            ),
          );
          changed(() {
            _playing = playing;
            if (completed) _position = _duration ?? _position;
          });
        }, onError: streamError),
        player.onDurationChanged.listen(
          (value) => changed(() => _duration = value),
          onError: streamError,
        ),
        player.onPositionChanged.listen((value) {
          changed(() {
            _position = value;
            // Native position caught up with the retained scrub
            // target (direction-aware, only for the settled epoch —
            // a newer scrub is never released by this listener):
            // the thumb can follow the player again.
            final fraction = _scrubFraction;
            final duration = _duration;
            if (!_scrubbing &&
                _settledScrubEpoch == _scrubEpoch &&
                fraction != null &&
                duration != null &&
                seekCatchUpReached(
                  positionMs: value.inMilliseconds,
                  targetMs: (fraction * duration.inMilliseconds).round(),
                  originMs:
                      ((_scrubOriginFraction ?? fraction) *
                              duration.inMilliseconds)
                          .round(),
                  durationMs: duration.inMilliseconds,
                  playing: _playing,
                )) {
              _scrubFraction = null;
              _scrubOriginFraction = null;
            }
          });
        }, onError: streamError),
        player.eventStream.listen((_) {}, onError: streamError),
      ]);
      final duration = await player.getDuration().timeout(
        const Duration(seconds: 5),
      );
      if (!_aapBool(
        () =>
            rust_aap.aapDurationProceed(current: _current(session, generation)),
      )) {
        return;
      }
      setState(() {
        _duration = duration;
        _loading = false;
      });
      // A Play tap admitted before suspension must not borrow permission
      // from a later foreground/uncovered route after a held load completes.
      if (_aapBool(
        () => rust_aap.aapPlayAfterLoad(
          intentEq: playIntent == _playIntentEpoch,
          foreground: _foreground,
          route: _routeCurrent,
        ),
      )) {
        await _command(
          session,
          () => session.play(playIntent: arbitrationIntent),
        );
      }
    } on _AapPlanError {
      if (_currentPlain(session, generation)) _fail(session);
      rethrow;
    } on AttachmentAudioPlanError {
      // Fail-loud, but never strand the session/subscriptions.
      if (_currentPlain(session, generation)) _fail(session);
      rethrow;
    } on AttachmentTypesPlanError {
      if (_currentPlain(session, generation)) _fail(session);
      rethrow;
    } catch (_) {
      if (_currentPlain(session, generation)) _fail(session);
    }
  }

  Future<void> _command(
    AttachmentAudioSession session,
    Future<void> Function() action,
  ) async {
    final generation = _generation;
    try {
      await action();
    } on _AapPlanError {
      if (_currentPlain(session, generation)) _fail(session);
      rethrow;
    } on AttachmentAudioPlanError {
      if (_currentPlain(session, generation)) _fail(session);
      rethrow;
    } catch (_) {
      if (_currentPlain(session, generation)) _fail(session);
    }
  }

  void _fail(AttachmentAudioSession session) {
    _retire();
    // Plain fence: cleanup must complete even when the plan layer failed.
    if (mounted) setState(() => _failed = true);
  }

  void _retire() {
    // Scrub/session change cancels any uncommitted scrub: the pending
    // seek is dropped, never committed against a stale session. A
    // committed seek belongs to the retiring session and reports
    // disposed on close; it is never carried into the replacement.
    _scrubFraction = null;
    _scrubOriginFraction = null;
    _scrubbing = false;
    _scrubEpoch++;
    _seekFailed = false;
    _session?.cancelPendingSeek();
    _generation++;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final session = _session;
    _session = null;
    if (session != null) {
      final closing = session.close().catchError((Object _) {});
      _cleanup = Future.wait<void>([_cleanup, closing]).then((_) {});
    }
    _loading = false;
    _playing = false;
    _position = Duration.zero;
    _duration = null;
  }

  @override
  void didUpdateWidget(AttachmentAudioPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Both plans before the listener swap: a failure must not move the
    // listener while skipping the retire.
    final validityChanged = _aapBool(
      () => rust_aap.aapValidityChanged(
        changed: oldWidget.ownerValidity != widget.ownerValidity,
      ),
    );
    final didUpdateRetire = _aapBool(
      () => rust_aap.aapDidUpdateRetire(
        validity: oldWidget.ownerValidity != widget.ownerValidity,
        identity: oldWidget.sourceIdentity != widget.sourceIdentity,
        path: oldWidget.localPath != widget.localPath,
        extension_: oldWidget.extension != widget.extension,
      ),
    );
    if (validityChanged) {
      oldWidget.ownerValidity?.removeListener(_authorityChanged);
      widget.ownerValidity?.addListener(_authorityChanged);
    }
    if (didUpdateRetire) {
      _retire();
      _failed = false;
    }
  }

  @override
  void dispose() {
    try {
      widget.ownerValidity?.removeListener(_authorityChanged);
    } finally {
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
  }

  /// Label gabungan konteks filename; null/kosong = label generik.
  String _withFilename(String base) {
    final filename = widget.filename;
    return filename == null || filename.isEmpty ? base : '$base · $filename';
  }

  /// Jalur seek tunggal slider visual + semantics increase/decrease.
  /// Hanya dipanggil saat seekEnabled (session + durasi positif ada);
  /// fence polos menjaga panggilan basi tidak melempar. Seek native
  /// gagal TIDAK membunuh session: posisi lama bertahan dan kegagalan
  /// ditampilkan sebagai live region; plan error ditangani di sini
  /// (fail session) supaya tidak jadi unhandled async error.
  void _seekFraction(double value, {bool flush = false}) {
    final session = _session;
    final duration = _duration;
    if (session == null || duration == null) return;
    if (!value.isFinite || duration.inMilliseconds <= 0) return;
    final fraction = value.clamp(0.0, 1.0);
    final generation = _generation;
    // A committed (flush) seek owns the retained scrub fraction until
    // native catch-up releases it; a newer scrub/semantics step bumps
    // the epoch and takes ownership, so a superseded result never
    // clears its thumb.
    final epoch = flush ? ++_scrubEpoch : _scrubEpoch;
    if (flush) {
      _scrubOriginFraction = _position.inMilliseconds / duration.inMilliseconds;
    }
    final originFraction = _scrubOriginFraction ?? fraction;
    final seekEpoch = ++_seekEpoch;
    unawaited(() async {
      try {
        final result = await session.seek(
          Duration(milliseconds: (fraction * duration.inMilliseconds).round()),
          flush: flush,
        );
        if (!_currentPlain(session, generation)) return;
        // Banner: only the LATEST seek epoch may change it — applied
        // clears, failed sets; superseded/disposed and stale-epoch
        // results say nothing about the final settled position.
        final seekFailed = seekEpoch != _seekEpoch
            ? _seekFailed
            : switch (result.outcome) {
                ThrottleOutcome.applied => false,
                ThrottleOutcome.failed => true,
                ThrottleOutcome.superseded ||
                ThrottleOutcome.disposed => _seekFailed,
              };
        // Applied only marks the epoch settled: the retained
        // fraction is released by native catch-up (the position
        // listener, or right here when the known position already
        // is the target — paused with no further emit must not
        // stick). Failed/disposed clear it: the thumb returns to
        // the position the player actually kept.
        final ownsScrub = flush && epoch == _scrubEpoch && !_scrubbing;
        if (ownsScrub && result.outcome != ThrottleOutcome.superseded) {
          _settledScrubEpoch = epoch;
        }
        final releaseScrub =
            ownsScrub &&
            switch (result.outcome) {
              ThrottleOutcome.applied => seekCatchUpReached(
                positionMs: _position.inMilliseconds,
                targetMs: (fraction * duration.inMilliseconds).round(),
                originMs: (originFraction * duration.inMilliseconds).round(),
                durationMs: duration.inMilliseconds,
                playing: _playing,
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
      } on _AapPlanError {
        if (_currentPlain(session, generation)) _fail(session);
      } on AttachmentAudioPlanError {
        if (_currentPlain(session, generation)) _fail(session);
      } catch (_) {
        if (_currentPlain(session, generation)) _fail(session);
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
    // Final value is a committed barrier: applied before any later
    // pause/play/background command.
    _seekFraction(fraction, flush: true);
  }

  /// Semantics increase/decrease: same retained-fraction + committed
  /// flush path as scrub end, so the thumb moves immediately and
  /// stays until the seek applies.
  void _stepFraction(double value) {
    if (!value.isFinite) return;
    final fraction = value.clamp(0.0, 1.0);
    setState(() => _scrubFraction = fraction);
    _seekFraction(fraction, flush: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final duration = _duration;
    final playLabel = switch (_aapInt(
      () => rust_aap.aapTooltipCode(failed: _failed, playing: _playing),
      2,
    )) {
      0 => l10n.attachment_retry,
      1 => l10n.attachment_video_pause,
      _ => l10n.attachment_video_play,
    };
    final playEnabled = _aapValidity(widget.ownerValidity);
    final seekEnabled = _aapBool(
      () => rust_aap.aapSeekEnabled(
        present: widget.ownerValidity != null,
        value: widget.ownerValidity?.value ?? false,
        loading: _loading,
        hasDuration: duration != null,
        positive: duration != null && duration.inMilliseconds > 0,
        hasSession: _session != null,
      ),
    );
    final positionFraction =
        _aapBool(
          () => rust_aap.aapSeekValueActive(
            hasDuration: duration != null,
            positive: duration != null && duration.inMilliseconds > 0,
          ),
        )
        ? (_position.inMilliseconds / duration!.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    // Thumb + label + semantics value follow the local scrub while
    // dragging; otherwise they follow the native position.
    final seekFraction = seekEnabled && _scrubFraction != null
        ? _scrubFraction!
        : positionFraction;
    final displayPosition = seekEnabled && _scrubFraction != null
        ? Duration(
            milliseconds: (_scrubFraction! * (duration?.inMilliseconds ?? 0))
                .round(),
          )
        : _position;
    // Value semantics posisi/durasi + persen; langkah increase/decrease
    // 10% durasi lewat jalur seek yang sama persis dengan slider visual.
    String seekValueAt(double fraction) {
      if (duration == null || duration.inMilliseconds <= 0) {
        return _time(_position);
      }
      final at = Duration(
        milliseconds: (fraction * duration.inMilliseconds).round(),
      );
      return '${_time(at)} / ${_time(duration)} · '
          '${(fraction * 100).round()}%';
    }

    return Column(
      key: const Key('attachment-audio-preview'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_aapBool(() => rust_aap.aapFailedVisible(failed: _failed)))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: _withFilename(l10n.attachment_audio_failed),
              child: ExcludeSemantics(
                child: Text(
                  l10n.attachment_audio_failed,
                  key: const Key('attachment-audio-error'),
                ),
              ),
            ),
          ),
        if (_seekFailed && !_failed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: _withFilename(l10n.attachment_audio_seek_failed),
              child: ExcludeSemantics(
                child: Text(
                  l10n.attachment_audio_seek_failed,
                  key: const Key('attachment-audio-seek-error'),
                ),
              ),
            ),
          ),
        Row(
          children: [
            if (_aapBool(() => rust_aap.aapLoadingBranch(loading: _loading)))
              Padding(
                padding: const EdgeInsets.all(12),
                // Loading replaces the play button: name the file and
                // announce it as a live region so focus/announcement
                // does not silently fall off the control.
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: _withFilename(l10n.attachment_loading),
                  child: const ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              )
            else
              Semantics(
                container: true,
                button: true,
                enabled: playEnabled,
                label: _withFilename(playLabel),
                onTap: playEnabled ? () => unawaited(_toggle()) : null,
                child: ExcludeSemantics(
                  child: IconButton(
                    key: const Key('attachment-audio-play-pause'),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: playLabel,
                    onPressed: playEnabled ? () => unawaited(_toggle()) : null,
                    icon: Icon(switch (_aapInt(
                      () => rust_aap.aapIconCode(
                        failed: _failed,
                        playing: _playing,
                      ),
                      2,
                    )) {
                      0 => Icons.refresh,
                      1 => Icons.pause,
                      _ => Icons.play_arrow,
                    }),
                  ),
                ),
              ),
            Expanded(
              // Node slider adjustable tunggal: label + value posisi/
              // durasi/persen + increase/decrease 10% (jalur seek sama).
              // Slider visual di-Exclude supaya tidak ada node thumb
              // tanpa label; sentuh/drag visual tidak berubah.
              child: Semantics(
                container: true,
                slider: true,
                enabled: seekEnabled,
                label: _withFilename(l10n.attachment_audio_seek),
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
                      key: const Key('attachment-audio-seek'),
                      value: seekFraction,
                      onChangeStart: seekEnabled ? _scrubStart : null,
                      onChanged: seekEnabled ? _scrubChanged : null,
                      onChangeEnd: seekEnabled ? _scrubEnd : null,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_aapBool(
          () => rust_aap.aapDurationVisible(hasDuration: duration != null),
        ))
          // Terbaca saat difokus, TANPA liveRegion: posisi berubah
          // tiap detik, pengumuman terus-menerus = spam.
          Semantics(
            container: true,
            label:
                '${_withFilename(l10n.attachment_audio_seek)} · '
                '${_time(displayPosition)} / ${_time(duration!)}',
            child: ExcludeSemantics(
              child: Text(
                '${_time(displayPosition)} / ${_time(duration)}',
                key: const Key('attachment-audio-position'),
              ),
            ),
          ),
      ],
    );
  }

  static String _time(Duration value) {
    final seconds = _aapInt(
      () => rust_aap.aapTimeSeconds(value: value.inSeconds),
      359999,
    );
    final minutes = _aapInt(
      () => rust_aap.aapTimeMinutes(seconds: seconds),
      5999,
    );
    final remainder = _aapInt(
      () => rust_aap.aapTimeRemainder(seconds: seconds),
      59,
    );
    final pad = _aapBool(() => rust_aap.aapTimePad(remainder: remainder));
    return '$minutes:${pad ? '0$remainder' : '$remainder'}';
  }
}
