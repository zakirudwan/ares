// Barge-in: speaking over an ongoing reply-aloud cuts it short. The echo
// guard suppresses the engine's own voice bleeding back into the mic; the
// monitor is opt-in and never starts a turn.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/controllers/hands_free_conversation_controller.dart'
    show HandsFreeSpeechOutcome;
import 'package:hermes_android/core/services/barge_in_monitor.dart';
import 'package:hermes_android/core/services/barge_in_preference.dart';
import 'package:hermes_android/core/services/hands_free_speech.dart';
import 'package:hermes_android/core/utils/barge_echo.dart';
import 'package:hermes_android/nextgen/data/read_aloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_voice_composer_adapter.dart';
import 'package:hermes_android/core/services/voice_composer_adapter.dart';

class _FakeSpeaker implements VoiceReplySpeaker {
  final spoken = <String>[];
  bool gated = false;
  Completer<HandsFreeSpeechOutcome>? gate;
  int stops = 0;

  @override
  Future<bool> prepare() async => true;

  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  }) {
    spoken.add(text);
    if (!isCurrent()) return Future.value(HandsFreeSpeechOutcome.canceled);
    if (gated) {
      final c = gate = Completer<HandsFreeSpeechOutcome>();
      return c.future;
    }
    return Future.value(HandsFreeSpeechOutcome.completed);
  }

  @override
  Future<void> stop() async {
    stops++;
    final c = gate;
    gate = null;
    if (c != null && !c.isCompleted) {
      c.complete(HandsFreeSpeechOutcome.canceled);
    }
  }
}

/// Faithful to the real monitor's speech handling: a stale isCurrent stops it
/// without interrupting, an echo is ignored, an interjection fires once.
class _FakeBargeIn implements BargeInMonitor {
  String? get echoText => _echoText;
  VoidCallback? _onInterrupt;
  bool Function()? _isCurrent;
  String? _echoText;
  bool started = false;
  int stops = 0;

  @override
  Future<bool> start({
    required VoidCallback onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
    void Function()? onDead,
  }) async {
    started = true;
    _onInterrupt = onInterrupt;
    _echoText = echoText;
    _isCurrent = isCurrent;
    return true;
  }

  void speak(String transcript) {
    if (!started) return;
    if (_isCurrent != null && !_isCurrent!()) {
      stop();
      return;
    }
    final echo = _echoText;
    if (echo != null && isLikelyEcho(transcript, echo)) return;
    _consumed = true;
    final callback = _onInterrupt;
    _onInterrupt = null;
    _isCurrent = null;
    _echoText = null;
    callback?.call();
  }

  var _consumed = false;

  @override
  Future<void> stop() async {
    stops++;
    started = false;
    _onInterrupt = null;
    _isCurrent = null;
    _echoText = null;
  }

  bool get consumed => _consumed;
}

/// Adapter stop blocks on a gate, to prove stop() is a real barrier.
class _GatedStopAdapter extends FakeVoiceComposerAdapter {
  Completer<void>? stopGate;
  @override
  Future<void> stop() async {
    stopCount += 1;
    await stopGate?.future;
  }
}

/// Listen never reaches `listening`, so error budget is not reset.
class _SilentAdapter extends FakeVoiceComposerAdapter {
  @override
  Future<void> listen({
    required VoiceResultCallback onResult,
    String? localeId,
  }) async {
    listenCount += 1;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<_FakeBargeIn> monitors;

  BargeInMonitor Function() factory() => () {
    final m = _FakeBargeIn();
    monitors.add(m);
    return m;
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    monitors = [];
    bargeInEnabled.value = false;
  });

  tearDown(() {
    bargeInEnabled.value = false;
  });

