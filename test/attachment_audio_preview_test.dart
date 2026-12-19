import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/attachment_draft.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/utils/audio_file_references.dart';
import 'package:hermes_android/core/utils/media_tags.dart';
import 'package:hermes_android/core/widgets/attachment_audio_preview.dart';
import 'package:hermes_android/core/widgets/attachment_draft_tile.dart';
import 'package:hermes_android/core/widgets/media_artifact_card.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

import 'support/audio_preview_fixture.dart';

final _bytes = Uint8List.fromList([1, 2, 3]);
const _play = Key('attachment-audio-play-pause');
Widget _app(AudioFixture fixture, Widget child, {double scale = 1}) =>
    fixture.wrap(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    );

class _Files extends Fake implements RemoteFilesDataSource {
  final paths = <String>[];
  Completer<RemoteFileDownload>? gate;
  Object? error;
  @override
  Future<RemoteFileDownload> download(String path) async {
    paths.add(path);
    if (error case final error?) throw error;
    return gate?.future ??
        RemoteFileDownload(filename: 'clip.wav', bytes: _bytes);
  }
}

void main() {
  test(
    'MIME and extension candidates are explicit; remote paths stay remote',
    () {
      expect(attachmentAudioExtension('CLIP.WAV'), 'wav');
      expect(attachmentAudioExtension('clip', 'audio/ogg; codecs=opus'), 'ogg');
      expect(attachmentAudioExtension('clip', 'audio/unknown'), '');
      expect(attachmentAudioExtension('x.m3u'), '');
      expect(
        audioPromptFileRefs(
          '@file:`/gateway/clip.wav`\n@file:https://host/a.wav\n@file:file:///private/a.wav',
        ).map((ref) => ref.path),
        ['/gateway/clip.wav'],
      );
    },
  );

  testWidgets(
    'picked audio tile: lazy play/pause, seek, no send, narrow large text',
    (tester) async {
      final fixture = AudioFixture();
      var removed = 0;
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final draft = AttachmentDraft(
        id: 'audio',
        cachedPath: '/private/cache/clip.wav',
        name: 'clip.wav',
        byteLength: 3,
        mediaType: 'audio/wav',
        kind: AttachmentDraftKind.genericFile,
      );
      await tester.pumpWidget(
        _app(
          fixture,
          AttachmentDraftTile(
            draft: draft,
            index: 0,
            total: 1,
            busy: false,
            onMovePrevious: () {},
            onMoveNext: () {},
            onRetry: () {},
            onRemove: () => removed++,
          ),
          scale: 2,
        ),
      );
      expect(find.byKey(_play), findsOneWidget);
      expect(fixture.players, isEmpty);
      expect(fixture.store.reads, isEmpty);
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      expect(fixture.store.reads, [draft.cachedPath]);
      final player = fixture.players.single;
      expect(player.sources.single, isA<DeviceFileSource>());
      expect(
        (player.sources.single as DeviceFileSource).path,
        isNot(draft.cachedPath),
      );
      expect(player.plays, 1);
      expect(find.byTooltip('Pause'), findsOneWidget);
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      expect(player.pauses, 1);
      final slider = tester.widget<Slider>(
        find.byKey(const Key('attachment-audio-seek')),
      );
      slider.onChanged!(0.5);
      await tester.pumpAndSettle();
      expect(player.seeks, [const Duration(seconds: 5)]);
      expect(find.text('0:05 / 0:10'), findsOneWidget);
      player.states.add(PlayerState.completed);
      await tester.pump();
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      expect(player.seeks.last, Duration.zero);
      expect(player.plays, 2);
      expect(removed, 0);
      expect(draft.status, AttachmentDraftStatus.ready);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(player.disposals, 1);
      expect(fixture.store.files.single.closes, 1);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'delivered card lazily loads; failure is sanitized and retry succeeds',
    (tester) async {
      final fixture = AudioFixture();
      final files = _Files()..error = StateError('secret-token-path');
      await tester.pumpWidget(
        _app(
          fixture,
          MediaArtifactCard(
            ref: const MediaTagRef(path: '/gateway/clip.wav'),
            filesClient: () => files,
            sourceIdentity: 'owner-a',
          ),
        ),
      );
      expect(files.paths, isEmpty);
      expect(fixture.players, isEmpty);
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attachment-audio-error')), findsOneWidget);
      expect(find.textContaining('secret-token-path'), findsNothing);
      expect(fixture.players, isEmpty);
      files.error = null;
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      expect(files.paths, ['/gateway/clip.wav', '/gateway/clip.wav']);
      expect(fixture.players.single.plays, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(fixture.players.single.disposals, 1);
    },
  );

  testWidgets('late remote fetch cannot play across A/B/A owner replacement', (
    tester,
  ) async {
    final fixture = AudioFixture();
    final files = _Files()..gate = Completer<RemoteFileDownload>();
    Future<void> build(String owner) => tester.pumpWidget(
      _app(
        fixture,
        MediaArtifactCard(
          ref: const MediaTagRef(path: '/gateway/clip.wav'),
          filesClient: () => files,
          sourceIdentity: owner,
        ),
      ),
    );
    await build('a');
    await tester.tap(find.byKey(_play));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await build('b');
    await build('a');
    files.gate!.complete(
      RemoteFileDownload(filename: 'clip.wav', bytes: _bytes),
    );
    await tester.pumpAndSettle();
    expect(fixture.players, isEmpty);
    expect(files.paths, ['/gateway/clip.wav']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('removal during local read or staging never starts playback', (
    tester,
  ) async {
    for (final staging in [false, true]) {
      final fixture = AudioFixture();
      final read = Completer<Uint8List>();
      final stage = Completer<AudioFixtureFile>();
      if (staging) {
        fixture.store.stageGate = stage;
      } else {
        fixture.store.readGate = read;
      }
      await tester.pumpWidget(
        _app(
          fixture,
          const AttachmentAudioPreview(
            sourceIdentity: 'draft',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      final file = AudioFixtureFile();
      if (staging) {
        stage.complete(file);
      } else {
        read.complete(_bytes);
      }
      await tester.pumpAndSettle();
      expect(fixture.players, isEmpty);
      expect(file.closes, staging ? 1 : 0);
      if (!staging) {
        // Removal cancels the stuck staging stream: no staged file
        // is ever handed over (real store deletes its staging dir).
        expect(fixture.store.files, isEmpty);
      }
    }
  });

  testWidgets(
    'native initialization timeout fences late success and joins disposal before deletion',
    (tester) async {
      final fixture = AudioFixture();
      final player = AudioFixturePlayer()
        ..sourceGate = Completer<void>()
        ..disposeGate = Completer<void>();
      fixture.makePlayer = () => player;
      await tester.pumpWidget(
        _app(
          fixture,
          AttachmentAudioPreview(
            sourceIdentity: 'draft',
            extension: 'wav',
            loadBytes: () async => _bytes,
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      expect(find.byKey(const Key('attachment-audio-error')), findsOneWidget);
      expect(fixture.store.files.single.closes, 0);
      expect(player.disposals, 0);
      player.sourceGate!.complete();
      await tester.pump();
      expect(player.plays, 0);
      expect(player.disposals, 1);
      expect(fixture.store.files.single.closes, 0);
      player.disposeGate!.complete();
      await tester.pumpAndSettle();
      expect(fixture.store.files.single.closes, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('codec failure keeps save/share fallback and offers retry', (
    tester,
  ) async {
    final fixture = AudioFixture()
      ..makePlayer = () =>
          AudioFixturePlayer()
            ..sourceError = UnsupportedError('sensitive native detail');
    await tester.pumpWidget(
      _app(
        fixture,
        MediaArtifactCard(
          ref: const MediaTagRef(path: '/gateway/unsupported.opus'),
          filesClient: () => _Files(),
          sourceIdentity: 'a',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('attachment-audio-error')), findsOneWidget);
    expect(find.byTooltip('Retry'), findsOneWidget);
    expect(find.textContaining('sensitive native detail'), findsNothing);
    expect(find.byTooltip('Download'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
    expect(fixture.players.single.disposals, 1);
    expect(fixture.store.files.single.closes, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('a slow older Play tap cannot steal a newer attachment player', (
    tester,
  ) async {
    final fixture = AudioFixture();
    final pending = Completer<Uint8List>();
    await tester.pumpWidget(
      _app(
        fixture,
        Column(
          children: [
            AttachmentAudioPreview(
              sourceIdentity: 'a',
              extension: 'wav',
              loadBytes: () => pending.future,
            ),
            AttachmentAudioPreview(
              sourceIdentity: 'b',
              extension: 'wav',
              loadBytes: () async => _bytes,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(_play).first);
    await tester.pump();
    await tester.tap(find.byKey(_play).last);
    await tester.pump();
    expect(fixture.players.single.plays, 1);
    pending.complete(_bytes);
    await tester.pumpAndSettle();
    expect(fixture.players.length, 2);
    expect(fixture.players[0].plays, 1);
    expect(fixture.players[0].pauses, 0);
    expect(fixture.players[1].plays, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final cover in [false, true]) {
    testWidgets(
      'suspension revokes the initial held play intent (cover=$cover)',
      (tester) async {
        final fixture = AudioFixture();
        final player = AudioFixturePlayer()..sourceGate = Completer<void>();
        fixture.makePlayer = () => player;
        await tester.pumpWidget(
          _app(
            fixture,
            AttachmentAudioPreview(
              sourceIdentity: 'a',
              extension: 'wav',
              loadBytes: () async => _bytes,
            ),
          ),
        );
        await tester.tap(find.byKey(_play));
        await tester.pump();
        if (cover) {
          final context = tester.element(find.byType(AttachmentAudioPreview));
          unawaited(
            showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(content: Text('Covered')),
            ),
          );
          await tester.pump();
          Navigator.of(context).pop();
          // Finish the popup exit before releasing native initialization.
          await tester.pump(const Duration(seconds: 1));
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
        }
        player.sourceGate!.complete();
        await tester.pumpAndSettle();
        try {
          expect(player.plays, 0);
          await tester.tap(find.byKey(_play));
          await tester.pumpAndSettle();
          expect(player.plays, 1);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      },
    );
  }

  testWidgets(
    'late duration cannot overwrite a replacement source projection',
    (tester) async {
      final fixture = AudioFixture();
      final old = AudioFixturePlayer()..durationGate = Completer<Duration?>();
      var creates = 0;
      fixture.makePlayer = () => creates++ == 0 ? old : AudioFixturePlayer();
      Future<void> build(String owner) => tester.pumpWidget(
        _app(
          fixture,
          AttachmentAudioPreview(
            sourceIdentity: owner,
            extension: 'wav',
            loadBytes: () async => _bytes,
          ),
        ),
      );
      await build('a');
      await tester.tap(find.byKey(_play));
      await tester.pump();
      await build('b');
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      old.durationGate!.complete(const Duration(seconds: 99));
      await tester.pump();
      fixture.players.last.positions.add(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('0:02 / 0:10'), findsOneWidget);
      expect(find.text('0:02 / 1:39'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'native duration stream errors are sanitized and handled, not zone errors',
    (tester) async {
      final fixture = AudioFixture();
      await tester.pumpWidget(
        _app(
          fixture,
          AttachmentAudioPreview(
            sourceIdentity: 'a',
            extension: 'wav',
            loadBytes: () async => _bytes,
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      fixture.players.single.durations.addError(
        StateError('sensitive codec detail'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attachment-audio-error')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(fixture.players.single.disposals, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'retained card owner replacement joins a held play then disposes its source',
    (tester) async {
      final fixture = AudioFixture();
      final player = AudioFixturePlayer()..playGate = Completer<void>();
      fixture.makePlayer = () => player;
      final files = _Files();
      Future<void> build(String owner) => tester.pumpWidget(
        _app(
          fixture,
          MediaArtifactCard(
            ref: const MediaTagRef(path: '/gateway/clip.wav'),
            filesClient: () => files,
            sourceIdentity: owner,
          ),
        ),
      );
      await build('a');
      await tester.tap(find.byKey(_play));
      await tester.pump();
      expect(player.plays, 1);
      await build('b');
      expect(player.disposals, 0);
      expect(fixture.store.files.single.closes, 0);
      player.playGate!.complete();
      await tester.pumpAndSettle();
      expect(player.pauses, greaterThanOrEqualTo(1));
      expect(player.disposals, 1);
      expect(fixture.store.files.single.closes, 1);
      expect(find.byTooltip('Play'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('covering popup pauses; closing it does not resume audio', (
    tester,
  ) async {
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture,
        AttachmentAudioPreview(
          sourceIdentity: 'a',
          extension: 'wav',
          loadBytes: () async => _bytes,
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(AttachmentAudioPreview));
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('Covered')),
      ),
    );
    await tester.pumpAndSettle();
    expect(fixture.players.single.pauses, 1);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(fixture.players.single.plays, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'background pause does not autoplay on resume; peer play pauses previous',
    (tester) async {
      final fixture = AudioFixture();
      await tester.pumpWidget(
        _app(
          fixture,
          Column(
            children: [
              for (final id in ['a', 'b'])
                AttachmentAudioPreview(
                  sourceIdentity: id,
                  extension: 'wav',
                  loadBytes: () async => _bytes,
                ),
            ],
          ),
        ),
      );
      await tester.tap(find.byKey(_play).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_play).last);
      await tester.pumpAndSettle();
      expect(fixture.players[0].pauses, 1);
      expect(fixture.players[1].plays, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fixture.players[1].pauses, 1);
      expect(fixture.players.map((p) => p.plays), [1, 1]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'scrub end retains fraction until committed seek applies before pause',
    (tester) async {
      final handle = tester.ensureSemantics();
      final fixture = AudioFixture();
      await tester.pumpWidget(
        _app(
          fixture,
          const AttachmentAudioPreview(
            sourceIdentity: 'scrub',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      final player = fixture.players.single;
      player.calls.clear();
      final gate = player.seekGate = Completer<void>();
      Slider slider() =>
          tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
      slider().onChangeStart!(0.2);
      slider().onChanged!(0.2);
      await tester.pump();
      slider().onChanged!(0.8);
      slider().onChangeEnd!(0.8);
      await tester.pump();
      // Thumb, label and semantics stay at the scrub target while the
      // committed flush is gated behind the in-flight seek: no flicker
      // back to the old position.
      expect(slider().value, 0.8);
      expect(find.text('0:08 / 0:10'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Audio position · 0:08 / 0:10'),
        findsOneWidget,
      );
      // Pause joins the committed flush: native pause must wait.
      await tester.tap(find.byKey(_play));
      await tester.pump();
      expect(player.calls, ['seek:2000']);
      gate.complete();
      await tester.pumpAndSettle();
      expect(player.calls, ['seek:2000', 'seek:8000', 'pause']);
      expect(find.text('0:08 / 0:10'), findsOneWidget);
      expect(tester.takeException(), isNull);
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('seek banner: failed sets, superseded keeps, applied clears', (
    tester,
  ) async {
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture,
        const AttachmentAudioPreview(
          sourceIdentity: 'banner',
          extension: 'wav',
          localPath: '/private/cache/clip.wav',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final player = fixture.players.single;
    Slider slider() =>
        tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
    const banner = Key('attachment-audio-seek-error');
    player.seekError = StateError('native seek failed');
    slider().onChangeStart!(0.5);
    slider().onChangeEnd!(0.5);
    await tester.pumpAndSettle();
    expect(find.byKey(banner), findsOneWidget);
    expect(find.textContaining('Could not seek in this audio'), findsOneWidget);
    // Session survives at the old position.
    expect(find.byTooltip('Pause'), findsOneWidget);
    // A superseded seek must not clear the banner.
    player.seekError = null;
    await tester.pump(const Duration(milliseconds: 150));
    final gate = player.seekGate = Completer<void>();
    slider().onChanged!(0.3);
    await tester.pump();
    slider().onChanged!(0.4);
    await tester.tap(find.byKey(_play)); // pause drops uncommitted 0.4
    await tester.pump();
    expect(find.byKey(banner), findsOneWidget);
    // The gated leading seek is a STALE epoch (0.4 was submitted
    // after it): its applied outcome must not clear the banner.
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(banner), findsOneWidget);
    // A fresh applied seek (latest epoch) clears it.
    await tester.pump(const Duration(milliseconds: 150));
    slider().onChangeStart!(0.6);
    slider().onChangeEnd!(0.6);
    await tester.pumpAndSettle();
    expect(find.byKey(banner), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'stale flush failure does not resurrect banner after newer applied seek',
    (tester) async {
      final fixture = AudioFixture();
      await tester.pumpWidget(
        _app(
          fixture,
          const AttachmentAudioPreview(
            sourceIdentity: 'stale-banner',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      final player = fixture.players.single;
      Slider slider() =>
          tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
      const banner = Key('attachment-audio-seek-error');
      // A: committed flush seek, gated, will fail; B will apply.
      final gate = player.seekGate = Completer<void>();
      player.seekErrorQueue.addAll([StateError('native seek failed'), null]);
      slider().onChangeStart!(0.2);
      slider().onChangeEnd!(0.2);
      await tester.pump();
      // B: newer scrub seek pending behind A; it will apply.
      slider().onChangeStart!(0.8);
      slider().onChanged!(0.8);
      slider().onChangeEnd!(0.8);
      await tester.pump();
      // Release A only for its own execution: clear gate+error so B
      // (queued behind) applies, A fails first.
      player.seekGate = null;
      gate.complete();
      await tester.pumpAndSettle();
      // Final position is B's applied seek: banner stays clean even
      // though A's handler settled around B's.
      expect(player.seeks.last, const Duration(seconds: 8));
      expect(find.byKey(banner), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('mirror: stale applied seek does not clear newer failed banner', (
    tester,
  ) async {
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture,
        const AttachmentAudioPreview(
          sourceIdentity: 'stale-banner-mirror',
          extension: 'wav',
          localPath: '/private/cache/clip.wav',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final player = fixture.players.single;
    Slider slider() =>
        tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
    const banner = Key('attachment-audio-seek-error');
    final gate = player.seekGate = Completer<void>();
    player.seekErrorQueue.addAll([null, StateError('native seek failed')]);
    slider().onChangeStart!(0.2);
    slider().onChangeEnd!(0.2);
    await tester.pump();
    slider().onChangeStart!(0.8);
    slider().onChanged!(0.8);
    slider().onChangeEnd!(0.8);
    await tester.pump();
    player.seekGate = null;
    gate.complete();
    await tester.pumpAndSettle();
    // B (latest) failed: banner must remain.
    expect(find.byKey(banner), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('short media: catch-up does not release scrub before settle', (
    tester,
  ) async {
    final fixture = AudioFixture();
    fixture.makePlayer = () =>
        AudioFixturePlayer()..duration = const Duration(seconds: 2);
    await tester.pumpWidget(
      _app(
        fixture,
        const AttachmentAudioPreview(
          sourceIdentity: 'short',
          extension: 'wav',
          localPath: '/private/cache/clip.wav',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final player = fixture.players.single;
    final gate = player.seekGate = Completer<void>();
    Slider slider() =>
        tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
    slider().onChangeStart!(0.1);
    slider().onChanged!(0.1);
    slider().onChangeEnd!(0.1);
    await tester.pump();
    // Native position still 0, only 200 ms from the 200 ms target:
    // the old absolute 250 ms catch-up released the thumb here.
    player.positions.add(Duration.zero);
    await tester.pump();
    expect(slider().value, 0.1);
    expect(find.text('0:00 / 0:02'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(slider().value, 0.1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('disposed seek outcome is banner-neutral', (tester) async {
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture,
        const AttachmentAudioPreview(
          sourceIdentity: 'disposed-banner',
          extension: 'wav',
          localPath: '/private/cache/clip.wav',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final player = fixture.players.single;
    Slider slider() =>
        tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
    const banner = Key('attachment-audio-seek-error');
    player.seekError = StateError('native seek failed');
    slider().onChangeStart!(0.5);
    slider().onChangeEnd!(0.5);
    await tester.pumpAndSettle();
    expect(find.byKey(banner), findsOneWidget);
    // Gate a committed seek, then dispose the widget: the disposed
    // outcome must not clear (or re-set) the banner on a dead tree,
    // and teardown must not throw.
    player.seekError = null;
    await tester.pump(const Duration(milliseconds: 150));
    final gate = player.seekGate = Completer<void>();
    slider().onChangeStart!(0.7);
    slider().onChangeEnd!(0.7);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'applied seek without position emit retains fraction until catch-up',
    (tester) async {
      final fixture = AudioFixture();
      await tester.pumpWidget(
        _app(
          fixture,
          const AttachmentAudioPreview(
            sourceIdentity: 'catch-up',
            extension: 'wav',
            localPath: '/private/cache/clip.wav',
          ),
        ),
      );
      await tester.tap(find.byKey(_play));
      await tester.pumpAndSettle();
      final player = fixture.players.single;
      // The fake emits NO position on seek: applied alone must not
      // flicker the thumb back to the old position.
      player.emitPositionOnSeek = false;
      Slider slider() =>
          tester.widget<Slider>(find.byKey(const Key('attachment-audio-seek')));
      Future<void> scrubTo(double value) async {
        await tester.pump(const Duration(milliseconds: 150));
        slider().onChangeStart!(value);
        slider().onChangeEnd!(value);
        await tester.pumpAndSettle();
      }

      // Forward: settle applied, no emit, fraction retained.
      await scrubTo(0.8);
      expect(slider().value, 0.8);
      expect(find.text('0:08 / 0:10'), findsOneWidget);
      // Stale pre-seek emit does not release it.
      player.positions.add(Duration.zero);
      await tester.pump();
      expect(slider().value, 0.8);
      // Position approaching the target releases to the player.
      player.positions.add(const Duration(milliseconds: 7900));
      await tester.pump();
      expect(slider().value, closeTo(0.79, 0.001));

      // Backward: stale origin emit holds, approach releases.
      await scrubTo(0.2);
      expect(slider().value, 0.2);
      player.positions.add(const Duration(milliseconds: 7900));
      await tester.pump();
      expect(slider().value, 0.2);
      player.positions.add(const Duration(milliseconds: 2100));
      await tester.pump();
      expect(slider().value, closeTo(0.21, 0.001));

      // Playing overshoot past a forward target never sticks.
      await scrubTo(0.5);
      expect(slider().value, 0.5);
      player.positions.add(const Duration(seconds: 6));
      await tester.pump();
      expect(slider().value, closeTo(0.6, 0.001));

      // Backward seek, sparse playing emit past the target releases.
      await scrubTo(0.3);
      expect(slider().value, 0.3);
      player.positions.add(const Duration(seconds: 4));
      await tester.pump();
      expect(slider().value, closeTo(0.4, 0.001));

      // Paused, no emit: retained target displays; the position
      // arriving at the target releases and playback then moves on.
      await tester.tap(find.byKey(_play)); // pause
      await tester.pumpAndSettle();
      await scrubTo(0.8);
      expect(slider().value, 0.8);
      expect(find.text('0:08 / 0:10'), findsOneWidget);
      player.positions.add(const Duration(seconds: 8));
      await tester.pump();
      player.positions.add(const Duration(milliseconds: 8500));
      await tester.pump();
      expect(slider().value, closeTo(0.85, 0.001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('semantics increase/decrease step 10% through seek path', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fixture = AudioFixture();
    await tester.pumpWidget(
      _app(
        fixture,
        const AttachmentAudioPreview(
          sourceIdentity: 'sem-step',
          extension: 'wav',
          localPath: '/private/cache/clip.wav',
        ),
      ),
    );
    await tester.tap(find.byKey(_play));
    await tester.pumpAndSettle();
    final player = fixture.players.single;
    player.seeks.clear();
    void act(SemanticsAction action) {
      final node = tester.getSemantics(find.bySemanticsLabel('Audio position'));
      tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
        node.id,
        action,
      );
    }

    act(SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(player.seeks.last, const Duration(seconds: 1));
    expect(find.text('0:01 / 0:10'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    act(SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(player.seeks.last, const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 150));
    act(SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(player.seeks.last, const Duration(seconds: 1));
    expect(find.text('0:01 / 0:10'), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
