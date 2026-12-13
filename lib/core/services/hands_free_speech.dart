import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../parked_automotive.dart';
import '../controllers/hands_free_conversation_controller.dart';
import '../../src/rust/api/speech_live.dart' as rust_sl;

final class _SlPlanError extends StateError {
  _SlPlanError(super.message);
}

/// Rust-only plan code validated to min..max; native failure throws
/// fail-loud, no Dart fallback. Decline codes in range (e.g. -1
/// non-ASCII) stay Dart-authority plain handling at the call site.
int _sl(int Function() f, int max, {int min = 0}) {
  final int code;
  try {
    code = f();
  } on _SlPlanError {
    rethrow;
  } catch (e) {
    throw _SlPlanError('hands_free_speech.dart plan failed: $e');
  }
  if (code < min || code > max) {
    throw _SlPlanError(
      'hands_free_speech.dart plan decline: $code (min $min max $max)',
    );
  }
  return code;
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
    if (_sl(
          () => rust_sl.speechHandlersCode(
            parked: isParkedAutomotive,
            isWeb: kIsWeb,
            platform: defaultTargetPlatform.index,
          ),
          1,
        ) ==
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
    if (_sl(
          () => rust_sl.speechPrepareGate(
            parked: isParkedAutomotive,
            flight: _flight != null,
          ),
          1,
        ) !=
        1) {
      return false;
    }
    try {
      if (await tts.awaitSpeakCompletion(true) != 1) return false;
      if (await tts.setQueueMode(0) != 1) return false;
      final maximum = await tts.getMaxSpeechInputLength;
      return _sl(
            () => rust_sl.speechMaxCode(
              present: maximum != null,
              maximum: maximum ?? 0,
            ),
            1,
          ) ==
          1;
    } on _SlPlanError {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  }) async {
    // -1 decline: non-ASCII text, Dart Unicode trim stays exact.
    final gate = _sl(
      () => rust_sl.speechSpeakGate(
        parked: isParkedAutomotive,
        flight: _flight != null,
        current: isCurrent(),
        text: text,
      ),
      1,
      min: -1,
    );
    if (gate == 0 ||
        gate < 0 &&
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
        _sl(
          () => rust_sl.speechCurrentCode(
            generationEq: generation == _generation,
            current: isCurrent(),
            interruptedDone: interrupted.isCompleted,
          ),
          1,
        ) ==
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
        HandsFreeSpeechOutcome.values.length - 1,
        min: -1,
      );
      return code < 0 ? null : HandsFreeSpeechOutcome.values[code];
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
        HandsFreeSpeechOutcome.values.length - 1,
        min: -1,
      );
      if (maxCode >= 0) {
        return result = HandsFreeSpeechOutcome.values[maxCode];
      }
      for (final chunk in splitSpeechInput(text.trim(), maximum as int)) {
        if (!current()) return result = HandsFreeSpeechOutcome.canceled;
        failure = await step(tts.speak(chunk, focus: true));
        if (failure != null) return result = failure;
      }
      return result = HandsFreeSpeechOutcome.completed;
    } on _SlPlanError {
      rethrow;
    } catch (_) {
      return result = HandsFreeSpeechOutcome.failed;
    } finally {
      deadline.cancel();
      try {
        // Plain fence: finally stop barrier is cleanup, never plan-gated.
        if (result != HandsFreeSpeechOutcome.completed) {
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
        if (!stopped) {
          throw StateError('Playback stop unconfirmed');
        }
      } finally {
        _stopping = null;
      }
    }();
  }

  @override
  Future<void> stop() async {
    // Plain fence: stop cleanup is never plan-gated.
    if (isParkedAutomotive) return;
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
  final List<String> plan;
  try {
    plan = rust_sl.speechSplitPlan(text: text, maximum: maximum);
  } catch (e) {
    throw _SlPlanError('hands_free_speech.dart plan failed: $e');
  }
  // Declines stay Dart-authority: -1 non-ASCII (UTF-16/surrogate/Unicode
  // whitespace exact in Dart), -2 invalid maximum (ArgumentError there).
  if (plan.isNotEmpty && (plan.first == '-1' || plan.first == '-2')) {
    return _splitSpeechInputOriginal(text, maximum);
  }
  return plan;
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
