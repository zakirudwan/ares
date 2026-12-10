import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hermes_android/core/l10n/l10n.dart';
import 'package:video_player/video_player.dart';

import '../render/video_playback_memory.dart';
import '../services/attachment_video_service.dart';

import '../../src/rust/api/attachment_video_preview.dart' as rust_avp;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _avpBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteAvp();
    return f();
  }
}

int _avpInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteAvp();
    return f();
  }
}

bool _avpInit = false;
void _noteAvp() {
  if (!_avpInit) {
    _avpInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Plays only the bytes already fetched by an explicit attachment tap. This
/// widget cannot fetch a remote URL, read a gateway path or access credentials.
class AttachmentVideoPreview extends StatefulWidget {
  const AttachmentVideoPreview({
    super.key,
    required this.bytes,
    required this.extension,
    this.fileStore = const AttachmentVideoFileStore(),
    this.playbackScope,
    this.playbackSource,
  });

  final Uint8List bytes;
  final String extension;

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

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground = _avpBool(
      () => rust_avp.avpForegroundInit(
        lifecycleIsNull: binding.lifecycleState == null,
        resumed: binding.lifecycleState == AppLifecycleState.resumed,
      ),
      () =>
          binding.lifecycleState == null ||
          binding.lifecycleState == AppLifecycleState.resumed,
    );
    _start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Unlike a global RouteObserver, this also follows PopupRoutes above the
    // preview without requiring changes to the app's Navigator configuration.
    _routeCurrent = _avpBool(
      () => rust_avp.avpRouteCurrent(
        routePresent: ModalRoute.isCurrentOf(context) != null,
        routeValue: ModalRoute.isCurrentOf(context) ?? false,
      ),
      () => ModalRoute.isCurrentOf(context) ?? true,
    );
    _syncPlaybackPermission();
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
      () =>
          !identical(oldWidget.bytes, widget.bytes) ||
          oldWidget.extension != widget.extension ||
          !identical(oldWidget.fileStore, widget.fileStore),
    )) {
      _retire();
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPlaybackPermission();
  }

  void _syncPlaybackPermission() {
    final session = _session;
    if (session == null) return;
    unawaited(
      _command(
        session,
        () => session.setPlaybackAllowed(
          _avpBool(
            () => rust_avp.avpPlaybackAllowed(
              foreground: _foreground,
              routeCurrent: _routeCurrent,
            ),
            () => _foreground && _routeCurrent,
          ),
        ),
      ),
    );
  }

  void _start() {
    final session = _session = AttachmentVideoSession(
      fileStore: widget.fileStore,
    );
    _loading = true;
    _failed = false;
    unawaited(
      _open(session, _generation, widget.bytes, widget.extension, _cleanup),
    );
    _syncPlaybackPermission();
  }

  bool _current(AttachmentVideoSession session, int generation) => _avpBool(
    () => rust_avp.avpCurrent(
      mounted: mounted,
      generationEqual: generation == _generation,
      sessionIdentical: identical(session, _session),
    ),
    () => mounted && generation == _generation && identical(session, _session),
  );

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
        () => !_current(session, generation),
      )) {
        await _closeQuietly(session);
        return;
      }
      final ready = await session.open(bytes, extension);
      if (_avpBool(
        () => rust_avp.avpOpenStale(current: _current(session, generation)),
        () => !_current(session, generation),
      )) {
        await _closeQuietly(session);
        return;
      }
      if (_avpBool(
        () => rust_avp.avpOpenNotReady(ready: ready),
        () => !ready,
      )) {
        return;
      }
      final controller = session.controller!;
      await _restorePlayback(session);
      if (_avpBool(
        () => rust_avp.avpOpenStale(current: _current(session, generation)),
        () => !_current(session, generation),
      )) {
        return;
      }
      _listening = controller;
      controller.addListener(_videoChanged);
      setState(() => _loading = false);
      _videoChanged();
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
          () =>
              !(scope == null ||
                  scope.isEmpty ||
                  source == null ||
                  source.isEmpty),
        )
        ? scope
        : null;
  }

  /// The speed this player runs at; restored from the chat's memory.
  var _speed = 1.0;

  /// Puts the player back where this chat last left this source, at its
  /// speed. Playback itself still needs Play.
  Future<void> _restorePlayback(AttachmentVideoSession session) async {
    final chat = _memoryChat;
    if (_avpBool(
      () => rust_avp.avpRestoreBlocked(chatPresent: chat != null),
      () => chat == null,
    )) {
      return;
    }
    final source = widget.playbackSource!;
    final remembered = VideoPlaybackMemory.recall(chat!, source);
    _speed = VideoPlaybackMemory.startSpeed(chat, source);
    if (_avpBool(
      () => rust_avp.avpSpeedApply(speedIsOne: _speed == 1),
      () => _speed != 1,
    )) {
      await session.setPlaybackSpeed(_speed);
    }
    final duration = session.controller?.value.duration ?? Duration.zero;
    final position = remembered?.position ?? Duration.zero;
    if (_avpBool(
      () => rust_avp.avpSeekRestore(
        positionPositive: position > Duration.zero,
        positionBeforeDuration: position < duration,
      ),
      () => position > Duration.zero && position < duration,
    )) {
      await session.seekTo(position);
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
      () =>
          chat != null && controller != null && controller.value.isInitialized,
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
      () => isVideoPlaybackSpeed(speed),
    )) {
      return;
    }
    setState(() => _speed = speed);
    final chat = _memoryChat;
    if (_avpBool(
      () => rust_avp.avpSpeedRememberChat(chatPresent: chat != null),
      () => chat != null,
    )) {
      VideoPlaybackMemory.rememberSpeed(chat!, speed);
    }
    _rememberPlayback(session.controller);
    unawaited(_command(session, () => session.setPlaybackSpeed(speed)));
  }

  void _videoChanged() {
    if (_avpBool(
      () => rust_avp.avpVideoChangedBlocked(mounted: mounted, failed: _failed),
      () => !mounted || _failed,
    )) {
      return;
    }
    final session = _session;
    final controller = session?.controller;
    if (_avpBool(
      () => rust_avp.avpVideoChangedMissing(
        sessionPresent: session != null,
        controllerPresent: controller != null,
      ),
      () => session == null || controller == null,
    )) {
      return;
    }
    if (_avpBool(
      () => rust_avp.avpVideoError(hasError: controller!.value.hasError),
      () => controller!.value.hasError,
    )) {
      _fail(session!, _generation);
      return;
    }
    _rememberPlayback(controller);
    setState(() {});
  }

  Future<void> _command(
    AttachmentVideoSession session,
    Future<void> Function() action,
  ) async {
    final generation = _generation;
    try {
      await action();
    } catch (_) {
      _fail(session, generation);
    }
  }

  void _stopListening() {
    _listening?.removeListener(_videoChanged);
    _listening = null;
  }

  void _fail(AttachmentVideoSession session, int generation) {
    if (_avpBool(
      () => rust_avp.avpFailBlocked(
        current: _current(session, generation),
        failed: _failed,
      ),
      () => !_current(session, generation) || _failed,
    )) {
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
    _rememberPlayback(_session?.controller);
    _generation++;
    _stopListening();
    final session = _session;
    _session = null;
    if (_avpBool(
      () => rust_avp.avpRetireCleanup(sessionPresent: session != null),
      () => session != null,
    )) {
      _joinCleanup(session!);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retire();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_avpBool(
      () => rust_avp.avpFailedShown(failed: _failed),
      () => _failed,
    )) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.attachment_video_failed,
            key: const Key('attachment-video-error'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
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
      () => _loading || session == null || controller == null,
    )) {
      return Center(
        child: Semantics(
          label: l10n.attachment_loading,
          child: const CircularProgressIndicator(),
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
          () => value.aspectRatio.isFinite && value.aspectRatio > 0,
        )
        ? value.aspectRatio
        : 1.0;
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height =
            _avpBool(
              () => rust_avp.avpHeightBounded(
                bounded: constraints.hasBoundedHeight,
              ),
              () => constraints.hasBoundedHeight,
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
                          IconButton(
                            key: const Key('attachment-video-play-pause'),
                            tooltip:
                                _avpInt(
                                      () => rust_avp.avpPlayTooltipCode(
                                        playing: value.isPlaying,
                                      ),
                                      () => value.isPlaying ? 1 : 0,
                                    ) ==
                                    1
                                ? l10n.attachment_video_pause
                                : l10n.attachment_video_play,
                            onPressed: () => unawaited(
                              _command(
                                session!,
                                value.isPlaying
                                    ? session.pause
                                    : session.play,
                              ),
                            ),
                            icon: Icon(switch (_avpInt(
                              () => rust_avp.avpPlayIconCode(
                                playing: value.isPlaying,
                                completed: value.isCompleted,
                                positionAtDuration:
                                    value.position >= value.duration,
                              ),
                              () => value.isPlaying
                                  ? 0
                                  : value.isCompleted ||
                                        value.position >= value.duration
                                  ? 1
                                  : 2,
                            )) {
                              0 => Icons.pause,
                              1 => Icons.replay,
                              _ => Icons.play_arrow,
                            }, color: scheme.onSurface),
                          ),
                          IconButton(
                            key: const Key('attachment-video-mute'),
                            tooltip:
                                _avpInt(
                                      () => rust_avp.avpMuteTooltipCode(
                                        volumeZero: value.volume == 0,
                                      ),
                                      () => value.volume == 0 ? 1 : 0,
                                    ) ==
                                    1
                                ? l10n.attachment_video_unmute
                                : l10n.attachment_video_mute,
                            onPressed: () => unawaited(
                              _command(
                                session!,
                                () => session.setMuted(
                                  _avpBool(
                                    () => rust_avp.avpMuteAction(
                                      volumeZero: value.volume == 0,
                                    ),
                                    () => value.volume != 0,
                                  ),
                                ),
                              ),
                            ),
                            icon: Icon(
                              _avpInt(
                                        () => rust_avp.avpMuteIconCode(
                                          volumeZero: value.volume == 0,
                                        ),
                                        () => value.volume == 0 ? 1 : 0,
                                      ) ==
                                      1
                                  ? Icons.volume_off
                                  : Icons.volume_up,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      Semantics(
                        label: l10n.attachment_video_seek,
                        child: Slider(
                          key: const Key('attachment-video-seek'),
                          value:
                              _avpInt(
                                    () => rust_avp.avpSliderValueCode(
                                      durationPositive:
                                          value.duration.inMilliseconds > 0,
                                    ),
                                    () => value.duration.inMilliseconds > 0
                                        ? 1
                                        : 0,
                                  ) ==
                                  1
                              ? (value.position.inMilliseconds /
                                        value.duration.inMilliseconds)
                                    .clamp(0.0, 1.0)
                              : 0,
                          onChanged:
                              _avpBool(
                                () => rust_avp.avpSliderEnabled(
                                  durationPositive:
                                      value.duration.inMilliseconds > 0,
                                ),
                                () => value.duration.inMilliseconds > 0,
                              )
                              ? (position) => unawaited(
                                  _command(
                                    session!,
                                    () => session.seekTo(
                                      Duration(
                                        milliseconds:
                                            (position *
                                                    value
                                                        .duration
                                                        .inMilliseconds)
                                                .round(),
                                      ),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Semantics(
                        label: l10n.attachment_video_speed,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          children: [
                            for (final speed in videoPlaybackSpeeds)
                              ChoiceChip(
                                key: Key('attachment-video-speed-$speed'),
                                label: Text('${_speedLabel(speed)}×'),
                                selected: _avpBool(
                                  () => rust_avp.avpSpeedSelected(
                                    equal: _speed == speed,
                                  ),
                                  () => _speed == speed,
                                ),
                                onSelected: (_) => _setSpeed(session!, speed),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        '${_timestamp(value.position)} / '
                        '${_timestamp(value.duration)}',
                        key: const Key('attachment-video-position'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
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
            () => speed == speed.roundToDouble() ? 1 : 0,
          ) ==
          1
      ? speed.toStringAsFixed(0)
      : '$speed';

  static String _timestamp(Duration duration) {
    final seconds = _avpInt(
      () => rust_avp.avpTimestampSeconds(seconds: duration.inSeconds),
      () => duration.inSeconds < 0 ? 0 : duration.inSeconds,
    );
    final hours = _avpInt(
      () => rust_avp.avpTimestampHours(seconds: seconds),
      () => seconds ~/ 3600,
    );
    final minutes = _avpInt(
      () => rust_avp.avpTimestampMinutes(seconds: seconds),
      () => (seconds ~/ 60) % 60,
    );
    final remainder = _avpInt(
      () => rust_avp.avpTimestampRemainder(seconds: seconds),
      () => seconds % 60,
    ).toString().padLeft(2, '0');
    if (_avpBool(
      () => rust_avp.avpTimestampHasHours(hours: hours),
      () => hours > 0,
    )) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$remainder';
    }
    final totalMinutes = _avpInt(
      () => rust_avp.avpTimestampTotalMinutes(seconds: seconds),
      () => seconds ~/ 60,
    );
    return '$totalMinutes:$remainder';
  }
}
