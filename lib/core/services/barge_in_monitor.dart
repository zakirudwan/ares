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
  Future<bool> start({
    required void Function() onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
  });

  /// Stops listening. Safe to call repeatedly.
  Future<void> stop();
}

class SpeechToTextBargeInMonitor implements BargeInMonitor {
  SpeechToTextBargeInMonitor({VoiceComposerAdapter? adapter})
    : _adapter = adapter ?? createVoiceComposerAdapter();

  final VoiceComposerAdapter _adapter;
  bool _active = false;
  bool _stopping = false;
  bool _consumed = false;
  bool Function()? _isCurrent;
  String? _echoText;
  void Function()? _onInterrupt;

  @override
  Future<bool> start({
    required void Function() onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
  }) async {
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
    final ok = await _adapter.initialize(
      onStatus: (_) {},
      onError: (_) {
        unawaited(stop());
      },
    );
    final startCode = _bargePlan(
      () => rust_barge.bargeStartCode(ok: ok, stopping: _stopping),
    );
    if (startCode != (ok && !_stopping ? 1 : 0)) {
      throw BargeInPlanError('barge start mismatch: $startCode');
    }
    if (startCode == 0) return false;
    _active = true;
    // Fire-and-forget: the monitor's job is to surface speech from the
    // adapter's event path; the listen future completes when recognition
    // ends, which it does not need to hold here.
    unawaited(_listenSafely());
    // A delivered final result with an empty transcript (or no result at
    // all) is not an interrupt; keep the monitor armed until stopped.
    return _active && !_stopping;
  }

  void _onResult(String transcript) {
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

  Future<void> _listenSafely() async {
    try {
      await _adapter.listen(
        // The interrupt path cancels the listen itself; no final result is
        // delivered after the mic is stopped.
        onResult: ({required transcript, required isFinal}) {
          try {
            _onResult(transcript);
          } on BargeInPlanError {
            // Callback path: stop the mic before failing loud.
            unawaited(stop());
            rethrow;
          } on BargeEchoPlanError {
            unawaited(stop());
            rethrow;
          }
        },
      );
    } on BargeInPlanError {
      unawaited(stop());
      rethrow;
    } on BargeEchoPlanError {
      unawaited(stop());
      rethrow;
    } catch (_) {
      unawaited(stop());
    }
  }

  @override
  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    _active = false;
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
    _onInterrupt = null;
    _isCurrent = null;
    _echoText = null;
  }
}
