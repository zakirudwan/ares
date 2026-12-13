import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/local_voice_recorder.dart';
import '../services/windows_voice_tools.dart';
import '../services/recording_screen_awake.dart';
import '../../src/rust/api/slash_voice.dart' as rust_sv;

final class _SvPlanError extends StateError {
  _SvPlanError(super.message);
}

/// Rust-only plan code validated to 0..max; native failure throws
/// fail-loud, no Dart fallback.
int _sv(int Function() f, int max) {
  final int code;
  try {
    code = f();
  } on _SvPlanError {
    rethrow;
  } catch (e) {
    throw _SvPlanError('voice_recording_controller.dart plan failed: $e');
  }
  if (code < 0 || code > max) {
    throw _SvPlanError(
      'voice_recording_controller.dart plan decline: $code (max $max)',
    );
  }
  return code;
}

enum VoiceRecordingFailure {
  microphonePermission,
  start,
  stop,
  empty,
  durationLimit,
  resume,
  playback,
  discard,
  submissionUnconfirmed,
  submission,
}

/// One recording draft per chat. Only an accepted prompt deletes the draft.
class VoiceRecordingController extends ChangeNotifier {
  final VoiceRecorder recorder;
  bool recording = false;
  bool hasDraft = false;
  bool busy = false;
  bool playing = false;
  VoiceRecordingFailure? error;
  bool _disposed = false;
  bool _backgrounded = false;
  final _screenAwake = RecordingScreenAwake();
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  late final Future<void> ready = _restore();

  VoiceRecordingController(this.recorder);

  Duration _savedDuration = Duration.zero;
  Duration get elapsed => _savedDuration + _clock.elapsed;
  void _notify() {
    // Plain fence: _notify runs from finally blocks, never plan-gated.
    _screenAwake.setEnabled(recording && !busy && !_backgrounded && !_disposed);
    if (!_disposed) notifyListeners();
  }

  Future<void> _restore() async {
    try {
      hasDraft = await recorder.restore();
      if (hasDraft) _savedDuration = await recorder.duration;
    } on WindowsVoiceToolsPlanError {
      _notify();
      rethrow;
    } catch (_) {
      /* No platform in headless tests. */
    }
    _notify();
  }

