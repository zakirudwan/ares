import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:uuid/uuid.dart';

import 'client_direct_voice.dart';
import '../controllers/hands_free_conversation_controller.dart';
import 'hands_free_speech.dart';

import '../../src/rust/api/speaker_connector.dart' as rust_sc;

final class _ScPlanError extends StateError {
  _ScPlanError(super.message);
}

/// Rust-only plan code validated to min..max; native failure throws
/// fail-loud, no Dart fallback.
int _sc(int Function() f, int max, {int min = 0}) {
  final int code;
  try {
    code = f();
  } on _ScPlanError {
    rethrow;
  } catch (e) {
    throw _ScPlanError('client_direct_voice_speaker.dart plan failed: $e');
  }
  if (code < min || code > max) {
    throw _ScPlanError(
      'client_direct_voice_speaker.dart plan decline: $code '
      '(min $min max $max)',
    );
  }
  return code;
}

/// Playback boundary for provider-synthesised MP3 bytes. Kept injectable so a
/// test can prove start/stop/cancel without a platform audio device.
abstract interface class DirectVoiceAudioSink {
  Future<HandsFreeSpeechOutcome> play(Uint8List bytes);
  Future<void> stop();
}

/// Optional capability for a sink backed by a player that can pause and resume
/// without losing its position.
abstract interface class PausableDirectVoiceAudioSink {
  Future<void> pause();
  Future<void> resume();
}