  group('echo guard: short partials of the reply being spoken (probe B1)', () {
    const spoken =
        'Sure. Here is the weather for Paris today: sunny with a high of '
        'twenty two degrees and light winds from the west.';

    test("the app's own first words are echo, from the first partial", () {
      for (final partial in [
        'sure',
        'Sure.',
        'sure here',
        'sure here is',
        'sure here is the weather',
        'here is the weather for paris today',
      ]) {
        expect(isLikelyEcho(partial, spoken), isTrue, reason: partial);
      }
    });

    test('a short interjection that is not the opening still interrupts', () {
      for (final partial in ['stop', 'wait', 'no', 'hold on', 'cancel']) {
        expect(isLikelyEcho(partial, spoken), isFalse, reason: partial);
      }
      // A word the reply only starts with is not its opening word.
      expect(isLikelyEcho('no', 'Now I will check the calendar.'), isFalse);
      // Words from later in the reply are not its opening.
      expect(isLikelyEcho('paris', spoken), isFalse);
    });

    test('the read keeps going over its own opening words, and stops for '
        'the user', () async {
      final adapter = FakeVoiceComposerAdapter();
      final monitor = SpeechToTextBargeInMonitor(adapter: adapter);
      var interrupts = 0;
      expect(
        await monitor.start(
          onInterrupt: () => interrupts++,
          echoText: spoken,
          isCurrent: () => true,
        ),
        isTrue,
      );
      await pumpEventQueue();
      adapter.emitPartial('sure');
      adapter.emitPartial('sure here');
      adapter.emitPartial('sure here is the weather');
      expect(interrupts, 0);
      adapter.emitPartial('stop');
      expect(interrupts, 1);
      await monitor.stop();
    });
  });

  group('echo guard', () {
    test('close transcript match is echo', () {
      expect(
        isLikelyEcho(
          'The quick brown fox jumps over the lazy dog',
          'The quick brown fox jumps over the lazy dog',
        ),
        isTrue,
      );
    });

    test('a fragment of a long reply is echo', () {
      expect(
        isLikelyEcho(
          'quick brown fox jumps',
          'In a story about the quick brown fox jumps over the lazy dog we find the quick brown fox jumps again',
        ),
        isTrue,
      );
    });

    test('a genuine interjection is not echo', () {
      expect(
        isLikelyEcho('stop', 'The quick brown fox jumps over the lazy dog'),
        isFalse,
      );
      expect(
        isLikelyEcho(
          'wait, one moment',
          'The quick brown fox jumps over the lazy dog',
        ),
        isFalse,
      );
    });

    test('empty transcript or spoken text is not echo', () {
      expect(isLikelyEcho('', 'hello'), isFalse);
      expect(isLikelyEcho('hello', ''), isFalse);
    });
  });

  group('barge-in during read aloud', () {
    test('the monitor is not started when barge-in is off', () async {
      final fake = _FakeSpeaker()..gated = true;
      final controller = NgReadAloud(speaker: fake, bargeInMonitor: factory());
      addTearDown(controller.dispose);

      final reading = controller.read('a', 'hello world');
      await pumpEventQueue();
      expect(controller.readingKey, 'a');
      expect(monitors, isEmpty);
      await controller.stop();
      await reading;
    });

    test('a spoken utterance cuts the reply without a failure toast', () async {
      bargeInEnabled.value = true;
      final fake = _FakeSpeaker()..gated = true;
      final controller = NgReadAloud(speaker: fake, bargeInMonitor: factory());
      addTearDown(controller.dispose);
      var unavailable = 0;
      controller.onUnavailable = () => unavailable++;

      final reading = controller.read('a', 'hello world');
      await pumpEventQueue();
      expect(monitors, hasLength(1));
      expect(monitors.first.started, isTrue);
      expect(monitors.first.echoText, 'hello world');

      monitors.first.speak('stop');
      await reading;
      expect(controller.readingKey, isNull);
      expect(unavailable, 0);
      expect(fake.stops, greaterThanOrEqualTo(1));
      expect(monitors.first.consumed, isTrue);
    });

    test('a transcript matching the spoken text is not an interrupt', () async {
      bargeInEnabled.value = true;
      final fake = _FakeSpeaker()..gated = true;
      final controller = NgReadAloud(speaker: fake, bargeInMonitor: factory());
      addTearDown(controller.dispose);

      final reading = controller.read(
        'a',
        'The quick brown fox jumps over the lazy dog',
      );
      await pumpEventQueue();
      monitors.first.speak('the quick brown fox jumps over the lazy dog');
      expect(controller.readingKey, 'a');
      // Exactly the claim's stop; the echo path must not stop playback.
      expect(fake.stops, 1);
      // The genuine interjection then cuts the reply.
      monitors.first.speak('stop');
      await reading;
      expect(controller.readingKey, isNull);
    });

    test('the monitor is stopped when the read finishes', () async {
      bargeInEnabled.value = true;
      final fake = _FakeSpeaker();
      final controller = NgReadAloud(speaker: fake, bargeInMonitor: factory());
      addTearDown(controller.dispose);

      final reading = controller.read('a', 'finished text');
      await reading;
      expect(controller.readingKey, isNull);
      expect(monitors, hasLength(1));
      expect(monitors.first.stops, greaterThanOrEqualTo(1));
      expect(monitors.first.consumed, isFalse);
    });

    test('a stale isCurrent stops the monitor itself', () async {
      bargeInEnabled.value = true;
      final fake = _FakeSpeaker();
      final controller = NgReadAloud(speaker: fake, bargeInMonitor: factory());
      addTearDown(controller.dispose);

      final reading = controller.read('a', 'done');
      await reading;
      // Reading ended: the monitor is already stopped and cannot interrupt.
      expect(monitors.first.stops, greaterThanOrEqualTo(1));
      monitors.first.speak('stop');
      // A stale monitor must not fire anything.
      expect(fake.stops, 1);
      expect(controller.readingKey, isNull);
    });
  });

