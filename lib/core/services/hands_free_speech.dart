import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../parked_automotive.dart';
import '../controllers/hands_free_conversation_controller.dart';
import '../../src/rust/api/speech_live.dart' as rust_sl;
import '../../src/rust/frb_generated.dart' show RustLib;

int? _sl(int Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

/// Injectable playback boundary; production uses ChatScreen's existing instance
/// with its selected voice/rate, not another plugin channel-handler owner.
abstract interface class VoiceReplySpeaker {
  Future<bool> prepare();
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  });
  Future<void> stop();
}

class FlutterVoiceReplySpeaker implements VoiceReplySpeaker {
  FlutterVoiceReplySpeaker(this.tts, {VoiceTimerFactory? timerFactory})
    : _timerFactory =
          timerFactory ?? ((duration, fire) => Timer(duration, fire)) {
    if ((_sl(
              () => rust_sl.speechHandlersCode(
                parked: isParkedAutomotive,
                isWeb: kIsWeb,
                platform: defaultTargetPlatform.index,
              ),
            ) ??
            ((!isParkedAutomotive &&
                    (kIsWeb || defaultTargetPlatform != TargetPlatform.android))
                ? 1
                : 0)) ==
        1) {
      tts.setCancelHandler(() => _end(HandsFreeSpeechOutcome.canceled));
      tts.setErrorHandler((_) => _end(HandsFreeSpeechOutcome.failed));
    }
    // Android's pinned native patch correlates the awaitSpeakCompletion reply
    // with its utterance/epoch/result identity. The upstream 4.2.5 Future alone
    // is not that guarantee. All Android terminal outcomes use that owned reply;
    // uncorrelated callbacks cannot complete OR cancel a replacement operation.
    // Other platforms retain their existing cancellation/error side channels.
  }
  final FlutterTts tts;
  final VoiceTimerFactory _timerFactory;
  Completer<HandsFreeSpeechOutcome>? _interrupted;
  Future<void>? _flight;
  Future<void>? _stopping;
  int _generation = 0;
  void _end(HandsFreeSpeechOutcome outcome) {
    final interrupted = _interrupted;
    if (interrupted != null && !interrupted.isCompleted) {
      interrupted.complete(outcome);
    }
  }

