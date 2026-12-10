import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../l10n/l10n.dart';
import '../models/attachment_draft.dart';
import '../services/attachment_audio_service.dart';
import '../utils/attachment_types.dart';
import '../../src/rust/api/attachment_audio_preview.dart' as rust_aap;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _aapBool(bool Function() c, bool Function() f) {
  try { return c(); } catch (_) { _noteAap(); return f(); }
}
int _aapInt(int Function() c, int Function() f) {
  try { return c(); } catch (_) { _noteAap(); return f(); }
}
bool _aapInit = false;
void _noteAap() {
  if (!_aapInit) { _aapInit = true; RustLib.init().catchError((_) {}); }
}
bool _aapValidity(ValueListenable<bool>? v) =>
    _aapBool(() => rust_aap.aapPlayEnabled(present: v != null, value: v?.value ?? false), () => v?.value ?? true);

/// Injection boundary for native/file adapters, not a second playback engine.
class AttachmentAudioEnvironment extends InheritedWidget {
  const AttachmentAudioEnvironment({
    super.key,
    required this.createSession,
    required super.child,
  });
  final AttachmentAudioSession Function() createSession;
  @override
  bool updateShouldNotify(AttachmentAudioEnvironment oldWidget) => _aapBool(() => rust_aap.aapEnvNotify(changed: oldWidget.createSession != createSession), () => oldWidget.createSession != createSession);
}

