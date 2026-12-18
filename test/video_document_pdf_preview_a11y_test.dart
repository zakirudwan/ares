// Accessibility coverage for video/document/PDF preview controls
// (spec: docs/hermes-video-document-pdf-preview-a11y.md). WCAG:
// non-text content (1.1.1), grouping/context labels (1.3.1),
// touch targets >=48dp (2.5.5), name/role/value incl. slider
// adjustable, selected and disabled (4.1.2), status messages
// (4.1.3) — but video position text is deliberately NOT a live
// region (changes every second). Behaviour itself is covered by
// attachment_video_preview, attachment_document_preview and
// attachment_preview.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter/services.dart' show MethodCall;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/attachment_controller.dart';
import 'package:hermes_android/core/services/attachment_document_service.dart';
import 'package:hermes_android/core/services/attachment_pdf_service.dart';
import 'package:hermes_android/core/services/attachment_video_service.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/core/widgets/attachment_document_preview.dart';
import 'package:hermes_android/core/widgets/attachment_preview_dialog.dart';
import 'package:hermes_android/core/widgets/attachment_video_preview.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:image/image.dart' as image;
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    as platform;

List<SemanticsNode> _nodesExact(WidgetTester tester, String label) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final found = <SemanticsNode>[];
  void walk(SemanticsNode node) {
    if (node.label == label) found.add(node);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  return found;
}

SemanticsNode _nodeExact(WidgetTester tester, String label) {
  final found = _nodesExact(tester, label);
  expect(found, hasLength(1), reason: 'exactly one node labelled $label');
  return found.single;
}

void _semanticsAction(
  WidgetTester tester,
  SemanticsNode node,
  SemanticsAction action,
) {
  tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
    node.id,
    action,
  );
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: hermesTheme(Brightness.light),
  home: Scaffold(body: home),
);

class _VideoFile implements AttachmentVideoFile {
  var closes = 0;
  @override
  File get file => File('/private/a11y-video/attachment.mp4');
  @override
  Future<void> close() async => closes++;
}

class _VideoStore extends AttachmentVideoFileStore {
  Object? error;
  final file = _VideoFile();
  @override
  Future<AttachmentVideoFile> stage(Uint8List data, String extension) async {
    if (error case final error?) throw error;
    return file;
  }
}

class _VideoPlatform extends platform.VideoPlayerPlatform {
  final streams = <int, StreamController<platform.VideoEvent>>{};
  final plays = <int>[];
  final seeks = <Duration>[];
  final volumes = <double>[];
  final speeds = <double>[];
  final positions = <int, Duration>{};
  var _nextId = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(platform.VideoCreationOptions options) async {
    final id = ++_nextId;
    streams[id] = StreamController<platform.VideoEvent>()
      ..add(
        platform.VideoEvent(
          eventType: platform.VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(640, 360),
        ),
      );
    return id;
  }

  @override
  Stream<platform.VideoEvent> videoEventsFor(int playerId) =>
      streams[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async => streams.remove(playerId)?.close();
  @override
  Future<void> play(int playerId) async => plays.add(playerId);
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      positions[playerId] ?? Duration.zero;
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes.add(volume);
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      speeds.add(speed);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Widget buildViewWithOptions(platform.VideoViewOptions options) =>
      SizedBox(key: ValueKey('native-video-${options.playerId}'));
}

Future<void> _flush(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    tester.binding.scheduleForcedFrame();
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
}

class _Files extends Fake implements RemoteFilesDataSource {
  _Files(this.bytes);
  final List<int> bytes;
  @override
  Future<RemoteFileDownload> download(String path) async =>
      RemoteFileDownload(filename: 'ignored-server-name', bytes: bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late platform.VideoPlayerPlatform previousPlatform;
  late _VideoPlatform native;
  late _VideoStore store;

  setUp(() {
    previousPlatform = platform.VideoPlayerPlatform.instance;
    native = _VideoPlatform();
    platform.VideoPlayerPlatform.instance = native;
    store = _VideoStore();
  });
  tearDown(() {
    platform.VideoPlayerPlatform.instance = previousPlatform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AttachmentPdfDocument.channel, null);
  });