  @override
  Future<bool> prepare() async {
    if ((_sl(
              () => rust_sl.speechPrepareGate(
                parked: isParkedAutomotive,
                flight: _flight != null,
              ),
            ) ??
            ((!isParkedAutomotive && _flight == null) ? 1 : 0)) !=
        1) {
      return false;
    }
    try {
      if (await tts.awaitSpeakCompletion(true) != 1) return false;
      if (await tts.setQueueMode(0) != 1) return false;
      final maximum = await tts.getMaxSpeechInputLength;
      return (_sl(
                () => rust_sl.speechMaxCode(
                  present: maximum != null,
                  maximum: maximum ?? 0,
                ),
              ) ??
              ((maximum != null && maximum >= 2) ? 1 : 0)) ==
          1;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  }) async {
    final gate = _sl(
      () => rust_sl.speechSpeakGate(
        parked: isParkedAutomotive,
        flight: _flight != null,
        current: isCurrent(),
        text: text,
      ),
    );
    if (gate == 0 ||
        (gate == null || gate < 0) &&
            (isParkedAutomotive ||
                _flight != null ||
                !isCurrent() ||
                text.trim().isEmpty)) {
      return HandsFreeSpeechOutcome.unavailable;
    }
    final generation = ++_generation;
    final interrupted = _interrupted = Completer<HandsFreeSpeechOutcome>();
    final deadline = _timerFactory(
      const Duration(minutes: 5),
      () => _end(HandsFreeSpeechOutcome.deadline),
    );
    bool current() =>
        (_sl(
              () => rust_sl.speechCurrentCode(
                generationEq: generation == _generation,
                current: isCurrent(),
                interruptedDone: interrupted.isCompleted,
              ),
            ) ??
            ((generation == _generation &&
                    isCurrent() &&
                    !interrupted.isCompleted)
                ? 1
                : 0)) ==
        1;
    final done = Completer<void>();
    _flight = done.future;
    Future<HandsFreeSpeechOutcome?> step(
      Future<dynamic> operation, {
      bool successCode = true,
    }) async {
      final result = await Future.any<Object?>([
        operation.then<Object?>(
          (value) => value,
          onError: (Object _) => HandsFreeSpeechOutcome.failed,
        ),
        interrupted.future,
      ]);
      final code = _sl(
        () => rust_sl.speechStepCode(
          isOutcome: result is HandsFreeSpeechOutcome,
          outcome: result is HandsFreeSpeechOutcome ? result.index : 0,
          current: current(),
          successCode: successCode,
          resultIsOne: result == 1,
        ),
      );
      if (code != null) {
        return code < 0 ? null : HandsFreeSpeechOutcome.values[code];
      }
      if (result is HandsFreeSpeechOutcome) return result;
      if (!current()) return HandsFreeSpeechOutcome.canceled;
      return successCode && result != 1 ? HandsFreeSpeechOutcome.failed : null;
    }

    HandsFreeSpeechOutcome result = HandsFreeSpeechOutcome.failed;
    try {
      await _stopping;
      if (!current()) return HandsFreeSpeechOutcome.canceled;
      var failure = await step(tts.awaitSpeakCompletion(true));
      if (failure != null) return result = failure;
      failure = await step(tts.setQueueMode(0));
      if (failure != null) return result = failure;
      final maximum = await Future.any<Object?>([
        tts.getMaxSpeechInputLength,
        interrupted.future,
      ]);
      final maxCode = _sl(
        () => rust_sl.speechMaximumCode(
          isOutcome: maximum is HandsFreeSpeechOutcome,
          outcome: maximum is HandsFreeSpeechOutcome ? maximum.index : 0,
          current: current(),
          isInt: maximum is int,
          maximum: maximum is int ? maximum : 0,
        ),
      );
      if (maxCode != null && maxCode >= 0) {
        return result = HandsFreeSpeechOutcome.values[maxCode];
      }
      if (maxCode == null) {
        if (maximum is HandsFreeSpeechOutcome) return result = maximum;
        if (!current()) return result = HandsFreeSpeechOutcome.canceled;
        if (maximum is! int || maximum < 2) {
          return result = HandsFreeSpeechOutcome.unavailable;
        }
      }
      for (final chunk in splitSpeechInput(text.trim(), maximum as int)) {
        if (!current()) return result = HandsFreeSpeechOutcome.canceled;
        failure = await step(tts.speak(chunk, focus: true));
        if (failure != null) return result = failure;
      }
      return result = HandsFreeSpeechOutcome.completed;
    } catch (_) {
      return result = HandsFreeSpeechOutcome.failed;
    } finally {
      deadline.cancel();
      try {
        if ((_sl(() => rust_sl.speechFinallyCode(result: result.index)) ??
                (result != HandsFreeSpeechOutcome.completed ? 1 : 0)) ==
            1) {
          // stop is a native playback barrier, not evidence of successful speech.
          await _stopNative();
        }
      } finally {
        if (identical(_interrupted, interrupted)) _interrupted = null;
        _flight = null;
        done.complete();
      }
    }
  }

  Future<void> _stopNative() {
    return _stopping ??= () async {
      try {
        final stopped = await tts.stop() == 1;
        if ((_sl(() => rust_sl.speechStopCode(resultIsOne: stopped)) ??
                (stopped ? 1 : 0)) !=
            1) {
          throw StateError('Playback stop unconfirmed');
        }
      } finally {
        _stopping = null;
      }
    }();
  }

  @override
  Future<void> stop() async {
    if ((_sl(() => rust_sl.speechStopGate(parked: isParkedAutomotive)) ??
            (isParkedAutomotive ? 0 : 1)) !=
        1) {
      return;
    }
    ++_generation;
    _end(HandsFreeSpeechOutcome.canceled);
    final flight = _flight;
    await _stopNative();
    await flight;
  }
}

/// Split UTF-16 strings without cutting surrogate pairs, respecting Android's
/// maximum input length. Prefer a whitespace boundary without dropping text.
List<String> splitSpeechInput(String text, int maximum) {
  try {
    RustLib.init().catchError((Object _) {});
    final plan = rust_sl.speechSplitPlan(text: text, maximum: maximum);
    if (plan.isEmpty || (plan.first != '-1' && plan.first != '-2')) {
      return plan;
    }
  } catch (_) {}
  return _splitSpeechInputOriginal(text, maximum);
}

List<String> _splitSpeechInputOriginal(String text, int maximum) {
  if (maximum < 2) throw ArgumentError.value(maximum, 'maximum');
  final chunks = <String>[];
  var start = 0;
  while (start < text.length) {
    var end = (start + maximum).clamp(0, text.length);
    if (end < text.length) {
      final last = text.codeUnitAt(end - 1);
      if (last >= 0xd800 && last <= 0xdbff) end--;
      final space = text.lastIndexOf(RegExp(r'\s'), end - 1);
      if (space > start + maximum ~/ 2) end = space + 1;
    }
    chunks.add(text.substring(start, end));
    start = end;
  }
  return chunks;
}
