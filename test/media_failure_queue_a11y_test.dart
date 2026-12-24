// Accessibility coverage for media cards, the failure
// recovery card and the client-held queue bar (spec:
// docs/hermes-media-failure-queue-a11y.md). WCAG: grouping
// and headers (1.3.1), touch targets >=48dp (2.5.5),
// name/role/value incl. expanded (4.1.2), status messages
// (4.1.3). Behaviour itself is covered by attachment_preview,
// failure_card_switch_note, client_held_queue_* and the
// audio suites; this file only proves how the surfaces are
// read and activated with assistive tech.
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_method_channel.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/failure_recovery.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/core/widgets/attachment_audio_preview.dart';
import 'package:hermes_android/core/widgets/client_held_queue_bar.dart';
import 'package:hermes_android/core/widgets/failure_recovery_card.dart';
import 'package:hermes_android/core/widgets/media_artifact_card.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:image/image.dart' as image;

import 'support/audio_preview_fixture.dart';

/// Every semantics node whose label is exactly [label], read
/// from the real semantics tree.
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

void _semanticsTap(WidgetTester tester, SemanticsNode node) {
  tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
    node.id,
    SemanticsAction.tap,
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

  testWidgets('queue bar: header+live count, named Resume, grouped rows, '
      'named 48dp row actions, disabled edit', (tester) async {
    final handle = tester.ensureSemantics();
    final log = <String>[];
    await tester.pumpWidget(
      _app(
        ClientHeldQueueBar(
          count: 2,
          parked: true,
          rows: const [
            ClientHeldQueueRow(
              id: 'a',
              text: 'first prompt',
              deliveryUncertain: true,
            ),
            ClientHeldQueueRow(id: 'b', text: 'second prompt', canEdit: false),
          ],
          onResume: () => log.add('resume'),
          onSend: (id) => log.add('send $id'),
          onEdit: (id) => log.add('edit $id'),
          onRemove: (id) => log.add('remove $id'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = _nodeExact(tester, '2 queued — paused');
    expect(header.flagsCollection.isHeader, isTrue);
    expect(header.flagsCollection.isLiveRegion, isTrue);

    final resume = _nodeExact(tester, 'Resume · 2 queued — paused');
    expect(resume.flagsCollection.isButton, isTrue);
    expect(resume.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, resume);

    _nodeExact(
      tester,
      'first prompt · Checking whether this prompt was received',
    );
    _nodeExact(tester, 'second prompt');

    final sendUncertain = _nodeExact(
      tester,
      'Send queued prompt · Checking whether this prompt was received'
      ' · first prompt',
    );
    expect(sendUncertain.flagsCollection.isButton, isTrue);
    expect(sendUncertain.rect.width, greaterThanOrEqualTo(48));
    expect(sendUncertain.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, sendUncertain);

    final edit = _nodeExact(tester, 'Edit unsent prompt · first prompt');
    expect(edit.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, edit);

    final editDisabled = _nodeExact(
      tester,
      'Edit unsent prompt · second prompt',
    );
    expect(editDisabled.flagsCollection.isButton, isTrue);
    expect(editDisabled.flagsCollection.isEnabled, Tristate.isFalse);
    expect(
      editDisabled.getSemanticsData().hasAction(SemanticsAction.tap),
      isFalse,
    );

    final send = _nodeExact(tester, 'Send queued prompt · second prompt');
    _semanticsTap(tester, send);
    final remove = _nodeExact(tester, 'Remove unsent prompt · second prompt');
    expect(remove.rect.width, greaterThanOrEqualTo(48));
    expect(remove.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, remove);

    expect(log, ['resume', 'send a', 'edit a', 'send b', 'remove b']);
    handle.dispose();
  });

  testWidgets('failure card: header+live message with omitted note, named '
      'dismiss, live switch note, expanded details, named copy', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final log = <String>[];
    const surface = {
      'layer': 'provider',
      'code': 'usage_window',
      'message': 'Usage limit reached',
      'usage_limit': {
        'suggestions': [
          {'model': 'gpt-5-mini', 'label': 'GPT-5 mini', 'provider': 'openai'},
        ],
      },
    };
    await tester.pumpWidget(
      _app(
        FailureRecoveryCard(
          message: 'Usage limit reached',
          recovery: presentRecovery(FailureSurface.parse(surface), nowMs: 0),
          diagnosticsText: 'diag-line',
          onRetry: () => log.add('retry'),
          onChooseModel: () => log.add('picker'),
          onSwitchTo: (s) async => log.add('switch ${s.model}'),
          switchRetries: false,
          onDismiss: () => log.add('dismiss'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = _nodeExact(
      tester,
      'Usage limit reached · The other fix is on the gateway account. '
      'This chat cannot do it.',
    );
    expect(header.flagsCollection.isHeader, isTrue);
    expect(header.flagsCollection.isLiveRegion, isTrue);

    final dismiss = _nodeExact(tester, 'Dismiss · Usage limit reached');
    expect(dismiss.flagsCollection.isButton, isTrue);
    expect(dismiss.rect.height, greaterThanOrEqualTo(48));

    final switchButton = _nodeExact(tester, 'Switch to GPT-5 mini');
    expect(switchButton.flagsCollection.isButton, isTrue);
    expect(switchButton.rect.height, greaterThanOrEqualTo(48));

    final note = _nodeExact(
      tester,
      "Switching changes the model only: this connection can't run the "
      'failed turn again. Send it again after switching.',
    );
    expect(note.flagsCollection.isLiveRegion, isTrue);

    final details = _nodeExact(tester, 'Details');
    expect(details.flagsCollection.isButton, isTrue);
    expect(details.flagsCollection.isExpanded, Tristate.isFalse);
    expect(details.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, details);
    await tester.pumpAndSettle();

    final hide = _nodeExact(tester, 'Hide details');
    expect(hide.flagsCollection.isExpanded, Tristate.isTrue);
    expect(find.text('diag-line'), findsOneWidget);

    final copy = _nodeExact(tester, 'Copy diagnostics · Usage limit reached');
    expect(copy.flagsCollection.isButton, isTrue);
    expect(copy.rect.height, greaterThanOrEqualTo(48));

    _semanticsTap(tester, dismiss);
    expect(log, ['dismiss']);
    handle.dispose();
  });

  testWidgets('failure card: scheduled retry is a live region and Cancel '
      'is plain (retry time on its own live node)', (tester) async {
    final handle = tester.ensureSemantics();
    const nowMs = 1767225600000;
    const resetsAt = nowMs ~/ 1000 + 3600;
    await tester.pumpWidget(
      _app(
        FailureRecoveryCard(
          message: 'Usage limit reached',
          recovery: const PresentedRecovery(
            primary: RecoveryAction.retryAtReset,
            secondary: null,
            omittedExternal: false,
          ),
          diagnosticsText: '',
          resetsAt: resetsAt,
          nowMs: nowMs,
          onRetry: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final retryAt = 'Retry at ${formatResetClock(resetsAt)}';
    final retry = _nodeExact(tester, retryAt);
    expect(retry.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, retry);
    await tester.pump();

    final live = _nodeExact(tester, retryAt);
    expect(live.flagsCollection.isLiveRegion, isTrue);
    // Integrate28 A5: retryAt lives on its own live node above;
    // the button label is just Cancel, so the time is not
    // announced twice in one node.
    expect(_nodesExact(tester, 'Cancel · $retryAt'), isEmpty);
    final cancel = _nodeExact(tester, 'Cancel');
    expect(cancel.flagsCollection.isButton, isTrue);
    expect(cancel.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, cancel);
    await tester.pump();
    expect(_nodesExact(tester, 'Cancel'), isEmpty);
    expect(_nodesExact(tester, retryAt), hasLength(1));
    handle.dispose();
  });

  testWidgets('media txt card: named tile/download/share, feedback live, '
      'semantics tap opens preview', (tester) async {
    final handle = tester.ensureSemantics();
    final files = _Files('hello'.codeUnits);
    await tester.pumpWidget(
      _app(
        Center(
          child: SizedBox(
            width: 500,
            child: MediaArtifactCard(
              ref: const MediaTagRef(path: '/gateway/report.txt'),
              filesClient: () => files,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tile = _nodeExact(tester, 'report.txt · Tap to download');
    expect(tile.flagsCollection.isButton, isTrue);
    expect(tile.flagsCollection.isEnabled, Tristate.isTrue);
    expect(tile.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    final download = _nodeExact(tester, 'Download · report.txt');
    expect(download.flagsCollection.isButton, isTrue);
    expect(download.rect.width, greaterThanOrEqualTo(48));
    expect(download.rect.height, greaterThanOrEqualTo(48));
    final share = _nodeExact(tester, 'Share · report.txt');
    expect(share.flagsCollection.isButton, isTrue);
    expect(share.rect.height, greaterThanOrEqualTo(48));

    _semanticsTap(tester, download);
    await tester.pumpAndSettle();
    expect(files.paths, ['/gateway/report.txt']);
    expect(picker.names, ['report.txt']);
    final feedback = _nodeExact(tester, 'File saved');
    expect(feedback.flagsCollection.isLiveRegion, isTrue);

    final savedTile = _nodeExact(tester, 'report.txt · File saved');
    _semanticsTap(tester, savedTile);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(files.paths, ['/gateway/report.txt']);
    handle.dispose();
  });

  testWidgets('media image card: image and tile are named buttons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final png = image.encodePng(image.Image(width: 2, height: 2));
    final files = _Files(png);
    await tester.pumpWidget(
      _app(
        Center(
          child: SizedBox(
            width: 500,
            child: MediaArtifactCard(
              ref: const MediaTagRef(path: '/gateway/pic.png'),
              filesClient: () => files,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Load the bytes through the tile so the image itself renders.
    _semanticsTap(tester, _nodeExact(tester, 'pic.png · Tap to download'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    final nodes = _nodesExact(tester, 'pic.png · Tap to preview');
    expect(nodes, hasLength(2), reason: 'image button + tile button');
    for (final node in nodes) {
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    }
    final imageNode = nodes.firstWhere((node) => node.rect.height > 100);
    _semanticsTap(tester, imageNode);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(files.paths, ['/gateway/pic.png']);
    handle.dispose();
  });

  testWidgets('audio preview: named play button activates playback, then '
      'named pause', (tester) async {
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

    final play = _nodeExact(tester, 'Play');
    expect(play.flagsCollection.isButton, isTrue);
    expect(play.flagsCollection.isEnabled, Tristate.isTrue);
    expect(play.rect.width, greaterThanOrEqualTo(48));
    expect(play.rect.height, greaterThanOrEqualTo(48));
    _semanticsTap(tester, play);
    await tester.pumpAndSettle();

    expect(fixture.players.single.plays, 1);
    final pause = _nodeExact(tester, 'Pause');
    expect(pause.flagsCollection.isButton, isTrue);
    _semanticsTap(tester, pause);
    await tester.pumpAndSettle();
    expect(fixture.players.single.pauses, 1);
    handle.dispose();
  });
}
