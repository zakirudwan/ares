// Batch C accessibility: named 48dp controls, single semantics nodes,
// no duplicate labels. TalkBack on a real phone remains unproven.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

Widget _app(Widget child, {double width = 800, double textScale = 1}) =>
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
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

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _FakeHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeClient();
}

class _FakeClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest(url);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter || invocation.isGetter) return null;
    if (invocation.memberName == #close) return null;
    throw const SocketException('Unexpected request in this test.');
  }
}

class _FakeHeaders implements HttpHeaders {
  @override
  String? value(String name) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.url);
  final Uri url;
  @override
  HttpHeaders get headers => _FakeHeaders();
  @override
  Future<HttpClientResponse> close() async {
    if (url.path.endsWith('/oembed')) {
      return _FakeResponse(
        200,
        utf8.encode(
          jsonEncode({
            'title': 'Fixture video title',
            'thumbnail_url': 'https://i.ytimg.com/vi/x/hqdefault.jpg',
          }),
        ),
      );
    }
    if (url.path.endsWith('/ok.png') || url.path.endsWith('.jpg')) {
      return _FakeResponse(200, _png);
    }
    return _FakeResponse(404, const []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeResponse(this.statusCode, this.body);
  @override
  final int statusCode;
  final List<int> body;
  @override
  int get contentLength => body.length;
  @override
  HttpHeaders get headers => _FakeHeaders();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(body).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

List<String> _launches() {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final opened = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') {
      opened.add((call.arguments as Map)['url'] as String);
    }
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return opened;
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

  testWidgets('standalone embed link one node, 48dp hit area, tap opens', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => inlineImageEmbed(
            context,
            uri: 'https://images.example.org/p.png',
            alt: 'pixel alt',
            blocked: const Text('blocked'),
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    // Exactly one node carries the label (visual text excluded).
    expect(find.bySemanticsLabel('pixel alt'), findsOneWidget);
    final node = _node(tester, 'pixel alt');
    expect(node.flagsCollection.isLink, isTrue);
    expect(node.rect.height, greaterThanOrEqualTo(48));
    _tapSemantics(tester, node);
    await tester.pumpAndSettle();
    expect(opened, ['https://images.example.org/p.png']);
    // Visual hit area is also 48 tall: tap near its bottom edge.
    final link = find.byKey(
      const ValueKey('embed-link-https://images.example.org/p.png'),
    );
    expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
    await tester.tapAt(tester.getBottomLeft(link) + const Offset(4, -4));
    await tester.pumpAndSettle();
    expect(opened, hasLength(2));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('standalone one-char alt link is a full 48x48 target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topLeft,
          child: Builder(
            builder: (context) => inlineImageEmbed(
              context,
              uri: 'https://images.example.org/x.png',
              alt: 'x',
              blocked: const Text('blocked'),
            ),
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('x'), findsOneWidget);
    final node = _node(tester, 'x');
    expect(node.flagsCollection.isLink, isTrue);
    _expect48(node, 'standalone one-char alt');
    final link = find.byKey(
      const ValueKey('embed-link-https://images.example.org/x.png'),
    );
    expect(tester.getSize(link).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
    // Tap the far edge of the hit area, well past the glyph itself.
    await tester.tapAt(tester.getBottomRight(link) + const Offset(-2, -2));
    await tester.pumpAndSettle();
    expect(opened, ['https://images.example.org/x.png']);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('remote image one link node; error relabels, never doubles', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    final previous = HttpOverrides.current;
    HttpOverrides.global = _FakeHttp();
    addTearDown(() => HttpOverrides.global = previous);
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reading = ReadingControls(prefs);
    addTearDown(reading.dispose);
    await reading.setEmbedMode(InlineEmbedMode.always);
    await tester.pumpWidget(
      _app(
        ReadingScope(
          controls: reading,
          child: Builder(
            builder: (context) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                inlineImageEmbed(
                  context,
                  uri: 'https://images.example.org/ok.png',
                  alt: 'good pixel',
                  blocked: const Text('blocked'),
                ),
                inlineImageEmbed(
                  context,
                  uri: 'https://images.example.org/missing.png',
                  alt: 'bad pixel',
                  blocked: const Text('blocked'),
                ),
              ],
            ),
          ),
        ),
        width: 320,
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Loaded image: one link node with the alt label, 48dp target.
    expect(find.bySemanticsLabel('good pixel'), findsOneWidget);
    final good = _node(tester, 'good pixel');
    expect(good.flagsCollection.isLink, isTrue);
    _expect48(good, 'remote image');
    _tapSemantics(tester, good);
    await tester.pump();
    expect(opened, ['https://images.example.org/ok.png']);
    // Failed image: same single node relabelled with the failure,
    // no second link node and no stale alt node.
    const failedLabel =
        "Couldn't load the image from images.example.org. Tap to open it.";
    expect(find.bySemanticsLabel(failedLabel), findsOneWidget);
    expect(find.bySemanticsLabel('bad pixel'), findsNothing);
    final failed = _node(tester, failedLabel);
    expect(failed.flagsCollection.isLink, isTrue);
    expect(failed.rect.height, greaterThanOrEqualTo(48));
    _tapSemantics(tester, failed);
    await tester.pump();
    expect(opened, [
      'https://images.example.org/ok.png',
      'https://images.example.org/missing.png',
    ]);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('provider card one link node, 48dp, semantics tap opens', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    final previous = HttpOverrides.current;
    HttpOverrides.global = _FakeHttp();
    addTearDown(() => HttpOverrides.global = previous);
    debugResetEmbedPreviews();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reading = ReadingControls(prefs);
    addTearDown(reading.dispose);
    await reading.setEmbedMode(InlineEmbedMode.always);
    const youtube = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
    await tester.pumpWidget(
      _app(
        ReadingScope(
          controls: reading,
          child: Builder(
            builder: (context) => withProviderEmbeds(
              context,
              'Watch $youtube',
              const Text('Watch'),
              complete: true,
            ),
          ),
        ),
        width: 320,
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    const label = 'YouTube: Fixture video title';
    expect(find.bySemanticsLabel(label), findsOneWidget);
    final node = _node(tester, label);
    expect(node.flagsCollection.isLink, isTrue);
    expect(
      node.flagsCollection.isLiveRegion,
      isTrue,
      reason: 'settled title announced, not silently swapped',
    );
    _expect48(node, 'provider card');
    _tapSemantics(tester, node);
    await tester.pump();
    expect(opened, [youtube]);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets(
    'radio opener names action+station; live region announces station change',
    (tester) async {
      final handle = tester.ensureSemantics();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final radio = AresRadio.fromPreferences(prefs);
      addTearDown(radio.dispose);
      await radio.setEnabled(true);
      await tester.pumpWidget(_app(AresRadioBar(radio: radio), width: 400));
      await tester.pumpAndSettle();
      const opener = 'Choose a station · Chillsynth';
      expect(find.bySemanticsLabel(opener), findsOneWidget);
      _expect48(_node(tester, opener), 'radio opener');
      // Open sheet through the semantics node itself.
      _tapSemantics(tester, _node(tester, opener));
      await tester.pumpAndSettle();
      const before = 'Chillsynth · Paused · Nightride FM';
      expect(find.bySemanticsLabel(before), findsOneWidget);
      // Visual sheet title excluded: station read once, in the
      // live-region label, not again as a bare title node. (The bar
      // opener carries its own action+station label.)
      expect(find.bySemanticsLabel('Chillsynth'), findsNothing);
      expect(_node(tester, before).flagsCollection.isLiveRegion, isTrue);
      // Next station: same provider, same status — only the station
      // name changes, and the live region must change with it.
      // Bar + sheet both carry a Next button; tap the sheet's (last).
      _tapSemantics(
        tester,
        tester.getSemantics(find.bySemanticsLabel('Next station').last),
      );
      await tester.pumpAndSettle();
      expect(radio.station.label, 'Nightride');
      const after = 'Nightride · Paused · Nightride FM';
      expect(find.bySemanticsLabel(after), findsOneWidget);
      expect(find.bySemanticsLabel(before), findsNothing);
      expect(_node(tester, after).flagsCollection.isLiveRegion, isTrue);
      expect(tester.takeException(), isNull);
      handle.dispose();
    },
  );

  testWidgets('placeholder host link is 48dp, one node', (tester) async {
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
    expect(find.bySemanticsLabel('youtube.com'), findsOneWidget);
    final node = _node(tester, 'youtube.com');
    expect(node.rect.height, greaterThanOrEqualTo(48));
    final link = find.byKey(
      const ValueKey('embed-link-https://youtube.com/watch?v=x'),
    );
    expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('remote image without alt names image+host in one node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    final previous = HttpOverrides.current;
    HttpOverrides.global = _FakeHttp();
    addTearDown(() => HttpOverrides.global = previous);
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reading = ReadingControls(prefs);
    addTearDown(reading.dispose);
    await reading.setEmbedMode(InlineEmbedMode.always);
    await tester.pumpWidget(
      _app(
        ReadingScope(
          controls: reading,
          child: Builder(
            builder: (context) => inlineImageEmbed(
              context,
              uri: 'https://images.example.org/ok.png',
              alt: null,
              blocked: const Text('blocked'),
            ),
          ),
        ),
        width: 320,
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    const label = 'Image from images.example.org. Tap to open it.';
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(find.bySemanticsLabel('images.example.org'), findsNothing);
    final node = _node(tester, label);
    expect(node.flagsCollection.isLink, isTrue);
    _expect48(node, 'remote image no alt');
    _tapSemantics(tester, node);
    await tester.pump();
    expect(opened, ['https://images.example.org/ok.png']);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('audio play/seek labels carry filename, large text ok', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture.wrap(
          const AttachmentAudioPreview(
            sourceIdentity: 'named',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
            filename: 'clip.wav',
          ),
        ),
        width: 320,
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    // Disabled-before-load semantics stay honest at large text.
    expect(find.bySemanticsLabel('Play · clip.wav'), findsOneWidget);
    _expect48(_node(tester, 'Play · clip.wav'), 'audio play named');
    await tester.tap(find.byKey(const Key('attachment-audio-play-pause')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Pause · clip.wav'), findsOneWidget);
    expect(find.bySemanticsLabel('Audio position · clip.wav'), findsOneWidget);
    final seek = _node(tester, 'Audio position · clip.wav');
    expect(seek.flagsCollection.isSlider, isTrue);
    expect(seek.rect.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    handle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('audio loading spinner names file as live region', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fixture = AudioFixture();
    final player = AudioFixturePlayer()..sourceGate = Completer<void>();
    fixture.makePlayer = () => player;
    await tester.pumpWidget(
      _app(
        fixture.wrap(
          const AttachmentAudioPreview(
            sourceIdentity: 'loading-named',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
            filename: 'clip.wav',
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attachment-audio-play-pause')));
    await tester.pump();
    await tester.pump();
    const label = 'Loading preview… · clip.wav';
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(_node(tester, label).flagsCollection.isLiveRegion, isTrue);
    player.sourceGate!.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Pause · clip.wav'), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('radio bar + embed gate survive large text scaler', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final radio = AresRadio.fromPreferences(prefs);
    addTearDown(radio.dispose);
    await radio.setEnabled(true);
    final reading = ReadingControls(prefs);
    addTearDown(reading.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AresRadioBar(radio: radio),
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
          ],
        ),
        width: 320,
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Choose a station · Chillsynth'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('youtube.com'), findsOneWidget);
    expect(_node(tester, 'youtube.com').rect.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('single-activation: physical tap opens exactly once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = _launches();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => inlineImageEmbed(
            context,
            uri: 'https://images.example.org/single.png',
            alt: 'single pixel',
            blocked: const Text('blocked'),
          ),
        ),
        width: 320,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('single pixel'), findsOneWidget);
    final node = _node(tester, 'single pixel');
    expect(node.flagsCollection.isLink, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    // Physical tap: exactly one launch, never doubled by Semantics.onTap.
    await tester.tap(
      find.byKey(
        const ValueKey('embed-link-https://images.example.org/single.png'),
      ),
    );
    await tester.pumpAndSettle();
    expect(opened, ['https://images.example.org/single.png']);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