/// Plays through one audioplayers player, opened on the first playback and
/// never before: a chat that is only shown (or a test platform without the
/// plugin) has no player at all. Each sink's player has an id of its own, so
/// two chats never drive the same native player.
class FlutterDirectVoiceAudioSink
    implements DirectVoiceAudioSink, PausableDirectVoiceAudioSink {
  FlutterDirectVoiceAudioSink({AudioPlayer Function(String playerId)? create})
    : _create = create ?? ((id) => AudioPlayer(playerId: id));

  final AudioPlayer Function(String playerId) _create;
  AudioPlayer? _player;
  bool _disposed = false;
  bool _paused = false;
  // E1: player.play() is still starting. A pause tapped in this window
  // is deferred and applied the moment playback actually starts; a
  // stop/dispose bumps [_generation] so the starting play cannot
  // resurrect playback after it resolves.
  bool _starting = false;
  int _generation = 0;
  // Per-operation transport epoch: bumped by every pause/resume
  // (and play/stop/dispose/completion). A pause/resume whose
  // player call lands after a newer transport op intervened is
  // stale: its throw must not roll the newer op's state back or
  // stop playback, and its late success must be reconciled to
  // the current desired state instead of clobbering it.
  int _transportEpoch = 0;
  Completer<HandsFreeSpeechOutcome>? _active;
  StreamSubscription<void>? _subscription;

  AudioPlayer _ensurePlayer() =>
      _player ??= _create('ares-direct-voice-${const Uuid().v4()}');

  @override
  Future<HandsFreeSpeechOutcome> play(Uint8List bytes) async {
    await stop();
    final playCode = _sc(
      () => rust_sc.sinkPlayCode(disposed: _disposed),
      1,
      min: -1,
    );
    if (playCode == 1) return HandsFreeSpeechOutcome.canceled;
    _paused = false;
    final player = _ensurePlayer();
    final completer = Completer<HandsFreeSpeechOutcome>();
    _active = completer;
    final generation = ++_generation;
    _transportEpoch++;
    _starting = true;
    _subscription = player.onPlayerComplete.listen((_) {
      // Plain fence: listener completion is cleanup, never plan-gated.
      if (identical(_active, completer)) {
        _active = null;
        _transportEpoch++;
      }
      _paused = false;
      if (!completer.isCompleted) {
        completer.complete(HandsFreeSpeechOutcome.completed);
      }
    });
    try {
      await player.play(BytesSource(bytes, mimeType: 'audio/mpeg'));
    } finally {
      if (generation == _generation) _starting = false;
    }
    if (generation != _generation) {
      // Stale start. Silence the player only when nothing newer owns
      // it: a superseding play is active (its completer is _active)
      // and stopping here would kill the new playback; after dispose
      // no stop/pause may reach the released player at all. The
      // completer already settled as canceled by stop/dispose.
      if (!_disposed && _active == null) await player.stop();
      return HandsFreeSpeechOutcome.canceled;
    }
    if (_paused) {
      // Deferred pause from the starting window. If applying it
      // throws, no level above can be told (pause() already
      // returned): roll the flag back and settle this play as
      // canceled with the player silenced, so speaker/Ng state
      // clears through speak() instead of claiming paused over
      // audible playback. A superseding play owns the player by
      // then and must not be stopped here.
      final epoch = _transportEpoch;
      try {
        await player.pause();
      } catch (_) {
        if (generation != _generation) {
          return HandsFreeSpeechOutcome.canceled;
        }
        if (epoch != _transportEpoch) {
          // A resume (or a newer pause) intervened while the
          // deferred pause was applying: it owns the state now.
          // Do not stop playback the user just resumed, and do
          // not clobber the newer op's flag.
          return completer.future;
        }
        _paused = false;
        try {
          await stop();
        } catch (_) {
          if (identical(_active, completer)) _active = null;
          if (!completer.isCompleted) {
            completer.complete(HandsFreeSpeechOutcome.canceled);
          }
        }
        return HandsFreeSpeechOutcome.canceled;
      }
      // The deferred pause landed (applied: paused). If a resume
      // intervened -- or intervenes again while reconciling --
      // loop to the current desired state instead of clobbering
      // it or leaving the player paused under a resumed flag.
      try {
        await _reconcileTransport(
          appliedPaused: true,
          seenEpoch: epoch,
          generation: generation,
          active: completer,
        );
      } catch (_) {
        if (generation != _generation) {
          return HandsFreeSpeechOutcome.canceled;
        }
        if (_paused) return completer.future;
        _paused = false;
        try {
          await stop();
        } catch (_) {
          if (identical(_active, completer)) _active = null;
          if (!completer.isCompleted) {
            completer.complete(HandsFreeSpeechOutcome.canceled);
          }
        }
        return HandsFreeSpeechOutcome.canceled;
      }
    }
    return completer.future;
  }

  @override
  Future<void> pause() async {
    if (_disposed || _active == null || _paused) return;
    _paused = true;
    final epoch = ++_transportEpoch;
    // Still starting: play() applies the pause once playback begins;
    // pausing the player now would be overwritten by the start.
    if (_starting) return;
    final generation = _generation;
    final active = _active;
    try {
      await _player?.pause();
    } catch (_) {
      // Stale throw: a newer transport op owns the state; swallow
      // it instead of rolling that op back.
      if (epoch != _transportEpoch) return;
      // The player never paused: roll back so a retry reaches it
      // again, unless a newer play/stop already owns the state.
      if (generation == _generation && identical(_active, active)) {
        _paused = false;
      }
      rethrow;
    }
    // Late pause success (applied: paused): if a resume
    // intervened, reconcile -- in a loop, because a further
    // pause can intervene while that reconcile resume is in
    // flight and flip the desired state back (probe d).
    await _reconcileTransport(
      appliedPaused: true,
      seenEpoch: epoch,
      generation: generation,
      active: active,
    );
  }

  @override
  Future<void> resume() async {
    if (_disposed || _active == null || !_paused) return;
    _paused = false;
    final epoch = ++_transportEpoch;
    // Still starting: clearing the flag cancels the deferred pause;
    // the player was never paused. (If the deferred apply is
    // already in flight, play() reconciles via the epoch.)
    if (_starting) return;
    final generation = _generation;
    final active = _active;
    try {
      await _player?.resume();
    } catch (_) {
      if (epoch != _transportEpoch) return;
      // Still paused at the player: roll back so a retry reaches
      // it again, unless a newer play/stop owns the state.
      if (generation == _generation && identical(_active, active)) {
        _paused = true;
      }
      rethrow;
    }
    // Late resume success (applied: resumed): reconcile in a
    // loop to the current desired state, as in pause().
    await _reconcileTransport(
      appliedPaused: false,
      seenEpoch: epoch,
      generation: generation,
      active: active,
    );
  }

  /// Desired-state reconcile loop. [appliedPaused] is the player
  /// state the caller's just-landed operation applied; [_paused]
  /// is the current desired state. A single reconcile shot is
  /// not enough: while it is in flight another pause/resume can
  /// flip the desired state again (pause -> resume -> pause),
  /// and the shot then lands against the newest flag. Loop --
  /// re-reading epoch and desired state after every landed
  /// call -- until applied == desired at a stable epoch, or a
  /// newer play/stop/dispose/completion owns the player. Each
  /// iteration is driven by a user transport op, so the loop
  /// is bounded by taps, never by a retry cap that could exit
  /// unconverged. A reconcile throw at the current epoch rolls
  /// the flag back to the applied state and rethrows; a throw
  /// after the desired state flipped again is swallowed when
  /// it already equals the applied state, else the loop
  /// retries toward the new desired state.
  Future<void> _reconcileTransport({
    required bool appliedPaused,
    required int seenEpoch,
    required int generation,
    required Completer<HandsFreeSpeechOutcome>? active,
  }) async {
    var applied = appliedPaused;
    var seen = seenEpoch;
    while (seen != _transportEpoch &&
        _paused != applied &&
        generation == _generation &&
        identical(_active, active) &&
        !_disposed) {
      seen = _transportEpoch;
      final wantPaused = _paused;
      try {
        if (wantPaused) {
          await _player?.pause();
        } else {
          await _player?.resume();
        }
        applied = wantPaused;
      } catch (_) {
        if (seen != _transportEpoch &&
            generation == _generation &&
            identical(_active, active) &&
            !_disposed) {
          if (_paused == applied) return;
          continue;
        }
        if (generation == _generation && identical(_active, active)) {
          _paused = applied;
        }
        rethrow;
      }
    }
  }

  @override
  Future<void> stop() async {
    final generation = ++_generation;
    _transportEpoch++;
    _starting = false;
    _paused = false;
    final active = _active;
    _active = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    // Guard: a newer play/stop/dispose that began while this stop was
    // awaiting owns the player now; stopping here would kill the new
    // playback (or touch a disposed player). Nothing played yet:
    // there is no player to stop, and none is opened.
    if (generation == _generation && !_disposed) await _player?.stop();
    // Plain fence: completing the active future is cleanup, never
    // plan-gated (stop/dispose must always settle it).
    final stopCode = (active != null && !active.isCompleted) ? 1 : 0;
    if (stopCode == 1) {
      active!.complete(HandsFreeSpeechOutcome.canceled);
    }
  }

  /// Ends playback and releases the native player, if one was opened.
  Future<void> dispose() async {
    // Plain fence: dispose idempotence is cleanup, never plan-gated.
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _transportEpoch++;
    _starting = false;
    _paused = false;
    final player = _player;
    _player = null;
    final active = _active;
    _active = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    // Plain fence: completing the active future is cleanup, never
    // plan-gated (stop/dispose must always settle it).
    final stopCode = (active != null && !active.isCompleted) ? 1 : 0;
    if (stopCode == 1) {
      active!.complete(HandsFreeSpeechOutcome.canceled);
    }
    if (player != null) await player.dispose();
  }
}

