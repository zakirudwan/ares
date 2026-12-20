// Pause and resume for provider-direct read aloud (#550), restored from
// upstream v5.5.2. Adapted only where this fork's API differs: it has no
// segmented synthesis, segment caption or highlight switch, so a direct
// read is one segment (upstream with segmenting off) and the caption /
// highlight assertions are dropped. Everything else is upstream's test.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/controllers/hands_free_conversation_controller.dart'
    show HandsFreeSpeechOutcome;
import 'package:hermes_android/core/services/barge_in_monitor.dart';
import 'package:hermes_android/core/services/barge_in_preference.dart';
import 'package:hermes_android/core/services/becoming_noisy.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart';
import 'package:hermes_android/core/services/client_direct_voice_speaker.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/hands_free_speech.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/read_aloud.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PausableSink
    implements DirectVoiceAudioSink, PausableDirectVoiceAudioSink {
  int plays = 0;
  int pauses = 0;
  int resumes = 0;
  bool failPause = false;
  bool failResume = false;
  bool gatePause = false;
  bool gateResume = false;
  final pauseGates = <Completer<void>>[];
  final resumeGates = <Completer<void>>[];
  Completer<HandsFreeSpeechOutcome>? active;

  @override
  Future<HandsFreeSpeechOutcome> play(Uint8List bytes) {
    plays++;
    return (active = Completer()).future;
  }

  void finish() => active!.complete(HandsFreeSpeechOutcome.completed);

  @override
  Future<void> pause() async {
    pauses++;
    if (gatePause) {
      final gate = Completer<void>();
      pauseGates.add(gate);
      await gate.future;
    }
    if (failPause) throw StateError('pause failed');
  }

  @override
  Future<void> resume() async {
    resumes++;
    if (gateResume) {
      final gate = Completer<void>();
      resumeGates.add(gate);
      await gate.future;
    }
    if (failResume) throw StateError('resume failed');
  }

  @override
  Future<void> stop() async {
    final playing = active;
    if (playing != null && !playing.isCompleted) {
      playing.complete(HandsFreeSpeechOutcome.canceled);
    }
  }
}

/// A non-direct speaker: the relay or the device engine.
class _PlainSpeaker implements VoiceReplySpeaker {
  Completer<HandsFreeSpeechOutcome>? gate;
  @override
  Future<bool> prepare() async => true;
  @override
  Future<HandsFreeSpeechOutcome> speak(
    String text, {
    required bool Function() isCurrent,
  }) => (gate = Completer()).future;
  @override
  Future<void> stop() async {
    final g = gate;
    if (g != null && !g.isCompleted) {
      g.complete(HandsFreeSpeechOutcome.canceled);
    }
  }
}

/// Barge-in monitor whose teardown blocks on a gate, so a test can assert
/// inside the completion window (playback ended, monitor still stopping).
class _GatedMonitor implements BargeInMonitor {
  final stopGate = Completer<void>();
  int stops = 0;

  @override
  Future<bool> start({
    required void Function() onInterrupt,
    String? echoText,
    bool Function()? isCurrent,
    void Function()? onDead,
  }) async => true;

  @override
  Future<void> stop() {
    stops++;
    return stopGate.future;
  }
}

VoiceClientConfigStore _directStore() => VoiceClientConfigStore(
  fetchConfig: () async => {
    'ok': true,
    'stt': {'mode': 'relay'},
    'tts': {
      'mode': 'direct',
      'wire': 'openai-speech',
      'provider': 'openai',
      'base_url': 'https://tts.invalid/v1',
      'api_key': 'fixture-tts-key',
      'model': 'gpt-4o-mini-tts',
      'voice': 'alloy',
    },
  },
  httpClient: MockClient((_) async => http.Response('mp3', 200)),
);