String attachmentAudioExtension(String filename, [String? mime]) {
  final extension = filename.contains('.')
      ? filename.split('.').last.toLowerCase()
      : '';
  if (_aapBool(() => rust_aap.aapExtensionUseFilename(isAudio: attachmentIsAudio(extension)), () => attachmentIsAudio(extension))) return extension;
  final normalized = mime?.split(';').first.trim().toLowerCase();
  final code = _aapInt(
    () => rust_aap.aapMimeCode(mpeg: normalized == 'audio/mpeg', wav: normalized == 'audio/wav' || normalized == 'audio/x-wav' || normalized == 'audio/wave', ogg: normalized == 'audio/ogg', opus: normalized == 'audio/opus', mp4: normalized == 'audio/mp4' || normalized == 'audio/x-m4a', flac: normalized == 'audio/flac' || normalized == 'audio/x-flac', aac: normalized == 'audio/aac', aiff: normalized == 'audio/aiff' || normalized == 'audio/x-aiff'),
    () => switch (normalized) { 'audio/mpeg' => 0, 'audio/wav' || 'audio/x-wav' || 'audio/wave' => 1, 'audio/ogg' => 2, 'audio/opus' => 3, 'audio/mp4' || 'audio/x-m4a' => 4, 'audio/flac' || 'audio/x-flac' => 5, 'audio/aac' => 6, 'audio/aiff' || 'audio/x-aiff' => 7, _ => -1 },
  );
  return switch (code) { 0 => 'mp3', 1 => 'wav', 2 => 'ogg', 3 => 'opus', 4 => 'm4a', 5 => 'flac', 6 => 'aac', 7 => 'aiff', _ => '' };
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
    if (!_aapBool(() => rust_aap.aapDraftVisible(extensionEmpty: extension.isEmpty), () => extension.isNotEmpty)) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_aapBool(() => rust_aap.aapShowName(showName: showName), () => showName))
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
  }) : assert((loadBytes == null) != (localPath == null));

  final Object sourceIdentity;
  final String extension;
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

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    widget.ownerValidity?.addListener(_authorityChanged);
    _foreground = _aapBool(() => rust_aap.aapForegroundInit(isNull: binding.lifecycleState == null, isResumed: binding.lifecycleState == AppLifecycleState.resumed), () => binding.lifecycleState == null || binding.lifecycleState == AppLifecycleState.resumed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeValue = ModalRoute.isCurrentOf(context);
    _routeCurrent = _aapBool(() => rust_aap.aapRouteCurrent(present: routeValue != null, value: routeValue ?? false, ticker: TickerMode.valuesOf(context).enabled), () => (routeValue ?? true) && TickerMode.valuesOf(context).enabled);
    _syncPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _aapBool(() => rust_aap.aapForegroundState(isResumed: state == AppLifecycleState.resumed), () => state == AppLifecycleState.resumed);
    _syncPermission();
  }

  void _authorityChanged() {
    if (_aapBool(() => rust_aap.aapAuthorityRetire(present: widget.ownerValidity != null, value: widget.ownerValidity?.value ?? false), () => !(widget.ownerValidity?.value ?? true))) {
      _retire();
      if (mounted) setState(() {});
    }
  }

  void _syncPermission() {
    final allowed = _aapBool(() => rust_aap.aapAllowed(foreground: _foreground, route: _routeCurrent), () => _foreground && _routeCurrent);
    if (_aapBool(() => rust_aap.aapEpochBump(allowed: allowed), () => !allowed)) _playIntentEpoch++;
    final session = _session;
    if (_aapBool(() => rust_aap.aapSyncCommand(hasSession: session != null), () => session != null)) {
      unawaited(_command(session!, () => session.setAllowed(allowed)));
    }
  }

  bool _current(AttachmentAudioSession session, int generation) => _aapBool(
        () => rust_aap.aapCurrent(mounted: mounted, present: widget.ownerValidity != null, value: widget.ownerValidity?.value ?? false, identical: identical(_session, session), generationEq: generation == _generation),
        () => mounted && (widget.ownerValidity?.value ?? true) && identical(_session, session) && generation == _generation,
      );

  Future<void> _toggle() async {
    if (!_aapBool(() => rust_aap.aapToggleAdmitted(foreground: _foreground, route: _routeCurrent, present: widget.ownerValidity != null, value: widget.ownerValidity?.value ?? false), () => _foreground && _routeCurrent && (widget.ownerValidity?.value ?? true))) {
      return;
    }
    final playIntent = _playIntentEpoch;
    final existing = _session;
    if (_aapBool(() => rust_aap.aapExistingBranch(hasExisting: existing != null, failed: _failed), () => existing != null && !_failed)) {
      final replay = _aapBool(() => rust_aap.aapReplay(hasDuration: _duration != null, positionGe: _duration != null && _position >= _duration!), () => _duration != null && _position >= _duration!);
      final actionCode = _aapInt(() => rust_aap.aapToggleActionCode(playing: _playing), () => _playing ? 0 : 1);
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
    final loader = widget.loadBytes ?? () => session.fileStore.readLocal(path!);
    final extension = widget.extension;
    setState(() {
      _loading = true;
      _failed = false;
    });
    _syncPermission();
    try {
      await _cleanup.timeout(const Duration(seconds: 20));
      if (!_aapBool(() => rust_aap.aapCleanupProceed(current: _current(session, generation)), () => _current(session, generation))) return;
      final ready = await session
          .open(loader, extension)
          .timeout(const Duration(seconds: 20));
      if (!_aapBool(() => rust_aap.aapOpenProceed(current: _current(session, generation), ready: ready), () => _current(session, generation) && ready)) return;
      final player = session.player!;
      void changed(VoidCallback change) {
        if (_aapBool(() => rust_aap.aapChangedGate(current: _current(session, generation), failed: _failed), () => _current(session, generation) && !_failed)) setState(change);
      }

      void streamError(Object _, StackTrace _) {
        if (_aapBool(() => rust_aap.aapStreamErrorGate(current: _current(session, generation)), () => _current(session, generation))) _fail(session);
      }

      _subscriptions.addAll([
        player.onPlayerStateChanged.listen(
          (state) => changed(() {
            _playing = _aapBool(() => rust_aap.aapPlayingState(isPlaying: state == PlayerState.playing), () => state == PlayerState.playing);
            if (_aapBool(() => rust_aap.aapCompleted(isCompleted: state == PlayerState.completed), () => state == PlayerState.completed)) {
              _position = _duration ?? _position;
            }
          }),
          onError: streamError,
        ),
        player.onDurationChanged.listen(
          (value) => changed(() => _duration = value),
          onError: streamError,
        ),
        player.onPositionChanged.listen(
          (value) => changed(() => _position = value),
          onError: streamError,
        ),
        player.eventStream.listen((_) {}, onError: streamError),
      ]);
      final duration = await player.getDuration().timeout(
        const Duration(seconds: 5),
      );
      if (!_aapBool(() => rust_aap.aapDurationProceed(current: _current(session, generation)), () => _current(session, generation))) return;
      setState(() {
        _duration = duration;
        _loading = false;
      });
      // A Play tap admitted before suspension must not borrow permission
      // from a later foreground/uncovered route after a held load completes.
      if (_aapBool(() => rust_aap.aapPlayAfterLoad(intentEq: playIntent == _playIntentEpoch, foreground: _foreground, route: _routeCurrent), () => playIntent == _playIntentEpoch && _foreground && _routeCurrent)) {
        await _command(
          session,
          () => session.play(playIntent: arbitrationIntent),
        );
      }
    } catch (_) {
      if (_current(session, generation)) _fail(session);
    }
  }

  Future<void> _command(
    AttachmentAudioSession session,
    Future<void> Function() action,
  ) async {
    final generation = _generation;
    try {
      await action();
    } catch (_) {
      if (_aapBool(() => rust_aap.aapCommandFailGate(current: _current(session, generation)), () => _current(session, generation))) _fail(session);
    }
  }

  void _fail(AttachmentAudioSession session) {
    _retire();
    if (_aapBool(() => rust_aap.aapFailSetState(mounted: mounted), () => mounted)) setState(() => _failed = true);
  }

  void _retire() {
    _generation++;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final session = _session;
    _session = null;
    if (_aapBool(() => rust_aap.aapRetireClose(hasSession: session != null), () => session != null)) {
      final closing = session!.close().catchError((Object _) {});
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
    if (_aapBool(() => rust_aap.aapValidityChanged(changed: oldWidget.ownerValidity != widget.ownerValidity), () => oldWidget.ownerValidity != widget.ownerValidity)) {
      oldWidget.ownerValidity?.removeListener(_authorityChanged);
      widget.ownerValidity?.addListener(_authorityChanged);
    }
    if (_aapBool(() => rust_aap.aapDidUpdateRetire(validity: oldWidget.ownerValidity != widget.ownerValidity, identity: oldWidget.sourceIdentity != widget.sourceIdentity, path: oldWidget.localPath != widget.localPath, extension_: oldWidget.extension != widget.extension), () => oldWidget.ownerValidity != widget.ownerValidity || oldWidget.sourceIdentity != widget.sourceIdentity || oldWidget.localPath != widget.localPath || oldWidget.extension != widget.extension)) {
      _retire();
      _failed = false;
    }
  }

  @override
  void dispose() {
    widget.ownerValidity?.removeListener(_authorityChanged);
    WidgetsBinding.instance.removeObserver(this);
    _retire();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final duration = _duration;
    return Column(
      key: const Key('attachment-audio-preview'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_aapBool(() => rust_aap.aapFailedVisible(failed: _failed), () => _failed))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              l10n.attachment_audio_failed,
              key: const Key('attachment-audio-error'),
            ),
          ),
        Row(
          children: [
            if (_aapBool(() => rust_aap.aapLoadingBranch(loading: _loading), () => _loading))
              Padding(
                padding: const EdgeInsets.all(12),
                child: Semantics(
                  label: l10n.attachment_loading,
                  child: const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              IconButton(
                key: const Key('attachment-audio-play-pause'),
                tooltip: switch (_aapInt(() => rust_aap.aapTooltipCode(failed: _failed, playing: _playing), () => _failed ? 0 : (_playing ? 1 : 2))) { 0 => l10n.attachment_retry, 1 => l10n.attachment_video_pause, _ => l10n.attachment_video_play },
                onPressed: _aapValidity(widget.ownerValidity)
                    ? () => unawaited(_toggle())
                    : null,
                icon: Icon(
                  switch (_aapInt(() => rust_aap.aapIconCode(failed: _failed, playing: _playing), () => _failed ? 0 : (_playing ? 1 : 2))) { 0 => Icons.refresh, 1 => Icons.pause, _ => Icons.play_arrow },
                ),
              ),
            Expanded(
              child: Semantics(
                label: l10n.attachment_audio_seek,
                child: Slider(
                  key: const Key('attachment-audio-seek'),
                  value: _aapBool(() => rust_aap.aapSeekValueActive(hasDuration: duration != null, positive: duration != null && duration.inMilliseconds > 0), () => duration != null && duration.inMilliseconds > 0)
                      ? (_position.inMilliseconds / duration!.inMilliseconds)
                            .clamp(0.0, 1.0)
                      : 0,
                  onChanged:
                      _aapBool(() => rust_aap.aapSeekEnabled(present: widget.ownerValidity != null, value: widget.ownerValidity?.value ?? false, loading: _loading, hasDuration: duration != null, positive: duration != null && duration.inMilliseconds > 0, hasSession: _session != null), () => (widget.ownerValidity?.value ?? true) && !_loading && duration != null && duration.inMilliseconds > 0 && _session != null)
                      ? (value) {
                          final session = _session!;
                          unawaited(
                            _command(
                              session,
                              () => session.seek(
                                Duration(
                                  milliseconds:
                                      (value * duration!.inMilliseconds).round(),
                                ),
                              ),
                            ),
                          );
                        }
                      : null,
                ),
              ),
            ),
          ],
        ),
        if (_aapBool(() => rust_aap.aapDurationVisible(hasDuration: duration != null), () => duration != null))
          Text(
            '${_time(_position)} / ${_time(duration!)}',
            key: const Key('attachment-audio-position'),
          ),
      ],
    );
  }

  static String _time(Duration value) {
    final seconds = _aapInt(() => rust_aap.aapTimeSeconds(value: value.inSeconds), () => value.inSeconds.clamp(0, 359999));
    final minutes = _aapInt(() => rust_aap.aapTimeMinutes(seconds: seconds), () => seconds ~/ 60);
    final remainder = _aapInt(() => rust_aap.aapTimeRemainder(seconds: seconds), () => seconds % 60);
    final pad = _aapBool(() => rust_aap.aapTimePad(remainder: remainder), () => remainder < 10);
    return '$minutes:${pad ? '0$remainder' : '$remainder'}';
  }
}
