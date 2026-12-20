// Client-direct playback opens its audio player on first playback, never at
// chat mount, gives every player its own id, and releases it on dispose
// (review of 46683e29: the eager player broke chat_history_widget_test).

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart';
import 'package:hermes_android/core/services/client_direct_voice_speaker.dart';
import 'package:hermes_android/core/services/hands_free_speech.dart';
import 'package:hermes_android/core/controllers/hands_free_conversation_controller.dart'
    show HandsFreeSpeechOutcome;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records what reaches the audioplayers platform channels.
class _AudioChannels {
  final created = <String>[];
  final disposed = <String>[];
  final playerCalls = <String>[];
  final globalCalls = <String>[];

  static const _players = MethodChannel('xyz.luan/audioplayers');
  static const _global = MethodChannel('xyz.luan/audioplayers.global');
  static const _globalEvents = EventChannel(
    'xyz.luan/audioplayers.global/events',
  );

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install() {
    _messenger.setMockMethodCallHandler(_global, (call) async {
      globalCalls.add(call.method);
      return null;
    });
    _messenger.setMockStreamHandler(
      _globalEvents,
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    _messenger.setMockMethodCallHandler(_players, (call) async {
      playerCalls.add(call.method);
      final args = (call.arguments as Map?) ?? const {};
      final id = args['playerId']?.toString() ?? '';
      switch (call.method) {
        case 'create':
          created.add(id);
          _messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$id'),
            MockStreamHandler.inline(onListen: (_, _) {}),
          );
        case 'dispose':
          disposed.add(id);
      }
      return null;
    });
  }

  void uninstall() {
    _messenger.setMockMethodCallHandler(_players, null);
    _messenger.setMockMethodCallHandler(_global, null);
    _messenger.setMockStreamHandler(_globalEvents, null);
  }
}

/// Player double for the real sink: completion is driven by the test,
/// every transport call is recorded. The sink under test is the real
/// FlutterDirectVoiceAudioSink; only the platform player is doubled.
class _FakePlayer extends AudioPlayer {
  _FakePlayer(String id) : super(playerId: id);

  final complete = StreamController<void>.broadcast();
  final calls = <String>[];
  bool failPause = false;
  bool failResume = false;

  @override
  Stream<void> get onPlayerComplete => complete.stream;

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async => calls.add('play');

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (failPause) throw StateError('pause failed');
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
    if (failResume) throw StateError('resume failed');
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async => calls.add('dispose');
}

/// Player whose play() blocks on a gate: the sink's starting window.
/// Each play() call gets its own gate, in call order, so a superseding
/// play can be released independently of the stale one it replaced.
class _GatedPlayer extends _FakePlayer {
  _GatedPlayer(super.id);
  final gates = <Completer<void>>[];

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    calls.add('play-start');
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    calls.add('play');
  }
}

/// Player whose pause/resume block on gates, so a test can land a
/// newer transport op while an older one is still in flight.
/// Gates are consumed in call order; fail flags apply after the
/// gate releases.
class _GatedTransportPlayer extends _GatedPlayer {
  _GatedTransportPlayer(super.id);
  final pauseGates = <Completer<void>>[];
  final resumeGates = <Completer<void>>[];
  bool gatePause = false;
  bool gateResume = false;

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (gatePause) {
      final gate = Completer<void>();
      pauseGates.add(gate);
      await gate.future;
    }
    if (failPause) throw StateError('pause failed');
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
    if (gateResume) {
      final gate = Completer<void>();
      resumeGates.add(gate);
      await gate.future;
    }
    if (failResume) throw StateError('resume failed');
  }
}