/// Three paragraphs that each fill most of a 300-character segment.
final _longReply = [
  for (var i = 1; i <= 3; i++) 'Paragraph $i ${'word ' * 50}'.trim(),
].join('\n\n');

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ttsChannel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(ttsChannel, (call) async => 1);
    // Read-aloud subscribes to becoming-noisy on Android (lean final,
    // after this lane's basis); mock the stream so listen/cancel
    // complete instead of erroring as a missing plugin.
    messenger.setMockStreamHandler(
      becomingNoisyChannel,
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(ttsChannel, null);
    messenger.setMockStreamHandler(becomingNoisyChannel, null);
  });

  group('NgReadAloud pause', () {
    late VoiceClientConfigStore store;
    late _PausableSink sink;
    late NgReadAloud controller;

    setUp(() {
      store = _directStore();
      sink = _PausableSink();
      controller = NgReadAloud(
        speaker: ClientDirectVoiceReplySpeaker(
          store: store,
          scopeKey: 'test',
          fallback: _PlainSpeaker(),
          sink: sink,
        ),
      );
    });
    tearDown(() {
      controller.dispose();
      store.dispose();
    });

    test('reports the segment and pauses/resumes playback', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      expect(controller.segmentIndex, 0);
      expect(controller.segmentCount, 1);
      expect(controller.canPause, isTrue);

      await controller.pause();
      expect(controller.paused, isTrue);
      expect(sink.pauses, 1);
      await controller.pause();
      expect(sink.pauses, 1);
      expect(controller.readingKey, 'a');

      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 1);
      await _settle();
      expect(sink.plays, 1);

      sink.finish();
      await reading;
      expect(controller.readingKey, isNull);
      expect(controller.segmentCount, 0);
    });

    // A: pause is synchronous to the sink (window A): the tap must reach
    // the sink before any await, or a completion racing the tap could
    // finish playback while the UI already claims paused.
    test('A: pause reaches the sink synchronously', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      final pausing = controller.pause();
      // No await between the call and these assertions.
      expect(sink.pauses, 1);
      expect(controller.paused, isTrue);
      await pausing;
      expect(sink.pauses, 1);
      await controller.resume();
      sink.finish();
      await reading;
    });

    // B: inside the monitor-teardown window (playback complete, read()
    // still awaiting monitor.stop()) terminal state is already clear and
    // a Pause tap there latches nothing into the next read.
    test('B: pause in monitor teardown window latches nothing', () async {
      bargeInEnabled.value = true;
      addTearDown(() => bargeInEnabled.value = false);
      final monitor = _GatedMonitor();
      final gated = NgReadAloud(
        speaker: ClientDirectVoiceReplySpeaker(
          store: store,
          scopeKey: 'test',
          fallback: _PlainSpeaker(),
          sink: sink,
        ),
        bargeInMonitor: () => monitor,
        becomingNoisy: () => const Stream<void>.empty(),
      );
      addTearDown(gated.dispose);
      var readDone = false;
      final reading = gated.read('a', _longReply).then((_) => readDone = true);
      await _settle();
      expect(gated.canPause, isTrue);
      sink.finish();
      await _settle();
      // Still inside the window: teardown gate not released.
      expect(readDone, isFalse);
      expect(monitor.stops, 1);
      expect(gated.readingKey, isNull);
      expect(gated.canPause, isFalse);
      expect(gated.paused, isFalse);
      await gated.pause();
      expect(gated.paused, isFalse);
      expect(sink.pauses, 0);
      monitor.stopGate.complete();
      await reading.timeout(const Duration(seconds: 1));
      // The next read is not parked by the window tap.
      final second = gated.read('b', _longReply);
      await _settle();
      expect(sink.plays, 2);
      sink.finish();
      await second.timeout(const Duration(seconds: 1));
    });

    // C: the speaker itself guards pause outside an active speak():
    // before any speak and after completion it is a no-op, so no caller
    // ordering can park the next read.
    test('C: speaker pause outside speak() is a no-op', () async {
      final speaker = ClientDirectVoiceReplySpeaker(
        store: store,
        scopeKey: 'test',
        fallback: _PlainSpeaker(),
        sink: sink,
      );
      await speaker.pause();
      expect(sink.pauses, 0);
      final speaking = speaker.speak('Hello.', isCurrent: () => true);
      await _settle();
      expect(sink.plays, 1);
      sink.finish();
      expect(await speaking, HandsFreeSpeechOutcome.completed);
      await speaker.pause();
      expect(sink.pauses, 0);
      final again = speaker.speak('Again.', isCurrent: () => true);
      await _settle();
      expect(sink.plays, 2, reason: 'guarded pause must not park speak()');
      sink.finish();
      expect(await again, HandsFreeSpeechOutcome.completed);
    });

    // P3: a pause/resume throw below must roll every level back:
    // Ng must not claim paused over audible playback, the speaker
    // must not park the next segment, and a retry must reach the
    // sink again (a latched flag would swallow it as a no-op).
    test('P3: pause/resume throw rolls back Ng and speaker', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      expect(controller.canPause, isTrue);
      sink.failPause = true;
      await controller.pause();
      expect(controller.paused, isFalse, reason: 'Ng rolled back');
      expect(sink.pauses, 1);
      await controller.pause();
      expect(sink.pauses, 2, reason: 'retry reaches the sink again');
      expect(controller.paused, isFalse);
      sink.failPause = false;
      await controller.pause();
      expect(controller.paused, isTrue);
      expect(sink.pauses, 3);
      sink.failResume = true;
      await controller.resume();
      expect(controller.paused, isTrue, reason: 'resume rolled back');
      expect(sink.resumes, 1);
      await controller.resume();
      expect(sink.resumes, 2, reason: 'resume retry reaches sink');
      expect(controller.paused, isTrue);
      sink.failResume = false;
      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 3);
      sink.finish();
      await reading;
      expect(controller.readingKey, isNull);
      // The failed pause latched nothing into the next read.
      final second = controller.read('b', _longReply);
      await _settle();
      expect(sink.plays, 2);
      sink.finish();
      await second.timeout(const Duration(seconds: 1));
    });

    test('pause after completion does not park the next read', () async {
      final first = controller.read('a', _longReply);
      await _settle();
      sink.finish();
      await first;
      // Teardown window tap: playback already ended.
      await controller.pause();
      expect(controller.paused, isFalse);
      expect(sink.pauses, 0);
      final second = controller.read('b', _longReply);
      await _settle();
      expect(sink.plays, 2, reason: 'next read must not wait on a gate');
      sink.finish();
      await second.timeout(const Duration(seconds: 1));
    });

    // E2 parity: while synthesis is still running there is no segment
    // yet, so canPause is false and a pause tap latches nothing; once
    // the segment lands, pause is offered.
    test('E2: canPause false during synthesis, true at segment', () async {
      final synthGate = Completer<void>();
      final gatedStore = VoiceClientConfigStore(
        fetchConfig: () async => {
          'ok': true,
          'stt': {'mode': 'relay'},
          'tts': {
            'mode': 'direct',
            'wire': 'openai-speech',
            'provider': 'openai',
            'base_url': 'https://tts.invalid/v1',
            'api_key': 'fixture-tts-key',
            'model': 'gpt-4o-mini-tts',
            'voice': 'alloy',
          },
        },
        httpClient: MockClient((_) async {
          await synthGate.future;
          return http.Response('mp3', 200);
        }),
      );
      addTearDown(gatedStore.dispose);
      final gated = NgReadAloud(
        speaker: ClientDirectVoiceReplySpeaker(
          store: gatedStore,
          scopeKey: 'test',
          fallback: _PlainSpeaker(),
          sink: sink,
        ),
      );
      addTearDown(gated.dispose);
      final reading = gated.read('a', _longReply);
      await _settle();
      expect(gated.readingKey, 'a');
      expect(gated.segmentCount, 0, reason: 'still synthesising');
      expect(gated.canPause, isFalse);
      await gated.pause();
      expect(gated.paused, isFalse);
      expect(sink.pauses, 0);
      synthGate.complete();
      await _settle();
      expect(sink.plays, 1, reason: 'synthesis pause must not park play');
      expect(gated.canPause, isTrue);
      sink.finish();
      await reading.timeout(const Duration(seconds: 1));
    });

    // Transport epoch (speaker + Ng): a pause still in flight at
    // the sink, resume + pause again land, then the first pause
    // throws late. Neither speaker nor Ng may roll the newer
    // pause back to resumed.
    test('epoch: stale pause throw does not clobber newer pause', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      sink.gatePause = true;
      final stalePause = controller.pause();
      await _settle();
      expect(sink.pauses, 1);
      await controller.resume();
      expect(controller.paused, isFalse);
      sink.gatePause = false;
      await controller.pause();
      expect(controller.paused, isTrue);
      expect(sink.pauses, 2);
      sink.failPause = true;
      sink.pauseGates.single.complete();
      await stalePause.timeout(const Duration(seconds: 1));
      await _settle();
      expect(
        controller.paused,
        isTrue,
        reason: 'stale pause throw rolled back the newer pause',
      );
      // Still paused at every level: pause is a no-op, resume
      // reaches the sink exactly once more.
      await controller.pause();
      expect(sink.pauses, 2);
      sink.failPause = false;
      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 2);
      sink.finish();
      await reading;
    });

    // Resume in flight, pause lands, resume succeeds late: the
    // speaker reconciles the sink back to paused.
    test('epoch: stale resume success reconciles sink to paused', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      await controller.pause();
      expect(sink.pauses, 1);
      sink.gateResume = true;
      final staleResume = controller.resume();
      await _settle();
      expect(sink.resumes, 1);
      await controller.pause();
      expect(controller.paused, isTrue);
      expect(sink.pauses, 2);
      sink.resumeGates.single.complete();
      await staleResume.timeout(const Duration(seconds: 1));
      await _settle();
      expect(controller.paused, isTrue);
      expect(
        sink.pauses,
        3,
        reason:
            'late resume success must be undone by a '
            'reconcile pause at the sink',
      );
      sink.gateResume = false;
      await controller.resume();
      expect(controller.paused, isFalse);
      sink.finish();
      await reading;
    });

    // Resume in flight throws late after pause + resume again
    // landed: no level rolls back to paused.
    test('epoch: stale resume throw does not clobber newer resume', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      await controller.pause();
      sink.gateResume = true;
      final staleResume = controller.resume();
      await _settle();
      await controller.pause();
      sink.gateResume = false;
      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 2);
      sink.failResume = true;
      sink.resumeGates.single.complete();
      await staleResume.timeout(const Duration(seconds: 1));
      await _settle();
      expect(
        controller.paused,
        isFalse,
        reason: 'stale resume throw rolled back the newer resume',
      );
      await controller.resume();
      expect(sink.resumes, 2, reason: 'still resumed: resume no-op');
      sink.failResume = false;
      sink.finish();
      await reading;
    });

    // Probe d at the speaker: pause in flight at the sink,
    // resume lands, pause lands and the speaker's reconcile
    // resume is in flight at the sink, pause again lands, then
    // the reconcile resume lands. One shot leaves the sink
    // resumed under paused flags at speaker and Ng; the loop
    // must pause the sink again.
    test('epoch d: speaker reconcile loop converges', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      sink.gatePause = true;
      final stalePause = controller.pause();
      await _settle();
      expect(sink.pauses, 1);
      await controller.resume();
      expect(sink.resumes, 1);
      sink.gatePause = false;
      sink.gateResume = true;
      sink.pauseGates.single.complete();
      await _settle();
      expect(sink.resumeGates, hasLength(1));
      await controller.pause();
      expect(controller.paused, isTrue);
      expect(sink.pauses, 2);
      sink.gateResume = false;
      sink.resumeGates.single.complete();
      await stalePause.timeout(const Duration(seconds: 1));
      await _settle();
      expect(controller.paused, isTrue);
      expect(
        sink.pauses,
        3,
        reason:
            'speaker reconcile resume landed against a newer '
            'pause: the loop must pause the sink again',
      );
      await controller.pause();
      expect(sink.pauses, 3, reason: 'converged paused: no-op');
      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 3);
      sink.finish();
      await reading;
    });

    // Probe d mirror at the speaker: resume in flight, pause
    // lands, resume lands and the reconcile pause is in flight,
    // resume again lands, reconcile pause lands; loop resumes.
    test('epoch d mirror: speaker reconcile loop converges', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      await controller.pause();
      expect(sink.pauses, 1);
      sink.gateResume = true;
      final staleResume = controller.resume();
      await _settle();
      expect(sink.resumes, 1);
      await controller.pause();
      expect(sink.pauses, 2);
      sink.gateResume = false;
      sink.gatePause = true;
      sink.resumeGates.single.complete();
      await _settle();
      expect(sink.pauseGates, hasLength(1));
      await controller.resume();
      expect(controller.paused, isFalse);
      expect(sink.resumes, 2);
      sink.gatePause = false;
      sink.pauseGates.single.complete();
      await staleResume.timeout(const Duration(seconds: 1));
      await _settle();
      expect(controller.paused, isFalse);
      expect(
        sink.resumes,
        3,
        reason:
            'speaker reconcile pause landed against a newer '
            'resume: the loop must resume the sink again',
      );
      await controller.resume();
      expect(sink.resumes, 3, reason: 'converged resumed: no-op');
      sink.finish();
      await reading;
    });

    test('Stop while paused ends the read and clears pause', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      await controller.pause();
      await controller.stop();
      await reading;
      expect(controller.readingKey, isNull);
      expect(controller.paused, isFalse);
      expect(controller.canPause, isFalse);
    });

    test('leaving the chat while paused does not hang the read', () async {
      final reading = controller.read('a', _longReply);
      await _settle();
      await controller.pause();
      sink.finish();
      await _settle();
      final disposing = NgReadAloud(speaker: _PlainSpeaker());
      disposing.dispose();
      controller.dispose();
      await reading.timeout(const Duration(seconds: 1));
      controller = NgReadAloud(speaker: _PlainSpeaker());
    });
  });

  test('a non-direct read offers no pause and ignores one', () async {
    final speaker = _PlainSpeaker();
    final controller = NgReadAloud(speaker: speaker);
    addTearDown(controller.dispose);
    final reading = controller.read('a', 'Hello.');
    await _settle();
    expect(controller.readingKey, 'a');
    expect(controller.canPause, isFalse);
    await controller.pause();
    expect(controller.paused, isFalse);
    await controller.stop();
    await reading;
  });

  group('transcript controls', () {
    Future<(NgChatController, NextGenGateway, NgReadAloud)> pumpChat(
      WidgetTester tester, {
      required NgReadAloud controller,
      Size? size,
      double textScale = 1,
    }) async {
      final prefs = await SharedPreferences.getInstance();
      final conn = SavedConnection(
        id: 'c1',
        label: 'Home',
        host: '10.0.0.5',
        port: 9119,
        apiKey: '',
        desktopGatewayUrl: 'http://10.0.0.5:9119',
        singleLogin: true,
        signInMethod: 'none',
      );
      final gateway = NextGenGateway(conn);
      final chat = NgChatController(gateway, sessionId: 'stored')
        ..runtimeId = 'stored';
      chat.debugApplyHistory([
        {'role': 'user', 'content': 'Q1'},
        {'role': 'assistant', 'content': _longReply},
      ]);
      if (size != null) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: nextGenTheme(Brightness.light, NextGenLook.instance),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: NgScope(
            connManager: ConnectionManager(prefs),
            gateway: gateway,
            connections: [conn],
            switchTo: (_) async {},
            addGateway: () async {},
            signOut: (_) async {},
            reload: () async {},
            signInAgain: () async {},
            child: Scaffold(
              body: NgChatView(
                chat: chat,
                onOpenSidebar: () {},
                onNewChat: () {},
                readAloudFactory: () => controller,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      return (chat, gateway, controller);
    }

    Future<void> teardownChat(
      WidgetTester tester,
      NgChatController chat,
      NextGenGateway gateway,
    ) async {
      await tester.pumpWidget(const SizedBox());
      chat.dispose();
      gateway.dispose();
    }

    Future<void> tapTip(WidgetTester tester, String tooltip) async {
      final target = find.byTooltip(tooltip);
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await tester.pump();
    }

    Future<void> startReading(WidgetTester tester) async {
      await tapTip(tester, 'Read aloud');
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
    }

    testWidgets('direct read shows Pause/Resume and Stop', (tester) async {
      final store = _directStore();
      final sink = _PausableSink();
      final controller = NgReadAloud(
        speaker: ClientDirectVoiceReplySpeaker(
          store: store,
          scopeKey: 'test',
          fallback: _PlainSpeaker(),
          sink: sink,
        ),
      );
      final (chat, gateway, _) = await pumpChat(tester, controller: controller);
      await startReading(tester);

      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Stop'), findsOneWidget);

      await tapTip(tester, 'Pause');
      expect(find.byTooltip('Resume'), findsOneWidget);
      expect(sink.pauses, 1);
      await tapTip(tester, 'Resume');
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(sink.resumes, 1);

      await tapTip(tester, 'Stop');
      await tester.pump();
      expect(find.byTooltip('Pause'), findsNothing);
      expect(find.byTooltip('Read aloud'), findsOneWidget);
      await teardownChat(tester, chat, gateway);
      store.dispose();
    });

    testWidgets('a relay read keeps Stop alone', (tester) async {
      final controller = NgReadAloud(speaker: _PlainSpeaker());
      final (chat, gateway, _) = await pumpChat(tester, controller: controller);
      await startReading(tester);
      expect(find.byTooltip('Stop'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsNothing);
      await teardownChat(tester, chat, gateway);
    });

    testWidgets('320 px wide at 2x text: no overflow while reading', (
      tester,
    ) async {
      final store = _directStore();
      final controller = NgReadAloud(
        speaker: ClientDirectVoiceReplySpeaker(
          store: store,
          scopeKey: 'test',
          fallback: _PlainSpeaker(),
          sink: _PausableSink(),
        ),
      );
      final (chat, gateway, _) = await pumpChat(
        tester,
        controller: controller,
        size: const Size(320, 640),
        textScale: 2,
      );
      final readAloud = find.byTooltip('Read aloud');
      await tester.ensureVisible(readAloud);
      await tester.pump();
      await startReading(tester);
      final pause = find.byTooltip('Pause');
      await tester.ensureVisible(pause);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final box = tester.getSize(
        find.ancestor(of: pause, matching: find.byType(IconButton)).first,
      );
      expect(box.width, greaterThanOrEqualTo(48));
      expect(box.height, greaterThanOrEqualTo(48));
      await teardownChat(tester, chat, gateway);
      store.dispose();
    });
  });
}
