// Accessibility coverage for failure diagnostics text, audio
// seek/position and the attachment preview dialog (spec:
// docs/hermes-diagnostics-audio-preview-a11y.md). WCAG:
// non-text content (1.1.1), grouping/headers (1.3.1), touch
// targets >=48dp (2.5.5), name/role/value incl. slider
// (4.1.2), status messages (4.1.3) — but position text is
// deliberately NOT a live region (changes every second).
// Behaviour itself is covered by attachment_preview,
// attachment_audio_preview and media_failure_queue_a11y.
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_method_channel.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/failure_recovery.dart';
import 'package:hermes_android/core/services/attachment_controller.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/core/widgets/attachment_audio_preview.dart';
import 'package:hermes_android/core/widgets/attachment_preview_dialog.dart';
import 'package:hermes_android/core/widgets/failure_recovery_card.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:image/image.dart' as image;

import 'support/audio_preview_fixture.dart';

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

class _Files extends Fake implements RemoteFilesDataSource {
  _Files(this.bytes);
  final List<int> bytes;
  final paths = <String>[];
  @override
  Future<RemoteFileDownload> download(String path) async {
    paths.add(path);
    return RemoteFileDownload(filename: 'ignored-server-name', bytes: bytes);
  }
}

class _Picker extends FilePickerPlatform {
  final names = <String?>[];
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    names.add(fileName);
    return 'content://saved/file';
  }
}

