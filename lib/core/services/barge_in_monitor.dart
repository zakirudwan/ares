import 'dart:async';

import '../utils/barge_echo.dart';
import 'android_voice_composer_adapter.dart';
import 'voice_composer_adapter.dart';
import '../../src/rust/api/barge_desktop_background.dart' as rust_barge;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class BargeInPlanError extends StateError {
  BargeInPlanError(super.message);
}

T _bargePlan<T>(T Function() call) {
  try {
    return call();
  } on BargeInPlanError {
    rethrow;
  } catch (err) {
    throw BargeInPlanError('plan failed: $err');
  }
}

/// A speech monitor that fires [onInterrupt] the moment the user starts
/// speaking during read-aloud playback.
///
/// It is strictly read-aloud interruption — it never submits a turn, never
/// sends audio anywhere and never touches the hands-free controller. The
/// mic is only opened while a reply is being read and only when barge-in is
/// explicitly enabled in settings; the concrete platform path is identical to
/// the composer's dictation path (native on Android, speech_to_text elsewhere).
abstract interface class BargeInMonitor {
  /// Starts the monitor. Returns `false` without side effects when the
  /// platform cannot start it. [echoText] is the text being read aloud; a
  /// transcript that closely matches it is the engine's own voice bleeding
  /// back into the mic, not the user talking, and is ignored.
  /// [onDead] fires exactly once if the monitor gives up while still
  /// armed (recognizer keeps erroring, or the read it guards is stale):
  /// playback continues, but the owner must stop claiming the mic is
  /// live. It never fires for an explicit [stop] or an interrupt.
  Future<bool> start({
    required void Function() onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
    void Function()? onDead,
  });

  /// Stops listening. Safe to call repeatedly.
  Future<void> stop();
}

class SpeechToTextBargeInMonitor implements BargeInMonitor {
  SpeechToTextBargeInMonitor({
    VoiceComposerAdapter? adapter,
    this.restartDelay = const Duration(milliseconds: 300),
    this.maxConsecutiveErrors = 3,
  }) : _adapter = adapter ?? createVoiceComposerAdapter();

  final VoiceComposerAdapter _adapter;

  /// Pause before re-arming after a listen session ends (the recognizer
  /// window is 60 s; a long read needs session after session).
  final Duration restartDelay;

  /// Error restarts allowed in a row before [BargeInMonitor.start]'s
  /// onDead fires. A session that reaches `listening` resets the count,
  /// so the 60 s deadline error re-arms indefinitely while a revoked
  /// permission dies honestly instead of hot-looping the mic.
  final int maxConsecutiveErrors;

  bool _active = false;
  bool _stopping = false;
  bool _consumed = false;
  bool Function()? _isCurrent;
  String? _echoText;
  void Function()? _onInterrupt;
  void Function()? _onDead;
  int _epoch = 0;
  int _session = 0;
  bool _sessionLive = false;
  int _consecutiveErrors = 0;
  bool _deadNotified = false;
  Future<void>? _stopBarrier;

  /// Bumped by every [stop] call, even one that shares an in-flight
  /// teardown barrier. A [start] queued behind that barrier compares
  /// the counter before/after waiting: a stop issued after the start
  /// (stop-start-stop) is newer intent and must abort the queued
  /// start instead of letting it arm the mic once the barrier lifts.
  int _stopIntent = 0;
  Timer? _restartTimer;

  bool _shouldRun(int epoch) =>
      epoch == _epoch &&
      _active &&
      !_stopping &&
      !_consumed &&
      (_isCurrent?.call() ?? true);

  @override
  Future<bool> start({
    required void Function() onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
    void Function()? onDead,
  }) async {
    // Barrier: a start issued while a previous stop is still tearing
    // the adapter down waits for it, so the old stop/cancel cannot kill
    // the new session or clear its callbacks. But a stop issued while
    // this start waits is newer intent (stop-start-stop): abort
    // without arming, or the mic would open after the user stopped it.
    final intentAtStart = _stopIntent;
    final barrier = _stopBarrier;
    if (barrier != null) {
      await barrier;
      if (identical(_stopBarrier, barrier)) _stopBarrier = null;
      if (_stopIntent != intentAtStart) return false;
    }
    final epoch = ++_epoch;
    _restartTimer?.cancel();
    _restartTimer = null;
    _sessionLive = false;
    _consecutiveErrors = 0;
    _deadNotified = false;
    // Pre-validate start codes before adapter/state mutation.
    for (final probeOk in [true, false]) {
      for (final probeStopping in [true, false]) {
        final probe = _bargePlan(
          () => rust_barge.bargeStartCode(ok: probeOk, stopping: probeStopping),
        );
        if (probe != (probeOk && !probeStopping ? 1 : 0)) {
          throw BargeInPlanError('barge start mismatch: $probe');
        }
      }
    }
    _stopping = false;
    _consumed = false;
    _onInterrupt = onInterrupt;
    _echoText = echoText;
    _isCurrent = isCurrent;
    _onDead = onDead;
    final ok = await _adapter.initialize(
      onStatus: (status) => _onStatus(epoch, status),
      onError: (_) => _sessionEnded(epoch, error: true),
    );
    if (epoch != _epoch) return false;
    final startCode = _bargePlan(
      () => rust_barge.bargeStartCode(ok: ok, stopping: _stopping),
    );
    if (startCode != (ok && !_stopping ? 1 : 0)) {
      throw BargeInPlanError('barge start mismatch: $startCode');
    }
    if (startCode == 0) return false;
    _active = true;
    _beginSession(epoch);
    // A delivered final result with an empty transcript (or no result at
    // all) is not an interrupt; keep the monitor armed until stopped.
    return _active && !_stopping;
  }

