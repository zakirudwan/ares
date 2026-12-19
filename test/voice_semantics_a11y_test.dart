// Voice semantics: mute toggled state, wake toggle tap+long-press,
// elapsed time that must NOT be a live region (re-announced per
// second), and Stop/Cancel invoked through their semantics actions.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/controllers/voice_composer_controller.dart';
import 'package:hermes_android/core/services/gateway_wake_word.dart';
import 'package:hermes_android/core/services/gpt_live_conversation.dart';
import 'package:hermes_android/core/services/voice_live_engine.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/widgets/gateway_wake_controls.dart';
import 'package:hermes_android/core/widgets/voice_composer_controls.dart';
import 'package:hermes_android/core/widgets/voice_live_controls.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

import 'support/fake_voice_composer_adapter.dart';

class _FakeConversation implements LiveConversation {
  @override
  bool get active => true;
  @override
  String? get sessionId => 'a11y-session';
  @override
  String? get delegationId => null;
  @override
  Future<bool> start({List<Map<String, dynamic>>? history}) async => true;
  @override
  void speak(String text, {String? delegationId}) {}
  @override
  void think(String text, {String? delegationId}) {}
  @override
  void instruct(String text) {}
  @override
  void setMuted(bool muted) {}
  @override
  Future<void> close() async {}
  @override
  Future<void> forceClose(String reason, [int? usageSeconds]) async {}
  @override
  void dispose() {}
  @override
  void Function(String id, Map<String, String> prompt)? onDelegation;
  @override
  void Function(LiveFragment fragment)? onTranscript;
  @override
  void Function(String message, bool fatal)? onError;
  @override
  void Function(String reason, int? usageSeconds)? onClosed;
}

class _FakeTransport implements GptLiveTransport {
  @override
  Future<Object?> status() async => {'mode': 'gpt-live', 'available': true};
  @override
  Future<Object?> createSession({
    required String sdp,
    List<Map<String, dynamic>>? history,
  }) async => null;
  @override
  void dispose() {}
}

class _WakeHarness {
  final calls = <String>[];
  final events = StreamController<StreamEvent>.broadcast();
  final ready = StreamController<void>.broadcast();
  GatewayWakeTransport get transport => GatewayWakeTransport(
    connectionId: 'a11y-wake',
    profile: null,
    events: events.stream,
    ready: ready.stream,
    isConnected: () => true,
    call: (method, params, {timeout = const Duration(seconds: 30)}) async {
      calls.add(method);
      if (method == 'wake.status') {
        return const {
          'available': true,
          'enabled': true,
          'listening': true,
          'phrase': 'hey hermes',
        };
      }
      return {'ok': true};
    },
  );
  void dispose() {
    events.close();
    ready.close();
  }
}

class _SilentPcmSource implements WakeClientPcmSource {
  @override
  Future<bool> hasPermission({bool request = false}) async => true;
  @override
  Future<List<WakeClientInputDevice>> listInputDevices() async => const [];
  @override
  Future<WakeClientPcmSession> startStream({
    required int sampleRate,
    WakeClientInputDevice? device,
  }) async => _NoFrames();
}

class _NoFrames implements WakeClientPcmSession {
  @override
  Stream<Uint8List> get pcmInt16Le => const Stream<Uint8List>.empty();
  @override
  Future<void> stop() async {}
}

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('mute exposes toggled state and tap action', (tester) async {
    final handle = tester.ensureSemantics();
    final engine = VoiceLiveEngine(
      transport: _FakeTransport(),
      session: _FakeConversation(),
    );
    addTearDown(engine.dispose);
    var toggles = 0;
    await tester.pumpWidget(
      _host(
        VoiceLiveInlineControls(
          engine: engine,
          onToggleMute: () {
            toggles++;
            engine.setMuted(!engine.muted);
          },
          onInterrupt: () {},
          onStop: () {},
        ),
      ),
    );
    await tester.pump();

    var node = tester.getSemantics(find.bySemanticsLabel('Mute microphone'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isToggled, isNot(Tristate.none));
    expect(node.flagsCollection.isToggled, Tristate.isFalse);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(toggles, 1, reason: 'semantics tap invokes the mute toggle');
    expect(engine.muted, isTrue);
    node = tester.getSemantics(find.bySemanticsLabel('Unmute microphone'));
    expect(node.flagsCollection.isToggled, Tristate.isTrue);
    handle.dispose();
  });

  testWidgets('wake toggle exposes toggled + tap + long-press', (tester) async {
    final handle = tester.ensureSemantics();
    final harness = _WakeHarness();
    final controller = GatewayWakeWordController(
      transport: harness.transport,
      pcmSource: _SilentPcmSource(),
    );
    addTearDown(() {
      controller.dispose();
      harness.dispose();
    });
    await controller.refreshStatus();
    await tester.pumpWidget(
      _host(GatewayWakeToolbarButton(controller: controller, sessionId: 's1')),
    );
    await tester.pump();

    final node = tester.getSemantics(
      find.bySemanticsLabel('Listening for wake word "hey hermes"'),
    );
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isToggled, isNot(Tristate.none));
    expect(node.flagsCollection.isToggled, Tristate.isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );

    node.owner!.performAction(node.id, SemanticsAction.longPress);
    await tester.pumpAndSettle();
    expect(find.text('Wake word'), findsWidgets,
        reason: 'semantics long-press opens the wake sheet');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Wake word'), findsNothing);

    final callsBefore = harness.calls.length;
    final fresh = tester.getSemantics(
      find.bySemanticsLabel('Listening for wake word "hey hermes"'),
    );
    fresh.owner!.performAction(fresh.id, SemanticsAction.tap);
    await tester.pump();
    await tester.pump();
    expect(
      harness.calls.sublist(callsBefore),
      contains('wake.stop'),
      reason: 'semantics tap toggles listening off via wake.stop',
    );
    handle.dispose();
  });

  testWidgets('elapsed not a live region; Stop/Cancel semantics invoke', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = VoiceComposerController(
      textController: TextEditingController(),
      adapter: FakeVoiceComposerAdapter(),
    );
    addTearDown(controller.dispose);
    var stops = 0;
    var cancels = 0;
    await tester.pumpWidget(
      _host(
        VoiceComposerIndicator(
          controller: controller,
          onStop: () => stops++,
          onCancel: () => cancels++,
        ),
      ),
    );
    await tester.pump();

    final node = tester.getSemantics(
      find.bySemanticsLabel('Listening, elapsed 00:00'),
    );
    expect(node.flagsCollection.isLiveRegion, isFalse);
    // Stop/Cancel stay reachable as named buttons beside it, and the
    // semantics tap action really invokes each callback (not just a
    // tap action advertised on the node).
    for (final label in ['Stop voice input', 'Cancel voice input']) {
      final action = tester.getSemantics(find.bySemanticsLabel(label));
      expect(action.flagsCollection.isButton, isTrue, reason: label);
      expect(
        action.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: label,
      );
      action.owner!.performAction(action.id, SemanticsAction.tap);
      await tester.pump();
    }
    expect(stops, 1, reason: 'semantics tap invokes Stop');
    expect(cancels, 1, reason: 'semantics tap invokes Cancel');
    handle.dispose();
  });
}