Widget _previewHost(AttachmentController controller) => _app(
  Builder(
    builder: (context) => Center(
      child: ElevatedButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AttachmentPreviewDialog(controller: controller),
          ),
        ),
        child: const Text('open preview'),
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Picker picker;
  setUp(() {
    picker = _Picker();
    FilePickerPlatform.instance = picker;
  });
  tearDown(() {
    FilePickerPlatform.instance = MethodChannelFilePicker();
  });

  testWidgets('diagnostics: labelled context node keeps selectable value, '
      'copy stays named', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        FailureRecoveryCard(
          message: 'Usage limit reached',
          recovery: const PresentedRecovery(
            primary: RecoveryAction.retry,
            secondary: null,
            omittedExternal: false,
          ),
          diagnosticsText: 'diag-line',
          onRetry: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_nodesExact(tester, 'Details · Usage limit reached'), isEmpty);

    _semanticsAction(
      tester,
      _nodeExact(tester, 'Details'),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();

    final diagnostics = _nodeExact(tester, 'Details · Usage limit reached');
    expect(diagnostics.value, 'diag-line');
    expect(find.text('diag-line'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);

    final copy = _nodeExact(tester, 'Copy diagnostics · Usage limit reached');
    expect(copy.flagsCollection.isButton, isTrue);
    expect(copy.rect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('audio: slider label+value position/duration/percent, '
      'increase seeks, position text labelled not live', (tester) async {
    final handle = tester.ensureSemantics();
    final fixture = AudioFixture();
    await tester.pumpWidget(
      fixture.wrap(
        _app(
          AttachmentAudioPreview(
            sourceIdentity: Object(),
            extension: 'wav',
            loadBytes: () async => Uint8List.fromList([1, 2, 3]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Before load: disabled slider, no duration value invented.
    final idle = _nodeExact(tester, 'Audio position');
    expect(idle.flagsCollection.isSlider, isTrue);
    expect(idle.flagsCollection.isEnabled, Tristate.isFalse);
    expect(idle.value, '0:00');
    expect(
      idle.getSemanticsData().hasAction(SemanticsAction.increase),
      isFalse,
    );

    _semanticsAction(tester, _nodeExact(tester, 'Play'), SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(fixture.players.single.plays, 1);
    _nodeExact(tester, 'Pause');

    final slider = _nodeExact(tester, 'Audio position');
    expect(slider.flagsCollection.isSlider, isTrue);
    expect(slider.flagsCollection.isEnabled, Tristate.isTrue);
    expect(slider.value, '0:00 / 0:10 · 0%');
    expect(slider.increasedValue, '0:01 / 0:10 · 10%');
    expect(
      slider.getSemanticsData().hasAction(SemanticsAction.increase),
      isTrue,
    );

    final position = _nodeExact(tester, 'Audio position · 0:00 / 0:10');
    expect(position.flagsCollection.isLiveRegion, isFalse);
    expect(find.byKey(const Key('attachment-audio-position')), findsOneWidget);

    _semanticsAction(tester, slider, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(fixture.players.single.seeks, [const Duration(seconds: 1)]);

    final moved = _nodeExact(tester, 'Audio position');
    expect(moved.value, '0:01 / 0:10 · 10%');
    expect(moved.decreasedValue, '0:00 / 0:10 · 0%');
    final movedPosition = _nodeExact(tester, 'Audio position · 0:01 / 0:10');
    expect(movedPosition.flagsCollection.isLiveRegion, isFalse);
    handle.dispose();
  });

  testWidgets('preview image: retry named 48dp loads, header + image '
      'label, feedback live, close named 48dp semantics tap pops', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final png = image.encodePng(image.Image(width: 2, height: 2));
    final files = _Files(png);
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/gateway/pic.png'),
      filesClient: () => files,
    );
    await tester.pumpWidget(_previewHost(controller));
    await tester.tap(find.text('open preview'));
    await tester.pumpAndSettle();

    final header = _nodeExact(tester, 'pic.png');
    expect(header.flagsCollection.isHeader, isTrue);

    final close = _nodeExact(tester, 'Close preview · pic.png');
    expect(close.flagsCollection.isButton, isTrue);
    expect(close.rect.width, greaterThanOrEqualTo(48));
    expect(close.rect.height, greaterThanOrEqualTo(48));

    final retry = _nodeExact(tester, 'Retry · pic.png');
    expect(retry.flagsCollection.isButton, isTrue);
    expect(retry.rect.width, greaterThanOrEqualTo(48));
    expect(retry.rect.height, greaterThanOrEqualTo(48));
    _semanticsAction(tester, retry, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(files.paths, ['/gateway/pic.png']);
    expect(find.byKey(const Key('attachment-image-preview')), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final named = _nodesExact(tester, 'pic.png');
    expect(named, hasLength(2), reason: 'header + image');
    expect(named.where((node) => node.flagsCollection.isHeader), hasLength(1));
    expect(named.where((node) => node.flagsCollection.isImage), hasLength(1));

    await tester.tap(find.byKey(const Key('attachment-preview-save')));
    await tester.pumpAndSettle();
    expect(picker.names, ['pic.png']);
    final feedback = _nodeExact(tester, 'File saved');
    expect(feedback.flagsCollection.isLiveRegion, isTrue);

    _semanticsAction(
      tester,
      _nodeExact(tester, 'Close preview · pic.png'),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AttachmentPreviewDialog), findsNothing);
    expect(find.text('open preview'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('preview text: header, selectable text stays, close named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final files = _Files('hello preview'.codeUnits);
    final controller = AttachmentController(
      ref: const MediaTagRef(path: '/gateway/report.txt'),
      filesClient: () => files,
    );
    await controller.ensureBytes();
    await tester.pumpWidget(_previewHost(controller));
    await tester.tap(find.text('open preview'));
    await tester.pumpAndSettle();

    final header = _nodeExact(tester, 'report.txt');
    expect(header.flagsCollection.isHeader, isTrue);
    final text = tester.widget<SelectableText>(
      find.byKey(const Key('attachment-text-preview')),
    );
    expect(text.data, 'hello preview');

    final close = _nodeExact(tester, 'Close preview · report.txt');
    expect(close.flagsCollection.isButton, isTrue);
    expect(close.rect.height, greaterThanOrEqualTo(48));
    _semanticsAction(tester, close, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byType(AttachmentPreviewDialog), findsNothing);
    handle.dispose();
  });
}
