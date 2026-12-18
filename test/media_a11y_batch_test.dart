// Batch C accessibility: named 48dp controls, single semantics nodes,
// no duplicate labels. TalkBack on a real phone remains unproven.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/presentation/inline_embeds.dart';
import 'package:hermes_android/core/presentation/radio.dart';
import 'package:hermes_android/core/presentation/reading_controls.dart';
import 'package:hermes_android/core/services/attachment_controller.dart';
import 'package:hermes_android/core/services/gpt_live_conversation.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/services/voice_live_engine.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/core/widgets/attachment_audio_preview.dart';
import 'package:hermes_android/core/widgets/attachment_preview_dialog.dart';
import 'package:hermes_android/core/widgets/voice_live_controls.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/audio_preview_fixture.dart';

Widget _app(Widget child, {double width = 800}) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  ),
);

SemanticsNode _node(WidgetTester tester, String label) =>
    tester.getSemantics(find.bySemanticsLabel(label));

void _expect48(SemanticsNode node, String what) {
  expect(node.rect.width, greaterThanOrEqualTo(48), reason: '$what width');
  expect(node.rect.height, greaterThanOrEqualTo(48), reason: '$what height');
}

void _tapSemantics(WidgetTester tester, SemanticsNode node) {
  tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
    node.id,
    SemanticsAction.tap,
  );
}

class _Transport implements GptLiveTransport {
  @override
  Future<Object?> status() async => {'ok': true, 'mode': 'chained'};
  @override
  Future<Object?> createSession({
    required String sdp,
    List<Map<String, dynamic>>? history,
  }) async => null;
  @override
  void dispose() {}
}

class _Files implements RemoteFilesDataSource {
  @override
  Future<RemoteFileDownload> download(String path) async =>
      RemoteFileDownload(filename: 'clip.mp4', bytes: [1]);
  @override
  Future<RemoteDirectory> defaultDirectory() => throw UnimplementedError();
  @override
  Future<List<RemoteFileEntry>> listDirectory(String path) =>
      throw UnimplementedError();
  @override
  Future<RemoteTextPreview> readText(String path) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('voice live mute/interrupt/stop named 48dp, chip not doubled', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final engine = VoiceLiveEngine(transport: _Transport());
    addTearDown(engine.dispose);
    var mutes = 0, interrupts = 0, stops = 0;
    await tester.pumpWidget(
      _app(
        VoiceLiveInlineControls(
          engine: engine,
          onToggleMute: () => mutes++,
          onInterrupt: () => interrupts++,
          onStop: () => stops++,
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    for (final (label, key) in [
      ('Mute microphone', 'voice-live-mute'),
      ('Interrupt or respond now', 'voice-live-interrupt'),
      ('End voice conversation', 'voice-live-stop'),
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      _expect48(_node(tester, label), label);
      expect(
        tester.getSize(find.byKey(ValueKey(key))).width,
        greaterThanOrEqualTo(48),
      );
    }
    _tapSemantics(tester, _node(tester, 'Mute microphone'));
    _tapSemantics(tester, _node(tester, 'Interrupt or respond now'));
    _tapSemantics(tester, _node(tester, 'End voice conversation'));
    await tester.pump();
    expect((mutes, interrupts, stops), (1, 1, 1));
    // Status chip: exactly one node carries the state label.
    final stateLabel = tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('voice-live-state')),
            matching: find.byType(Text),
          ),
        )
        .data!;
    expect(find.bySemanticsLabel(stateLabel), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('radio play/next/pin named 48, volume adjustable percent', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final radio = AresRadio.fromPreferences(prefs);
    addTearDown(radio.dispose);
    await radio.setEnabled(true);
    await radio.setVolume(0.5);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AresRadioBar(radio: radio),
              TextButton(
                onPressed: () => showAresRadioSheet(context, radio),
                child: const Text('open sheet'),
              ),
            ],
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Play radio'), findsOneWidget);
    _expect48(_node(tester, 'Play radio'), 'play');
    expect(find.bySemanticsLabel('Next station'), findsOneWidget);
    _expect48(_node(tester, 'Next station'), 'next');
    final before = radio.station;
    _tapSemantics(tester, _node(tester, 'Next station'));
    await tester.pumpAndSettle();
    expect(radio.station, isNot(before));

    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    final volume = _node(tester, 'Volume');
    expect(volume.flagsCollection.isSlider, isTrue);
    expect(volume.value, '50%');
    expect(volume.increasedValue, '60%');
    expect(volume.decreasedValue, '40%');
    _expect48(volume, 'volume');
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      volume.id,
      SemanticsAction.increase,
    );
    await tester.pumpAndSettle();
    expect(radio.volume, closeTo(0.6, 0.001));
    expect(_node(tester, 'Volume').value, '60%');

    final pinLabel = 'Pin station: ${radio.station.label}';
    final pin = _node(tester, pinLabel);
    _expect48(pin, 'pin');
    _tapSemantics(tester, pin);
    await tester.pumpAndSettle();
    expect(radio.isPinned(radio.station), isTrue);
    // Station rows are at least 48 tall.
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.minTileHeight, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('embed gate buttons named with context, minimum 48', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reading = ReadingControls(prefs);
    addTearDown(reading.dispose);
    await tester.pumpWidget(
      _app(
        ReadingScope(
          controls: reading,
          child: EmbedGate(
            service: 'youtube',
            serviceLabel: 'YouTube',
            host: 'youtube.com',
            openUri: Uri.parse('https://youtube.com/watch?v=x'),
            loaded: (_) => const Text('loaded embed'),
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    const loadLabel = 'Load · YouTube · youtube.com';
    expect(find.bySemanticsLabel(loadLabel), findsOneWidget);
    _expect48(_node(tester, loadLabel), 'load');
    final allow = find.bySemanticsLabel(RegExp(r'Always allow.*youtube\.com'));
    expect(allow, findsOneWidget);
    _expect48(tester.getSemantics(allow), 'allow');
    // Host link is one named node, not doubled with its text.
    expect(find.bySemanticsLabel('youtube.com'), findsOneWidget);
    _tapSemantics(tester, _node(tester, loadLabel));
    await tester.pumpAndSettle();
    expect(find.text('loaded embed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('attachment card download/share 48dp named once', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/gateway/clip.mp4'),
      filesClient: _Files.new,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(AttachmentActions(controller: controller, card: true), width: 320),
    );
    await tester.pumpAndSettle();
    for (final label in ['Download · clip.mp4', 'Share · clip.mp4']) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      _expect48(_node(tester, label), label);
    }
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('audio play 48dp named once at narrow width', (tester) async {
    final handle = tester.ensureSemantics();
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture.wrap(
          const AttachmentAudioPreview(
            sourceIdentity: 'draft',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    final play = find.byKey(const Key('attachment-audio-play-pause'));
    expect(tester.getSize(play).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(play).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    _expect48(_node(tester, 'Play'), 'audio play');
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