  Widget videoHost() => _app(
    Center(
      child: SizedBox(
        width: 500,
        height: 400,
        child: AttachmentVideoPreview(
          bytes: Uint8List.fromList([1, 2, 3]),
          extension: 'mp4',
          filename: 'clip.mp4',
          fileStore: store,
        ),
      ),
    ),
  );

  testWidgets('video: play/mute named 48dp, seek one adjustable node '
      'increase/decrease 10%, speed chip selected 48dp, position '
      'labelled not live', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(videoHost());
    await _flush(tester);

    final play = _nodeExact(tester, 'Play · clip.mp4');
    expect(play.flagsCollection.isButton, isTrue);
    expect(play.rect.width, greaterThanOrEqualTo(48));
    expect(play.rect.height, greaterThanOrEqualTo(48));
    final mute = _nodeExact(tester, 'Mute · clip.mp4');
    expect(mute.flagsCollection.isButton, isTrue);
    expect(mute.rect.width, greaterThanOrEqualTo(48));
    expect(mute.rect.height, greaterThanOrEqualTo(48));

    final seek = _nodeExact(tester, 'Video position · clip.mp4');
    expect(seek.flagsCollection.isSlider, isTrue);
    expect(seek.flagsCollection.isEnabled, Tristate.isTrue);
    expect(seek.value, '0:00 / 0:10 · 0%');
    expect(seek.increasedValue, '0:01 / 0:10 · 10%');
    expect(seek.decreasedValue, isEmpty);
    expect(seek.getSemanticsData().hasAction(SemanticsAction.increase), isTrue);
    expect(
      seek.getSemanticsData().hasAction(SemanticsAction.decrease),
      isFalse,
    );

    final position = _nodeExact(
      tester,
      'Video position · 0:00 / 0:10 · clip.mp4',
    );
    expect(position.flagsCollection.isLiveRegion, isFalse);

    final speed1 = _nodeExact(tester, 'Playback speed · 1× · clip.mp4');
    expect(speed1.flagsCollection.isButton, isTrue);
    expect(speed1.flagsCollection.isSelected, Tristate.isTrue);
    expect(speed1.rect.width, greaterThanOrEqualTo(48));
    expect(speed1.rect.height, greaterThanOrEqualTo(48));
    final speed15 = _nodeExact(tester, 'Playback speed · 1.5× · clip.mp4');
    expect(speed15.flagsCollection.isSelected, Tristate.isFalse);
    _semanticsAction(tester, speed15, SemanticsAction.tap);
    await _flush(tester);
    expect(
      _nodeExact(
        tester,
        'Playback speed · 1.5× · clip.mp4',
      ).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(
      _nodeExact(
        tester,
        'Playback speed · 1× · clip.mp4',
      ).flagsCollection.isSelected,
      Tristate.isFalse,
    );

    _semanticsAction(
      tester,
      _nodeExact(tester, 'Video position · clip.mp4'),
      SemanticsAction.increase,
    );
    await _flush(tester);
    expect(native.seeks, [const Duration(seconds: 1)]);
    final moved = _nodeExact(tester, 'Video position · clip.mp4');
    expect(moved.value, '0:01 / 0:10 · 10%');
    expect(moved.decreasedValue, '0:00 / 0:10 · 0%');
    expect(
      _nodeExact(
        tester,
        'Video position · 0:01 / 0:10 · clip.mp4',
      ).flagsCollection.isLiveRegion,
      isFalse,
    );
    _semanticsAction(tester, moved, SemanticsAction.decrease);
    await _flush(tester);
    expect(native.seeks.last, Duration.zero);

    _semanticsAction(
      tester,
      _nodeExact(tester, 'Mute · clip.mp4'),
      SemanticsAction.tap,
    );
    await _flush(tester);
    expect(native.volumes.last, 0);
    _nodeExact(tester, 'Unmute · clip.mp4');

    _semanticsAction(
      tester,
      _nodeExact(tester, 'Play · clip.mp4'),
      SemanticsAction.tap,
    );
    await _flush(tester);
    expect(native.plays, [1]);
    _nodeExact(tester, 'Pause · clip.mp4');
    // video_player only applies speed to the platform while playing.
    expect(native.speeds, contains(1.5));

    await tester.pumpWidget(const SizedBox.shrink());
    await _flush(tester);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('video failed: live region with filename context', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    store.error = StateError('stage failed');
    await tester.pumpWidget(videoHost());
    await _flush(tester);
    const failed =
        'This video could not be played. Its format or codec may not '
        'be supported. Save or share the original file.';
    final node = _nodeExact(tester, '$failed · clip.mp4');
    expect(node.flagsCollection.isLiveRegion, isTrue);
    expect(find.byKey(const Key('attachment-video-error')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _flush(tester);
    handle.dispose();
  });

  testWidgets('document: selectable context label without Exclude, '
      'failed and empty are live regions', (tester) async {
    final handle = tester.ensureSemantics();
    Widget host(AttachmentDocumentLoader loader) => _app(
      AttachmentDocumentPreview(
        bytes: Uint8List.fromList([1]),
        extension: 'docx',
        filename: 'report.docx',
        loader: loader,
      ),
    );

    await tester.pumpWidget(
      host(
        (_, _) async =>
            const AttachmentDocumentPreviewData(text: 'hello document'),
      ),
    );
    await tester.pumpAndSettle();
    final selectable = _nodeExact(tester, 'report.docx');
    expect(selectable.value, 'hello document');
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.text('hello document'), findsOneWidget);

    await tester.pumpWidget(
      host((_, _) async => const AttachmentDocumentPreviewData.failed()),
    );
    await tester.pumpAndSettle();
    const failed =
        'This document could not be previewed. Save or share the '
        'original file.';
    expect(
      _nodeExact(tester, '$failed · report.docx').flagsCollection.isLiveRegion,
      isTrue,
    );

    await tester.pumpWidget(
      host((_, _) async => const AttachmentDocumentPreviewData(text: '')),
    );
    await tester.pumpAndSettle();
    const empty = 'No readable text was found in this document.';
    expect(
      _nodeExact(tester, '$empty · report.docx').flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('PDF: prev/next named 48dp disabled explicit, page text '
      'label, image semantic label filename + page', (tester) async {
    final handle = tester.ensureSemantics();
    final png = image.encodePng(image.Image(width: 2, height: 2));
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      AttachmentPdfDocument.channel,
      (call) async {
        calls.add(call);
        return switch (call.method) {
          'open' => {'id': 'a11y-pdf', 'pageCount': 2},
          'render' => {
            'bytes': Uint8List.fromList(png),
            'width': 2,
            'height': 2,
          },
          _ => null,
        };
      },
    );
    final files = _Files(utf8.encode('%PDF-fixture'));
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/gateway/report.pdf'),
      filesClient: () => files,
    );
    await controller.ensureBytes();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      AttachmentPreviewDialog(controller: controller),
                ),
              ),
              child: const Text('open preview'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open preview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('attachment-pdf-preview')), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final prev = _nodeExact(tester, 'Previous page · report.pdf');
    expect(prev.flagsCollection.isButton, isTrue);
    expect(prev.flagsCollection.isEnabled, Tristate.isFalse);
    expect(prev.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(prev.rect.width, greaterThanOrEqualTo(48));
    expect(prev.rect.height, greaterThanOrEqualTo(48));
    final next = _nodeExact(tester, 'Next page · report.pdf');
    expect(next.flagsCollection.isButton, isTrue);
    expect(next.flagsCollection.isEnabled, Tristate.isTrue);
    expect(next.rect.width, greaterThanOrEqualTo(48));
    expect(next.rect.height, greaterThanOrEqualTo(48));

    _nodeExact(tester, 'Page 1 of 2 · report.pdf');
    final pageImage = _nodeExact(tester, 'report.pdf · Page 1 of 2');
    expect(pageImage.flagsCollection.isImage, isTrue);

    _semanticsAction(tester, next, SemanticsAction.tap);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(
      calls.where((c) => c.method == 'render').map((c) => c.arguments['page']),
      [0, 1],
    );
    _nodeExact(tester, 'Page 2 of 2 · report.pdf');
    expect(
      _nodeExact(tester, 'report.pdf · Page 2 of 2').flagsCollection.isImage,
      isTrue,
    );
    expect(
      _nodeExact(
        tester,
        'Previous page · report.pdf',
      ).flagsCollection.isEnabled,
      Tristate.isTrue,
    );
    final next2 = _nodeExact(tester, 'Next page · report.pdf');
    expect(next2.flagsCollection.isEnabled, Tristate.isFalse);
    expect(next2.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