  Future<void> start() async {
    await ready;
    if (_sv(
          () => rust_sv.voiceStartCode(
            disposed: _disposed,
            backgrounded: _backgrounded,
            busy: busy,
            recording: recording,
            hasDraft: hasDraft,
          ),
          1,
        ) !=
        1) {
      return;
    }
    busy = true;
    error = null;
    _notify();
    try {
      if (!await recorder.hasPermission(request: true)) {
        error = VoiceRecordingFailure.microphonePermission;
        return;
      }
      if (_disposed || _backgrounded) return;
      await recorder.start();
      if (_disposed || _backgrounded) {
        await recorder.stop();
        return;
      }
      recording = true;
      _savedDuration = Duration.zero;
      _clock
        ..reset()
        ..start();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_sv(
              () => rust_sv.voiceTickCode(
                elapsedMs: elapsed.inMicroseconds / 1000,
              ),
              1,
            ) ==
            1) {
          unawaited(stop());
        } else {
          _notify();
        }
      });
    } catch (_) {
      error = VoiceRecordingFailure.start;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> stop() async {
    if (_sv(() => rust_sv.voiceStopCode(recording: recording, busy: busy), 1) !=
        1) {
      return;
    }
    busy = true;
    _timer?.cancel();
    _clock.stop();
    _notify();
    try {
      await recorder.stop();
      final captured = elapsed;
      hasDraft = await recorder.restore();
      _savedDuration = captured;
      _clock.reset();
      if (!hasDraft) error = VoiceRecordingFailure.empty;
    } catch (_) {
      error = VoiceRecordingFailure.stop;
    } finally {
      recording = false;
      busy = false;
      _notify();
    }
  }

  Future<void> resumeRecording() async {
    await ready;
    final resume = _sv(
      () => rust_sv.voiceResumeCode(
        disposed: _disposed,
        backgrounded: _backgrounded,
        busy: busy,
        recording: recording,
        hasDraft: hasDraft,
        elapsedMs: elapsed.inMicroseconds / 1000,
      ),
      2,
    );
    if (resume == 0) return;
    if (resume == 1) {
      error = VoiceRecordingFailure.durationLimit;
      _notify();
      return;
    }
    busy = true;
    error = null;
    _notify();
    try {
      await recorder.pause();
      playing = false;
      if (!await recorder.hasPermission(request: true)) {
        error = VoiceRecordingFailure.microphonePermission;
        return;
      }
      if (_disposed || _backgrounded) return;
      await recorder.resumeRecording();
      if (_disposed || _backgrounded) {
        await recorder.stop();
        return;
      }
      _savedDuration = elapsed;
      _clock
        ..reset()
        ..start();
      recording = true;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_sv(
              () => rust_sv.voiceTickCode(
                elapsedMs: elapsed.inMicroseconds / 1000,
              ),
              1,
            ) ==
            1) {
          unawaited(stop());
        } else {
          _notify();
        }
      });
    } catch (e) {
      error = VoiceRecordingFailure.resume;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> togglePlayback() async {
    final play = _sv(
      () => rust_sv.voicePlayCode(
        hasDraft: hasDraft,
        busy: busy,
        recording: recording,
        playing: playing,
      ),
      2,
    );
    if (play == 0) return;
    try {
      if (play == 1) {
        await recorder.pause();
        playing = false;
      } else {
        playing = true;
        await recorder.play(() {
          playing = false;
          _notify();
        });
      }
    } catch (_) {
      playing = false;
      error = VoiceRecordingFailure.playback;
    }
    _notify();
  }

  Future<void> discard() async {
    if (_sv(() => rust_sv.voiceDiscardCode(busy: busy), 1) != 1) {
      return;
    }
    busy = true;
    _timer?.cancel();
    _clock.stop();
    _notify();
    try {
      await recorder.discard();
      hasDraft = recording = playing = false;
      _savedDuration = Duration.zero;
      _clock.reset();
      error = null;
    } catch (_) {
      error = VoiceRecordingFailure.discard;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> send({
    required Future<void> Function(String, VoidCallback) submit,
  }) async {
    if (_sv(
          () => rust_sv.voiceSendCode(
            hasDraft: hasDraft,
            busy: busy,
            recording: recording,
            disposed: _disposed,
          ),
          1,
        ) !=
        1) {
      return;
    }
    busy = true;
    error = null;
    _notify();
    var accepted = false;
    var acceptingReceipt = true;
    Future<void>? cleanup;
    try {
      await recorder.pause();
      playing = false;
      final path = await recorder.prepareForSend();
      if (_disposed) return;
      await submit(path, () {
        if (_sv(
              () => rust_sv.voiceReceiptCode(
                accepted: accepted,
                disposed: _disposed,
                accepting: acceptingReceipt,
              ),
              1,
            ) !=
            1) {
          return;
        }
        accepted = true;
        cleanup = recorder.discard().catchError((Object _) {});
        hasDraft = false;
        // The UI becomes the response's Stop button as soon as it is accepted.
        _notify();
      });
      if (!accepted && !_disposed) {
        error = VoiceRecordingFailure.submissionUnconfirmed;
      }
    } on _SvPlanError {
      rethrow;
    } catch (failure) {
      if (!accepted) {
        error = VoiceRecordingFailure.submission;
      }
    } finally {
      acceptingReceipt = false;
      if (accepted) {
        try {
          await cleanup;
        } catch (_) {
          /* Draft cleanup can be retried on opening. */
        }
      }
      busy = false;
      _notify();
    }
  }

  void foreground() {
    _backgrounded = false;
  }

  Future<void> background() async {
    if (_disposed) return;
    _backgrounded = true;
    _screenAwake.setEnabled(false);
    try {
      await stop();
    } finally {
      // Plain fence: background cleanup runs even if a plan throws.
      try {
        await recorder.pause();
      } catch (_) {
        playing = false;
      }
      playing = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _screenAwake.setEnabled(false);
    _timer?.cancel();
    _clock.stop();
    // File survives leaving the screen, until Send or Delete.
    unawaited(recorder.close().catchError((Object _) {}));
    super.dispose();
  }
}