class _Relay implements VoiceReplySpeaker {
  @override
  Future<bool> prepare() async => true;
  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  }) async => HandsFreeSpeechOutcome.completed;
  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _AudioChannels channels;

  setUp(() {
    SharedPreferences.setMockInitialValues({'verbose_mode': false});
    channels = _AudioChannels()..install();
  });

  tearDown(() => channels.uninstall());

  test('a sink opens no player until it plays', () async {
    final sink = FlutterDirectVoiceAudioSink();
    await pumpEventQueue();
    await sink.stop();
    await pumpEventQueue();
    expect(channels.created, isEmpty);
    expect(channels.globalCalls, isEmpty);
    await sink.dispose();
    expect(channels.disposed, isEmpty);
  });

  test(
    'every sink plays on a player id of its own, released on dispose',
    () async {
      final first = FlutterDirectVoiceAudioSink();
      final second = FlutterDirectVoiceAudioSink();
      final bytes = Uint8List.fromList(const [1, 2, 3]);
      // Playback never finishes against the mocked platform; only the player
      // creation matters here.
      first.play(bytes).ignore();
      second.play(bytes).ignore();
      await pumpEventQueue();
      expect(channels.created, hasLength(2));
      expect(channels.created.toSet(), hasLength(2));
      for (final id in channels.created) {
        expect(id, startsWith('ares-direct-voice-'));
      }
      await first.dispose();
      await second.dispose();
      await pumpEventQueue();
      expect(channels.disposed.toSet(), channels.created.toSet());
    },
  );

  test('real sink pause/resume reach the player exactly once each', () async {
    // Injected player whose play() resolves at once: pause/resume here
    // are post-start (the starting window is E1's deferred path).
    late _FakePlayer player;
    final sink = FlutterDirectVoiceAudioSink(
      create: (id) => player = _FakePlayer(id),
    );
    final bytes = Uint8List.fromList(const [1, 2, 3]);
    sink.play(bytes).ignore();
    await pumpEventQueue();
    await sink.pause();
    await sink.pause(); // second pause is a no-op
    await sink.resume();
    await sink.resume(); // second resume is a no-op
    await pumpEventQueue();
    expect(
      player.calls.where((m) => m == 'pause'),
      hasLength(1),
      reason: 'mutant dropping _player.pause() must fail here',
    );
    expect(
      player.calls.where((m) => m == 'resume'),
      hasLength(1),
      reason: 'mutant dropping _player.resume() must fail here',
    );
    await sink.stop();
    await sink.dispose();
  });

  // D: the real sink settles play() as completed on the player complete
  // event, clears its active/paused state, and a pause or resume tapped
  // after completion reaches no player call.
  test('real sink complete settles play and clears pause state', () async {
    late _FakePlayer player;
    final sink = FlutterDirectVoiceAudioSink(
      create: (id) => player = _FakePlayer(id),
    );
    final bytes = Uint8List.fromList(const [1, 2, 3]);
    final playing = sink.play(bytes);
    await pumpEventQueue();
    expect(player.calls, contains('play'));
    await sink.pause();
    expect(player.calls.where((m) => m == 'pause'), hasLength(1));
    player.complete.add(null);
    expect(
      await playing.timeout(const Duration(seconds: 1)),
      HandsFreeSpeechOutcome.completed,
    );
    await sink.pause();
    await sink.resume();
    expect(
      player.calls.where((m) => m == 'pause'),
      hasLength(1),
      reason: 'pause after complete must not reach the player',
    );
    expect(
      player.calls.where((m) => m == 'resume'),
      isEmpty,
      reason: 'complete cleared paused, so resume is a no-op',
    );
    // A fresh play on the same sink still completes after completion.
    final again = sink.play(bytes);
    await pumpEventQueue();
    player.complete.add(null);
    expect(
      await again.timeout(const Duration(seconds: 1)),
      HandsFreeSpeechOutcome.completed,
    );
    await sink.dispose();
    expect(player.calls, contains('dispose'));
  });

  test(
    'the speaker disposes the sink it created, not an injected one',
    () async {
      final store = VoiceClientConfigStore(
        fetchConfig: () async => {
          'ok': true,
          'stt': {'mode': 'relay'},
          'tts': {
            'mode': 'direct',
            'wire': 'openai-speech',
            'provider': 'openai',
            'base_url': 'https://tts.invalid/v1',
            'api_key': 'fixture-key',
            'model': 'gpt-4o-mini-tts',
            'voice': 'alloy',
          },
        },
        httpClient: MockClient((_) async => http.Response('direct-mp3', 200)),
      );
      addTearDown(store.dispose);
      final speaker = ClientDirectVoiceReplySpeaker(
        store: store,
        scopeKey: 'test',
        fallback: _Relay(),
      );
      expect(channels.created, isEmpty);
      speaker.speak('Hello.', isCurrent: () => true).ignore();
      await pumpEventQueue();
      expect(channels.created, hasLength(1));
      await speaker.dispose();
      await pumpEventQueue();
      expect(channels.disposed, channels.created);
    },
  );

  group('pause/resume throw rollback', () {
    late _FakePlayer player;
    late FlutterDirectVoiceAudioSink sink;
    final bytes = Uint8List.fromList(const [1, 2, 3]);

    setUp(() {
      sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _FakePlayer(id),
      );
    });

    test(
      'pause throw rolls back: retry reaches player, resume no-op',
      () async {
        sink.play(bytes).ignore();
        await pumpEventQueue();
        player.failPause = true;
        await expectLater(sink.pause(), throwsStateError);
        // Rolled back: a second pause is not swallowed as already
        // paused, and resume has nothing to resume.
        await expectLater(sink.pause(), throwsStateError);
        expect(player.calls.where((m) => m == 'pause'), hasLength(2));
        await sink.resume();
        expect(player.calls.where((m) => m == 'resume'), isEmpty);
        player.failPause = false;
        await sink.pause();
        expect(player.calls.where((m) => m == 'pause'), hasLength(3));
        await sink.resume();
        expect(player.calls.where((m) => m == 'resume'), hasLength(1));
        await sink.dispose();
      },
    );

    test(
      'resume throw rolls back: retry reaches player, pause no-op',
      () async {
        sink.play(bytes).ignore();
        await pumpEventQueue();
        await sink.pause();
        player.failResume = true;
        await expectLater(sink.resume(), throwsStateError);
        await expectLater(sink.resume(), throwsStateError);
        expect(player.calls.where((m) => m == 'resume'), hasLength(2));
        await sink.pause();
        expect(
          player.calls.where((m) => m == 'pause'),
          hasLength(1),
          reason: 'still paused after failed resume',
        );
        player.failResume = false;
        await sink.resume();
        expect(player.calls.where((m) => m == 'resume'), hasLength(3));
        await sink.dispose();
      },
    );

    test('deferred pause throw settles canceled, player silenced', () async {
      late _GatedPlayer gated;
      final gatedSink = FlutterDirectVoiceAudioSink(
        create: (id) => gated = _GatedPlayer(id),
      );
      final playing = gatedSink.play(bytes);
      await pumpEventQueue();
      // Pause defers (starting); the apply at start will throw.
      // The player object exists only after play began.
      gated.failPause = true;
      await gatedSink.pause();
      expect(gated.calls, ['play-start']);
      gated.gates.single.complete();
      expect(
        await playing.timeout(const Duration(seconds: 1)),
        HandsFreeSpeechOutcome.canceled,
      );
      await pumpEventQueue();
      expect(gated.calls, [
        'play-start',
        'play',
        'pause',
        'stop',
      ], reason: 'failed deferred pause must not leave audio playing');
      // State cleared: transport no-ops, a fresh play still works.
      await gatedSink.pause();
      await gatedSink.resume();
      expect(gated.calls.where((m) => m == 'pause'), hasLength(1));
      expect(gated.calls.where((m) => m == 'resume'), isEmpty);
      gated.failPause = false;
      final again = gatedSink.play(bytes);
      await pumpEventQueue();
      gated.gates[1].complete();
      await pumpEventQueue();
      gated.complete.add(null);
      expect(await again, HandsFreeSpeechOutcome.completed);
      await gatedSink.dispose();
    });
  });

  group('E1 starting window', () {
    late _GatedPlayer player;
    late FlutterDirectVoiceAudioSink sink;
    final bytes = Uint8List.fromList(const [1, 2, 3]);

    setUp(() {
      sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedPlayer(id),
      );
    });

    test('E1a: pause while starting is deferred, applied at start', () async {
      final playing = sink.play(bytes);
      await pumpEventQueue();
      expect(player.calls, contains('play-start'));
      await sink.pause();
      expect(
        player.calls,
        isNot(contains('pause')),
        reason: 'deferred, not sent into the starting player',
      );
      player.gates.single.complete();
      await pumpEventQueue();
      expect(player.calls, ['play-start', 'play', 'pause']);
      await sink.resume();
      expect(player.calls.last, 'resume');
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    test('E1b: stop while starting cancels and silences the start', () async {
      final playing = sink.play(bytes);
      await pumpEventQueue();
      await sink.stop();
      player.gates.single.complete();
      expect(
        await playing.timeout(const Duration(seconds: 1)),
        HandsFreeSpeechOutcome.canceled,
      );
      await pumpEventQueue();
      // The start resolved after stop: the player must be stopped
      // again, never left playing.
      expect(player.calls.last, 'stop');
      expect(player.calls.where((m) => m == 'pause'), isEmpty);
      await sink.dispose();
    });

    test('E1c: resume while starting cancels the deferred pause', () async {
      final playing = sink.play(bytes);
      await pumpEventQueue();
      await sink.pause();
      await sink.resume();
      player.gates.single.complete();
      await pumpEventQueue();
      expect(player.calls, ['play-start', 'play']);
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    test('E1d: superseded start must not stop the newer active play', () async {
      final stale = sink.play(bytes);
      await pumpEventQueue();
      final current = sink.play(bytes);
      await pumpEventQueue();
      // The superseding play's own stop silenced the stale start;
      // pause now defers against the newer starting window.
      expect(player.calls, ['play-start', 'stop', 'play-start']);
      await sink.pause();
      player.gates[0].complete();
      await pumpEventQueue();
      expect(
        player.calls,
        ['play-start', 'stop', 'play-start', 'play'],
        reason:
            'stale generation resolving must not player.stop() (or '
            'pause) while the newer play is active',
      );
      expect(await stale, HandsFreeSpeechOutcome.canceled);
      player.gates[1].complete();
      await pumpEventQueue();
      // The newer play's deferred pause survived the stale resolve.
      expect(player.calls.last, 'pause');
      await sink.resume();
      player.complete.add(null);
      expect(await current, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    test(
      'E1e: dispose while starting settles canceled, nothing after',
      () async {
        final playing = sink.play(bytes);
        await pumpEventQueue();
        await sink.pause();
        await sink.dispose();
        player.gates.single.complete();
        expect(
          await playing.timeout(const Duration(seconds: 1)),
          HandsFreeSpeechOutcome.canceled,
        );
        await pumpEventQueue();
        expect(
          player.calls,
          ['play-start', 'dispose', 'play'],
          reason:
              'no stop/pause may reach the player after dispose '
              '(the trailing play is the fake recording its gate '
              'release, not a sink call)',
        );
        // Pause state was cleared with dispose: later transport calls
        // stay no-ops and a fresh play is refused as canceled.
        await sink.pause();
        await sink.resume();
        expect(await sink.play(bytes), HandsFreeSpeechOutcome.canceled);
        expect(player.calls, ['play-start', 'dispose', 'play']);
      },
    );

    test(
      'E1f: external stop superseded by a new play stops nothing new',
      () async {
        final stale = sink.play(bytes);
        await pumpEventQueue();
        // External stop and the superseding play race: the stop is
        // still awaiting its subscription cancel when the new play
        // begins, so its player.stop() must be guarded away; only
        // the new play's own initial stop may reach the player.
        final stopping = sink.stop();
        final current = sink.play(bytes);
        await stopping;
        await pumpEventQueue();
        expect(player.calls, ['play-start', 'stop', 'play-start']);
        player.gates[0].complete();
        await pumpEventQueue();
        expect(player.calls, ['play-start', 'stop', 'play-start', 'play']);
        expect(await stale, HandsFreeSpeechOutcome.canceled);
        player.gates[1].complete();
        await pumpEventQueue();
        player.complete.add(null);
        expect(await current, HandsFreeSpeechOutcome.completed);
        await sink.dispose();
      },
    );
  });

  group('transport epoch: stale pause/resume cannot clobber', () {
    final bytes = Uint8List.fromList(const [1, 2, 3]);

    // a: deferred pause applying, resume intervenes, deferred
    // pause then throws: playback the user resumed must not be
    // stopped or settled canceled.
    test('a: deferred pause throw after resume does not stop', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      await sink.pause(); // deferred, still starting
      player.gatePause = true;
      player.failPause = true;
      player.gates.single.complete();
      await pumpEventQueue();
      expect(player.calls, ['play-start', 'play', 'pause']);
      // Resume intervenes while the deferred pause is applying.
      await sink.resume();
      expect(player.calls.last, 'resume');
      player.pauseGates.single.complete();
      await pumpEventQueue();
      expect(
        player.calls,
        isNot(contains('stop')),
        reason: 'stale deferred throw must not stop resumed playback',
      );
      player.complete.add(null);
      expect(
        await playing.timeout(const Duration(seconds: 1)),
        HandsFreeSpeechOutcome.completed,
      );
      await sink.dispose();
    });

    // b: deferred pause applying, resume intervenes, deferred
    // pause then succeeds late: the player must be reconciled
    // back to resumed, not left paused under a resumed flag.
    test('b: deferred pause success after resume reconciles', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      await sink.pause();
      player.gatePause = true;
      player.gates.single.complete();
      await pumpEventQueue();
      await sink.resume();
      player.pauseGates.single.complete();
      await pumpEventQueue();
      expect(
        player.calls,
        ['play-start', 'play', 'pause', 'resume', 'resume'],
        reason:
            'late deferred pause must be undone by a reconcile '
            'resume',
      );
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    // c: pause in flight, resume + pause again land, first pause
    // throws late: the second pause's state must not roll back.
    test('c: stale pause throw does not clobber newer pause', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      player.gates.single.complete();
      await pumpEventQueue();
      player.gatePause = true;
      final stalePause = sink.pause();
      await pumpEventQueue();
      await sink.resume();
      player.gatePause = false;
      await sink.pause();
      expect(player.calls.where((m) => m == 'pause'), hasLength(2));
      player.failPause = true;
      player.pauseGates.single.complete();
      // Stale throw is swallowed, not propagated.
      await stalePause.timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      // Still paused: another pause is a no-op, resume reaches once.
      await sink.pause();
      expect(
        player.calls.where((m) => m == 'pause'),
        hasLength(2),
        reason: 'stale throw rolled back the newer pause',
      );
      await sink.resume();
      expect(player.calls.where((m) => m == 'resume'), hasLength(2));
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    // c2: resume in flight, pause lands, resume succeeds late:
    // reconcile back to paused.
    test('c2: stale resume success reconciles to paused', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      player.gates.single.complete();
      await pumpEventQueue();
      await sink.pause();
      player.gateResume = true;
      final staleResume = sink.resume();
      await pumpEventQueue();
      await sink.pause();
      player.resumeGates.single.complete();
      await staleResume.timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(
        player.calls.where((m) => m == 'pause'),
        hasLength(3),
        reason:
            'late resume success must be undone by a reconcile '
            'pause',
      );
      player.gateResume = false;
      await sink.resume();
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    // d (probe): pause in flight, resume lands, pause lands and
    // its reconcile resume is in flight, pause again lands, then
    // the reconcile resume lands. A single reconcile shot leaves
    // the player resumed under a paused flag; the loop must
    // pause again and converge to the newest desired state.
    test('d: reconcile loop converges after pause-resume-pause', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      player.gates.single.complete();
      await pumpEventQueue();
      player.gatePause = true;
      final stalePause = sink.pause();
      await pumpEventQueue();
      await sink.resume();
      player.gatePause = false;
      player.gateResume = true;
      player.pauseGates.single.complete();
      await pumpEventQueue();
      // Reconcile resume is now in flight; pause again lands.
      expect(player.resumeGates, hasLength(1));
      await sink.pause();
      player.gateResume = false;
      player.resumeGates.single.complete();
      await stalePause.timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(
        player.calls.where((m) => m == 'pause'),
        hasLength(3),
        reason:
            'reconcile resume landed against a newer pause: '
            'the loop must pause again, not stop at one shot',
      );
      expect(player.calls.last, 'pause');
      // Converged paused: pause is a no-op, resume reaches once.
      await sink.pause();
      expect(player.calls.where((m) => m == 'pause'), hasLength(3));
      await sink.resume();
      expect(player.calls.where((m) => m == 'resume'), hasLength(3));
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    // d mirror: resume in flight, pause lands, resume lands and
    // its reconcile pause is in flight, resume again lands, then
    // the reconcile pause lands. The loop must resume again.
    test('d mirror: reconcile loop converges resume-pause-resume', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      player.gates.single.complete();
      await pumpEventQueue();
      await sink.pause();
      player.gateResume = true;
      final staleResume = sink.resume();
      await pumpEventQueue();
      await sink.pause();
      player.gateResume = false;
      player.gatePause = true;
      player.resumeGates.single.complete();
      await pumpEventQueue();
      expect(player.pauseGates, hasLength(1));
      await sink.resume();
      player.gatePause = false;
      player.pauseGates.single.complete();
      await staleResume.timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(
        player.calls.where((m) => m == 'resume'),
        hasLength(3),
        reason:
            'reconcile pause landed against a newer resume: '
            'the loop must resume again, not stop at one shot',
      );
      expect(player.calls.last, 'resume');
      await sink.resume();
      expect(player.calls.where((m) => m == 'resume'), hasLength(3));
      await sink.pause();
      expect(player.calls.where((m) => m == 'pause'), hasLength(4));
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });

    // d deferred: deferred pause applying, resume lands, deferred
    // pause lands and its reconcile resume is in flight, pause
    // again lands, reconcile resume lands. play()'s deferred
    // reconcile must loop to paused too.
    test('d deferred: reconcile loop converges in play', () async {
      late _GatedTransportPlayer player;
      final sink = FlutterDirectVoiceAudioSink(
        create: (id) => player = _GatedTransportPlayer(id),
      );
      final playing = sink.play(bytes);
      await pumpEventQueue();
      await sink.pause(); // deferred, still starting
      player.gatePause = true;
      player.gates.single.complete();
      await pumpEventQueue();
      expect(player.calls, ['play-start', 'play', 'pause']);
      await sink.resume();
      player.gatePause = false;
      player.gateResume = true;
      player.pauseGates.single.complete();
      await pumpEventQueue();
      expect(player.resumeGates, hasLength(1));
      await sink.pause();
      player.gateResume = false;
      player.resumeGates.single.complete();
      await pumpEventQueue();
      expect(
        player.calls,
        ['play-start', 'play', 'pause', 'resume', 'resume', 'pause', 'pause'],
        reason:
            'deferred reconcile resume landed against a newer '
            'pause: the loop must pause again',
      );
      await sink.pause();
      expect(player.calls.where((m) => m == 'pause'), hasLength(3));
      await sink.resume();
      expect(player.calls.last, 'resume');
      player.complete.add(null);
      expect(await playing, HandsFreeSpeechOutcome.completed);
      await sink.dispose();
    });
  });
}