  group('barge restart epoch/session/onDead', () {
    SpeechToTextBargeInMonitor monitor(FakeVoiceComposerAdapter adapter) =>
        SpeechToTextBargeInMonitor(
          adapter: adapter,
          restartDelay: Duration.zero,
          maxConsecutiveErrors: 2,
        );

    test('session end (60s window) re-arms; interrupt still fires', () async {
      final adapter = FakeVoiceComposerAdapter();
      final m = monitor(adapter);
      var interrupts = 0;
      var dead = 0;
      expect(
        await m.start(
          onInterrupt: () => interrupts++,
          echoText: 'long reply being read aloud here',
          isCurrent: () => true,
          onDead: () => dead++,
        ),
        isTrue,
      );
      await pumpEventQueue();
      expect(adapter.listenCount, 1);
      adapter.emitStatus('done');
      await pumpEventQueue();
      expect(adapter.listenCount, 2, reason: 'restart after session end');
      adapter.emitPartial('stop');
      expect(interrupts, 1);
      await pumpEventQueue();
      expect(adapter.listenCount, 2, reason: 'no restart after interrupt');
      expect(dead, 0);
      await m.stop();
    });

    test('error sessions restart bounded, then onDead exactly once', () async {
      final adapter = _SilentAdapter();
      final m = monitor(adapter);
      var dead = 0;
      await m.start(
        onInterrupt: () {},
        isCurrent: () => true,
        onDead: () => dead++,
      );
      await pumpEventQueue();
      expect(adapter.listenCount, 1);
      adapter.emitError('unavailable');
      await pumpEventQueue();
      expect(adapter.listenCount, 2);
      adapter.emitError('unavailable');
      await pumpEventQueue();
      expect(adapter.listenCount, 3);
      adapter.emitError('unavailable');
      await pumpEventQueue();
      expect(dead, 1);
      expect(adapter.listenCount, 3, reason: 'no hot loop after death');
      adapter.emitError('unavailable');
      await pumpEventQueue();
      expect(dead, 1);
      await m.stop();
    });

    test('stop cancels pending restart; stale result ignored', () async {
      final adapter = FakeVoiceComposerAdapter();
      final m = SpeechToTextBargeInMonitor(
        adapter: adapter,
        restartDelay: const Duration(milliseconds: 50),
      );
      var interrupts = 0;
      var dead = 0;
      await m.start(
        onInterrupt: () => interrupts++,
        isCurrent: () => true,
        onDead: () => dead++,
      );
      await pumpEventQueue();
      adapter.emitStatus('done');
      await m.stop();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(adapter.listenCount, 1);
      adapter.emitPartial('stop');
      expect(interrupts, 0);
      expect(dead, 0, reason: 'explicit stop is not death');
    });

    test('stop is a barrier; start waits and keeps its callbacks', () async {
      final adapter = _GatedStopAdapter();
      final m = monitor(adapter);
      var interrupts = 0;
      await m.start(
        onInterrupt: () => interrupts++,
        echoText: 'long reply being read aloud here',
        isCurrent: () => true,
      );
      await pumpEventQueue();
      adapter.stopGate = Completer<void>();
      var stopDone = false;
      final stopping = m.stop().then((_) => stopDone = true);
      var secondStopDone = false;
      final stopping2 = m.stop().then((_) => secondStopDone = true);
      await pumpEventQueue();
      expect(stopDone, isFalse, reason: 'barrier holds until adapter stops');
      expect(secondStopDone, isFalse, reason: 'concurrent stop shares it');
      var restarted = false;
      final restarting = m
          .start(
            onInterrupt: () => interrupts++,
            echoText: 'long reply being read aloud here',
            isCurrent: () => true,
          )
          .then((ok) => restarted = ok);
      await pumpEventQueue();
      expect(restarted, isFalse, reason: 'start waits for the stop barrier');
      adapter.stopGate!.complete();
      adapter.stopGate = null;
      await stopping;
      await stopping2;
      await restarting;
      expect(stopDone, isTrue);
      expect(restarted, isTrue);
      await pumpEventQueue();
      adapter.emitPartial('stop');
      expect(interrupts, 1, reason: 'old stop did not clear new callbacks');
      await m.stop();
    });

    test('stop-start-stop: queued start aborts on newer stop intent', () async {
      final adapter = _GatedStopAdapter();
      final m = monitor(adapter);
      var interrupts = 0;
      await m.start(
        onInterrupt: () => interrupts++,
        echoText: 'long reply being read aloud here',
        isCurrent: () => true,
      );
      await pumpEventQueue();
      expect(adapter.listenCount, 1);
      adapter.stopGate = Completer<void>();
      final stopping = m.stop();
      var restarted = true;
      final restarting = m
          .start(
            onInterrupt: () => interrupts++,
            echoText: 'long reply being read aloud here',
            isCurrent: () => true,
          )
          .then((ok) => restarted = ok);
      await pumpEventQueue();
      // Newer stop intent while the start waits behind the barrier:
      // it shares the same teardown future, but must still win.
      final stoppingAgain = m.stop();
      adapter.stopGate!.complete();
      adapter.stopGate = null;
      await stopping;
      await stoppingAgain;
      await restarting;
      expect(
        restarted,
        isFalse,
        reason: 'start queued before the second stop must not arm',
      );
      await pumpEventQueue();
      expect(adapter.listenCount, 1, reason: 'mic never reopened');
      adapter.emitPartial('stop');
      expect(interrupts, 0);
      // A start issued after that stop is fresh intent and arms again.
      final ok = await m.start(
        onInterrupt: () => interrupts++,
        echoText: 'long reply being read aloud here',
        isCurrent: () => true,
      );
      expect(ok, isTrue);
      await pumpEventQueue();
      expect(adapter.listenCount, 2);
      await m.stop();
    });

    test('stale isCurrent at restart dies honestly', () async {
      final adapter = FakeVoiceComposerAdapter();
      final m = monitor(adapter);
      var current = true;
      var dead = 0;
      await m.start(
        onInterrupt: () {},
        isCurrent: () => current,
        onDead: () => dead++,
      );
      await pumpEventQueue();
      current = false;
      adapter.emitStatus('done');
      await pumpEventQueue();
      expect(dead, 1);
      expect(adapter.listenCount, 1);
    });
  });