  void _onResult(int epoch, int session, String transcript) {
    if (epoch != _epoch || session != _session || !_sessionLive) return;
    _consecutiveErrors = 0;
    final text = transcript.trim();
    final echo = _echoText;
    final isCurrent = _isCurrent?.call() ?? false;
    final isEcho = echo != null && isLikelyEcho(text, echo);
    final want = (!_active || _stopping || _consumed || text.isEmpty)
        ? 0
        : (_isCurrent != null && !isCurrent)
        ? 1
        : isEcho
        ? 0
        : 2;
    final code = _bargePlan(
      () => rust_barge.bargeResultCode(
        active: _active,
        stopping: _stopping,
        consumed: _consumed,
        textEmpty: text.isEmpty,
        hasIsCurrent: _isCurrent != null,
        isCurrent: isCurrent,
        hasEcho: echo != null,
        isEcho: isEcho,
      ),
    );
    if (code != want) {
      throw BargeInPlanError('barge result mismatch: $code');
    }
    if (code == 0) return;
    if (code == 1) {
      unawaited(stop());
      return;
    }
    _consumed = true;
    unawaited(stop());
    _onInterrupt?.call();
  }

  void _beginSession(int epoch) {
    if (!_shouldRun(epoch)) {
      if (epoch == _epoch && _active && !_stopping && !_consumed) {
        _die(epoch);
      }
      return;
    }
    final session = ++_session;
    _sessionLive = true;
    unawaited(() async {
      try {
        await _adapter.listen(
          onResult: ({required transcript, required isFinal}) {
            try {
              _onResult(epoch, session, transcript);
            } on BargeInPlanError {
              unawaited(stop());
              rethrow;
            } on BargeEchoPlanError {
              unawaited(stop());
              rethrow;
            }
          },
        );
        // The listen future is a start acknowledgement on both adapter
        // paths; the session ends via status/error, not this future.
      } on BargeInPlanError {
        _die(epoch);
        rethrow;
      } on BargeEchoPlanError {
        _die(epoch);
        rethrow;
      } catch (_) {
        if (session == _session) _sessionEnded(epoch, error: true);
      }
    }());
  }

  void _onStatus(int epoch, String status) {
    if (epoch != _epoch || !_sessionLive) return;
    switch (status) {
      case 'listening':
        _consecutiveErrors = 0;
      case 'done' || 'stopped' || 'canceled':
        _sessionEnded(epoch, error: false);
      default:
        break;
    }
  }

  /// One listen session ended (60 s window, silence, deadline or error).
  /// Re-arm while the read it guards is still current; give up honestly
  /// after [maxConsecutiveErrors] error sessions in a row.
  void _sessionEnded(int epoch, {required bool error}) {
    if (epoch != _epoch || !_sessionLive) return;
    _sessionLive = false;
    if (!_active || _stopping || _consumed) return;
    if (error && ++_consecutiveErrors > maxConsecutiveErrors) {
      _die(epoch);
      return;
    }
    if (!(_isCurrent?.call() ?? true)) {
      _die(epoch);
      return;
    }
    _restartTimer?.cancel();
    _restartTimer = Timer(
      restartDelay * (error ? _consecutiveErrors : 1),
      () => _beginSession(epoch),
    );
  }

  void _die(int epoch) {
    if (epoch != _epoch || _deadNotified) return;
    _deadNotified = true;
    final onDead = _onDead;
    unawaited(stop());
    onDead?.call();
  }

  @override
  Future<void> stop() {
    // Every stop counts as intent, even when it shares the teardown
    // barrier below: a start queued behind that barrier must abort
    // if this stop came after it (see _stopIntent).
    _stopIntent++;
    // Barrier: concurrent callers share one teardown future; awaiting
    // stop() means the adapter really stopped, not just that stopping
    // began.
    return _stopBarrier ??= _stop();
  }

  Future<void> _stop() async {
    _stopping = true;
    _active = false;
    final epoch = ++_epoch;
    _sessionLive = false;
    _restartTimer?.cancel();
    _restartTimer = null;
    try {
      await _adapter.stop();
    } catch (_) {
      // A failed stop must not break the read path.
    }
    try {
      await _adapter.cancel();
    } catch (_) {
      // Best effort.
    }
    // Epoch fence: if a newer start superseded this stop while the
    // adapter was tearing down, its callbacks are not ours to clear.
    if (epoch == _epoch) {
      _onInterrupt = null;
      _isCurrent = null;
      _echoText = null;
      _onDead = null;
    }
  }
}