/// Uses the profile's client-direct TTS wire when the gateway reports one,
/// otherwise delegates to the existing flutter_tts relay speaker. Provider
/// rejections throw to the caller; they are never silently replayed through
/// the gateway with a different provider.
class ClientDirectVoiceReplySpeaker implements VoiceReplySpeaker {
  ClientDirectVoiceReplySpeaker({
    required this.store,
    required this.scopeKey,
    required this.fallback,
    DirectVoiceAudioSink? sink,
  }) : _ownedSink = sink == null ? FlutterDirectVoiceAudioSink() : null,
       _injectedSink = sink;

  final VoiceClientConfigStore store;
  final String scopeKey;
  final VoiceReplySpeaker fallback;

  bool _paused = false;
  bool _speaking = false;
  Completer<void>? _resumeGate;
  // Bumped when a speak starts/ends and on stop/dispose, so a
  // pause/resume throw that lands after its speak ended cannot
  // roll back a newer speak's pause state.
  int _generation = 0;
  // Per-operation transport epoch, as in the sink: a pause/resume
  // landing after a newer transport op intervened is stale -- its
  // throw is swallowed (no rollback of the newer op) and its late
  // success is reconciled to the current desired state.
  int _transportEpoch = 0;

  bool get supportsPause => _sink is PausableDirectVoiceAudioSink;

  /// The sink this speaker made, and so disposes. An injected sink belongs
  /// to whoever injected it.
  final FlutterDirectVoiceAudioSink? _ownedSink;
  final DirectVoiceAudioSink? _injectedSink;

  DirectVoiceAudioSink get _sink => _injectedSink ?? _ownedSink!;

  /// Resolves this scope's voice config ahead of the reply, so speaking it
  /// does not wait on a gateway round trip once it lands. Call when a spoken
  /// reply becomes expected; a failed read is retried when the reply comes.
  void warm() => unawaited(store.configFor(scopeKey));