  group('becoming-noisy stops read aloud', () {
    test('noisy event stops playback, not a failure', () async {
      final fake = _FakeSpeaker()..gated = true;
      final noisy = StreamController<void>();
      addTearDown(noisy.close);
      final controller = NgReadAloud(
        speaker: fake,
        becomingNoisy: () => noisy.stream,
      );
      addTearDown(controller.dispose);
      var unavailable = 0;
      controller.onUnavailable = () => unavailable++;
      final reading = controller.read('a', 'hello world');
      await pumpEventQueue();
      expect(controller.readingKey, 'a');
      noisy.add(null);
      await reading;
      expect(controller.readingKey, isNull);
      expect(unavailable, 0);
      expect(fake.stops, greaterThanOrEqualTo(1));
    });
  });

  group('BargeInPreferenceStore', () {
    test('defaults off and persists across loads', () async {
      bargeInEnabled.value = false;
      await BargeInPreferenceStore.load();
      expect(bargeInEnabled.value, isFalse);

      await BargeInPreferenceStore.setEnabled(true);
      expect(bargeInEnabled.value, isTrue);
      bargeInEnabled.value = false;
      await BargeInPreferenceStore.load();
      expect(bargeInEnabled.value, isTrue);

      await BargeInPreferenceStore.setEnabled(false);
      expect(bargeInEnabled.value, isFalse);
    });
  });
}
