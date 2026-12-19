// Voice semantics: mute toggled state, wake toggle tap+long-press, and
// elapsed time that must NOT be a live region (re-announced per second).
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction, SemanticsFlag;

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
  final events = StreamController<StreamEvent>.broadcast();
  final ready = StreamController<void>.broadcast();
  GatewayWakeTransport get transport => GatewayWakeTransport(
    connectionId: 'a11y-wake',
    profile: null,
    events: events.stream,
    ready: ready.stream,
    isConnected: () => true,
    call: (method, params, {timeout = const Duration(seconds: 30)}) async {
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
    expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(node.hasFlag(SemanticsFlag.hasToggledState), isTrue);
    expect(node.hasFlag(SemanticsFlag.isToggled), isFalse);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    await tester.tap(find.byKey(const ValueKey('voice-live-mute')));
    await tester.pump();
    expect(toggles, 1);
    expect(engine.muted, isTrue);
    node = tester.getSemantics(find.bySemanticsLabel('Unmute microphone'));
    expect(node.hasFlag(SemanticsFlag.isToggled), isTrue);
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
    expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(node.hasFlag(SemanticsFlag.hasToggledState), isTrue);
    expect(node.hasFlag(SemanticsFlag.isToggled), isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('elapsed is labelled but not a live region', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = VoiceComposerController(
      textController: TextEditingController(),
      adapter: FakeVoiceComposerAdapter(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        VoiceComposerIndicator(
          controller: controller,
          onStop: () {},
          onCancel: () {},
        ),
      ),
    );
    await tester.pump();

    final node = tester.getSemantics(
      find.bySemanticsLabel('Listening, elapsed 00:00'),
    );
    expect(node.hasFlag(SemanticsFlag.isLiveRegion), isFalse);
    // Stop/Cancel stay reachable as named buttons beside it.
    for (final label in ['Stop voice input', 'Cancel voice input']) {
      final action = tester.getSemantics(find.bySemanticsLabel(label));
      expect(action.hasFlag(SemanticsFlag.isButton), isTrue, reason: label);
      expect(
        action.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: label,
      );
    }
    handle.dispose();
  });
}