  @override
  Future<bool> prepare() {
    warm();
    return fallback.prepare();
  }

  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
    void Function(String segment, int index, int total)? onSegment,
  }) async {
    final voice = (await store.configFor(scopeKey))?.tts;
    if (voice == null) {
      return fallback.speak(text, isCurrent: isCurrent);
    }
    final bytes = await store.synthesize(text);
    final route = _sc(
      () => rust_sc.speakerRouteCode(
        hasVoice: true,
        hasBytes: bytes != null,
        bytesEmpty: bytes?.isEmpty ?? false,
        isCurrent: bytes == null || bytes.isEmpty ? false : isCurrent(),
      ),
      3,
    );
    if (route == 0 || route == 1) {
      return fallback.speak(text, isCurrent: isCurrent);
    }
    if (route == 2) {
      return HandsFreeSpeechOutcome.canceled;
    }
    // One segment: the whole reply, as upstream with segmenting off.
    onSegment?.call(text.trim(), 0, 1);
    _generation++;
    _transportEpoch++;
    _speaking = true;
    try {
      await _waitIfPaused();
      if (!isCurrent()) return HandsFreeSpeechOutcome.canceled;
      return await _sink.play(bytes!);
    } on _ScPlanError {
      rethrow;
    } catch (_) {
      return HandsFreeSpeechOutcome.failed;
    } finally {
      // A pause tapped in the completion window (playback done, caller
      // still clearing progress) must not leak into the next read:
      // reset pause state and release any gate waiter.
      _generation++;
      _transportEpoch++;
      _speaking = false;
      _paused = false;
      final gate = _resumeGate;
      _resumeGate = null;
      gate?.complete();
    }
  }

  Future<void> _waitIfPaused() async {
    while (_paused) {
      _resumeGate ??= Completer<void>();
      await _resumeGate!.future;
    }
  }

  Future<void> pause() async {
    // A pause tapped after speak() finished (teardown window) must not
    // latch state that parks the next read.
    if (!_speaking || _paused) return;
    _paused = true;
    final epoch = ++_transportEpoch;
    final generation = _generation;
    final sink = _sink;
    if (sink is PausableDirectVoiceAudioSink) {
      try {
        await (sink as PausableDirectVoiceAudioSink).pause();
      } catch (_) {
        if (epoch != _transportEpoch) return;
        // Playback never paused: roll back (same speak only) and
        // let the caller roll its own state back too.
        if (generation == _generation) _paused = false;
        rethrow;
      }
      await _reconcileTransport(
        sink as PausableDirectVoiceAudioSink,
        appliedPaused: true,
        seenEpoch: epoch,
        generation: generation,
      );
    }
  }

  Future<void> resume() async {
    if (!_paused) return;
    _paused = false;
    final epoch = ++_transportEpoch;
    final generation = _generation;
    final gate = _resumeGate;
    _resumeGate = null;
    gate?.complete();
    final sink = _sink;
    if (sink is PausableDirectVoiceAudioSink) {
      try {
        await (sink as PausableDirectVoiceAudioSink).resume();
      } catch (_) {
        if (epoch != _transportEpoch) return;
        // Still paused below: roll back (same speak only). The
        // completed gate cannot be un-completed, but
        // _waitIfPaused mints a fresh one while _paused holds.
        if (generation == _generation) _paused = true;
        rethrow;
      }
      await _reconcileTransport(
        sink as PausableDirectVoiceAudioSink,
        appliedPaused: false,
        seenEpoch: epoch,
        generation: generation,
      );
    }
  }

  /// Desired-state reconcile loop, as in the sink: a single
  /// reconcile shot can land against a desired state flipped
  /// again while it was in flight (pause -> resume -> pause),
  /// so re-read epoch/desired after every landed sink call
  /// until applied == desired at a stable epoch, or this speak
  /// ended. Current-epoch throw rolls the flag back to the
  /// applied state and rethrows; a throw after a further flip
  /// is swallowed when desired already equals applied, else
  /// the loop retries toward the new desired state.
  Future<void> _reconcileTransport(
    PausableDirectVoiceAudioSink sink, {
    required bool appliedPaused,
    required int seenEpoch,
    required int generation,
  }) async {
    var applied = appliedPaused;
    var seen = seenEpoch;
    while (seen != _transportEpoch &&
        _paused != applied &&
        _speaking &&
        generation == _generation) {
      seen = _transportEpoch;
      final wantPaused = _paused;
      try {
        if (wantPaused) {
          await sink.pause();
        } else {
          await sink.resume();
        }
        applied = wantPaused;
      } catch (_) {
        if (seen != _transportEpoch && _speaking && generation == _generation) {
          if (_paused == applied) return;
          continue;
        }
        if (generation == _generation && _speaking) _paused = applied;
        rethrow;
      }
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _transportEpoch++;
    _paused = false;
    final gate = _resumeGate;
    _resumeGate = null;
    gate?.complete();
    await _sink.stop();
    await fallback.stop();
  }

  /// Ends playback and releases the player this speaker opened. The relay
  /// fallback is the caller's: its flutter_tts engine outlives this speaker.
  Future<void> dispose() async {
    _generation++;
    _transportEpoch++;
    // Release a speak() parked in _waitIfPaused; dispose must settle it.
    _paused = false;
    final gate = _resumeGate;
    _resumeGate = null;
    gate?.complete();
    try {
      // Plain fence: releasing the owned sink is cleanup, never plan-gated.
      if (_injectedSink == null) await _ownedSink?.dispose();
    } catch (_) {
      // Releasing a player that never finished opening is best effort.
    }
  }
}
