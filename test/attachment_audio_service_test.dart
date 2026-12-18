import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/attachment_audio_service.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';

import 'support/audio_preview_fixture.dart';

void main() {
  test(
    'real staging snapshots bounded audio bytes and removes only its owned directory',
    () async {
      final root = Directory(
        Platform.environment['TMPDIR'] ?? Directory.systemTemp.path,
      ).createTempSync('ares-audio-store-');
      addTearDown(() => root.deleteSync(recursive: true));
      final sentinel = File('${root.path}/unrelated')
        ..writeAsStringSync('keep');
      final store = AttachmentAudioFileStore(
        temporaryDirectoryProvider: () async => root,
      );
      final bytes = Uint8List.fromList([1, 2, 3]);
      final pending = store.stage(bytes, 'WAV');
      bytes[0] = 99;
      final staged = await pending;
      expect(await staged.file.readAsBytes(), [1, 2, 3]);
      expect(staged.file.path, endsWith('/attachment.wav'));
      await staged.close();
      await staged.close();
      expect(await staged.file.exists(), false);
      expect(sentinel.readAsStringSync(), 'keep');
      await expectLater(
        store.stage(Uint8List(0), 'wav'),
        throwsFormatException,
      );
      await expectLater(
        store.stage(Uint8List(1), '../wav'),
        throwsFormatException,
      );
      await expectLater(
        store.stage(Uint8List(1), 'm3u8'),
        throwsFormatException,
      );
      expect(root.listSync().length, 1);
    },
  );

  test(
    'local composer snapshot refuses over-budget files without unbounded buffering',
    () async {
      final root = Directory(
        Platform.environment['TMPDIR'] ?? Directory.systemTemp.path,
      ).createTempSync('ares-audio-read-');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File('${root.path}/synthetic.bin');
      final handle = file.openSync(mode: FileMode.write);
      handle.truncateSync(maxAttachmentDownloadBytes + 1);
      handle.closeSync();
      const store = AttachmentAudioFileStore();
      await expectLater(store.readLocal(file.path), throwsFormatException);
      expect(file.lengthSync(), maxAttachmentDownloadBytes + 1);
    },
  );

  test(
    'concurrent play claims serialize; old queued claims cannot revive after close',
    () async {
      final fixture = AudioFixture();
      final a = fixture.create();
      final b = fixture.create();
      await a.open(() async => Uint8List.fromList([1]), 'wav');
      await b.open(() async => Uint8List.fromList([2]), 'wav');
      final first = a.play();
      final second = b.play();
      await Future.wait([first, second]);
      expect(
        fixture.players[0].plays,
        0,
        reason: 'A newer queued gesture supersedes an unstarted claim.',
      );
      expect(fixture.players[0].pauses, 0);
      expect(fixture.players[1].plays, 1);
      final stale = a.play();
      final closed = a.close();
      await Future.wait([stale, closed]);
      expect(fixture.players[0].plays, 0);
      await b.close();
      expect(fixture.players.map((player) => player.disposals), [1, 1]);
    },
  );

  test(
    'owner closing after peer pause queues still joins exact native teardown',
    () async {
      final fixture = AudioFixture();
      final player = AudioFixturePlayer();
      var creates = 0;
      fixture.makePlayer = () => creates++ == 0 ? player : AudioFixturePlayer();
      final a = fixture.create();
      final b = fixture.create();
      await a.open(() async => Uint8List.fromList([1]), 'wav');
      await b.open(() async => Uint8List.fromList([2]), 'wav');
      await a.play();
      player.seekGate = Completer<void>();
      player.pauseGate = Completer<void>();
      final seek = a.seek(const Duration(seconds: 2));
      await pumpEventQueue();
      final play = b.play();
      await pumpEventQueue();
      final close = a.close();
      player.seekGate!.complete();
      try {
        await pumpEventQueue();
        expect(fixture.players[1].plays, 0);
      } finally {
        player.pauseGate!.complete();
        await Future.wait([seek, play, close]);
        await b.close();
      }
    },
  );

  test(
    'a new claimant joins a closing native owner before it can play',
    () async {
      final fixture = AudioFixture();
      final player = AudioFixturePlayer()
        ..pauseGate = Completer<void>()
        ..disposeGate = Completer<void>();
      var creates = 0;
      fixture.makePlayer = () => creates++ == 0 ? player : AudioFixturePlayer();
      final a = fixture.create();
      final b = fixture.create();
      await a.open(() async => Uint8List.fromList([1]), 'wav');
      await b.open(() async => Uint8List.fromList([2]), 'wav');
      await a.play();
      final close = a.close();
      final play = b.play();
      await pumpEventQueue();
      expect(fixture.players[1].plays, 0);
      player.pauseGate!.complete();
      await pumpEventQueue();
      expect(fixture.players[1].plays, 0);
      player.disposeGate!.complete();
      await Future.wait([close, play]);
      expect(fixture.players[1].plays, 1);
      await b.close();
    },
  );

  test(
    'failed peer pause retains arbitration authority until it can stop',
    () async {
      final fixture = AudioFixture();
      final a = fixture.create();
      final b = fixture.create();
      final c = fixture.create();
      await a.open(() async => Uint8List.fromList([1]), 'wav');
      await b.open(() async => Uint8List.fromList([2]), 'wav');
      await c.open(() async => Uint8List.fromList([3]), 'wav');
      await a.play();
      fixture.players[0].pauseError = StateError('native pause refused');
      await expectLater(b.play(), throwsStateError);
      await b.close();
      await expectLater(c.play(), throwsStateError);
      expect(fixture.players[2].plays, 0);
      fixture.players[0].pauseError = null;
      await a.close();
      await c.close();
    },
  );

  test(
    'late native play is paused after permission loss, never auto-resumed',
    () async {
      final fixture = AudioFixture();
      final player = AudioFixturePlayer()..playGate = Completer<void>();
      fixture.makePlayer = () => player;
      final session = fixture.create();
      await session.open(() async => Uint8List.fromList([1]), 'wav');
      final play = session.play();
      await pumpEventQueue();
      expect(player.plays, 1);
      final paused = session.setAllowed(false);
      player.playGate!.complete();
      await Future.wait([play, paused]);
      expect(player.pauses, greaterThanOrEqualTo(1));
      await session.setAllowed(true);
      expect(player.plays, 1);
      await session.close();
    },
  );

  test('seek storm coalesces latest-wins; pause drops pending seek', () async {
    final fixture = AudioFixture();
    final session = fixture.create();
    await session.open(() async => Uint8List.fromList([1]), 'wav');
    final player = fixture.players.single;
    final results = <Future<ThrottleResult>>[
      for (var i = 0; i < 20; i++) session.seek(Duration(seconds: i)),
    ];
    // Leading seek only; the rest collapse into one pending slot.
    await pumpEventQueue();
    expect(player.seeks, [Duration.zero]);
    // A committed flush seek of the same final value is the barrier
    // (no public flushSeek): it replaces the pending slot.
    final flushed = await session.seek(
      const Duration(seconds: 19),
      flush: true,
    );
    expect(flushed.outcome, ThrottleOutcome.applied);
    final outcomes = await Future.wait(results);
    expect(player.seeks, [Duration.zero, const Duration(seconds: 19)]);
    expect(
      outcomes.where((r) => r.outcome == ThrottleOutcome.applied).length,
      1,
    );
    expect(
      outcomes.where((r) => r.outcome == ThrottleOutcome.superseded).length,
      19,
    );
    // A pending seek is stale once pause is pressed: never applied.
    unawaited(session.seek(const Duration(seconds: 3)));
    final stale = session.seek(const Duration(seconds: 4));
    await session.pause();
    expect((await stale).outcome, ThrottleOutcome.superseded);
    await pumpEventQueue();
    expect(player.seeks, [
      Duration.zero,
      const Duration(seconds: 19),
      const Duration(seconds: 3),
    ]);
    await session.close();
  });

  test('native seek failure reports failed and session survives', () async {
    final fixture = AudioFixture();
    final player = _SeekFailingPlayer();
    fixture.makePlayer = () => player;
    final session = fixture.create();
    await session.open(() async => Uint8List.fromList([1]), 'wav');
    final failed = await session.seek(const Duration(seconds: 2));
    expect(failed.outcome, ThrottleOutcome.failed);
    expect(failed.error, isA<StateError>());
    // Session is alive: a flushed retry applies and play still works.
    final retried = await session.seek(const Duration(seconds: 5), flush: true);
    expect(retried.outcome, ThrottleOutcome.applied);
    await session.play();
    expect(player.plays, 1);
    await session.close();
  });

  test(
    'committed flush seek applies before pause despite gated in-flight',
    () async {
      final fixture = AudioFixture();
      final session = fixture.create();
      await session.open(() async => Uint8List.fromList([1]), 'wav');
      final player = fixture.players.single;
      await session.play();
      player.calls.clear();
      final gate = player.seekGate = Completer<void>();
      // Scrub: leading seek gated in flight, final position committed.
      final leading = session.seek(const Duration(seconds: 2));
      await pumpEventQueue();
      final committed = session.seek(const Duration(seconds: 8), flush: true);
      await pumpEventQueue();
      // Pause must not drop the committed final position.
      final paused = session.pause();
      await pumpEventQueue();
      expect(player.calls, ['seek:2000']);
      gate.complete();
      await Future.wait([leading, committed, paused]);
      expect((await committed).outcome, ThrottleOutcome.applied);
      // Final position applied before the native pause.
      expect(player.calls, ['seek:2000', 'seek:8000', 'pause']);
      await session.close();
    },
  );

  test(
    'committed seek pending at close reports disposed, not applied',
    () async {
      final fixture = AudioFixture();
      final session = fixture.create();
      await session.open(() async => Uint8List.fromList([1]), 'wav');
      final player = fixture.players.single;
      final gate = player.seekGate = Completer<void>();
      final leading = session.seek(const Duration(seconds: 2));
      await pumpEventQueue();
      final committed = session.seek(const Duration(seconds: 8), flush: true);
      await pumpEventQueue();
      final closing = session.close();
      gate.complete();
      await closing;
      expect((await leading).outcome, ThrottleOutcome.applied);
      expect((await committed).outcome, ThrottleOutcome.disposed);
      expect(player.seeks, [const Duration(seconds: 2)]);
    },
  );

  test(
    'committed seek applies before play and before setAllowed(false)',
    () async {
      final fixture = AudioFixture();
      final session = fixture.create();
      await session.open(() async => Uint8List.fromList([1]), 'wav');
      final player = fixture.players.single;
      var gate = player.seekGate = Completer<void>();
      final leading = session.seek(const Duration(seconds: 2));
      await pumpEventQueue();
      final committed = session.seek(const Duration(seconds: 8), flush: true);
      await pumpEventQueue();
      final played = session.play();
      await pumpEventQueue();
      expect(player.calls, ['seek:2000']);
      gate.complete();
      player.seekGate = null;
      await Future.wait([leading, committed, played]);
      expect(player.calls, ['seek:2000', 'seek:8000', 'resume']);
      expect((await committed).outcome, ThrottleOutcome.applied);

      // Backgrounding (setAllowed false) joins committed seek first too.
      player.calls.clear();
      await session.setAllowed(true);
      gate = player.seekGate = Completer<void>();
      final leading2 = session.seek(const Duration(seconds: 3));
      await pumpEventQueue();
      final committed2 = session.seek(const Duration(seconds: 9), flush: true);
      await pumpEventQueue();
      final backgrounded = session.setAllowed(false);
      await pumpEventQueue();
      expect(player.calls, ['seek:3000']);
      gate.complete();
      player.seekGate = null;
      await Future.wait([leading2, committed2, backgrounded]);
      expect(player.calls, ['seek:3000', 'seek:9000', 'pause']);
      await session.close();
    },
  );
  test('close cancels a stuck staging stream instead of hanging', () async {
    final fixture = AudioFixture();
    final session = fixture.create();
    final source = StreamController<List<int>>();
    addTearDown(source.close);
    final opening = session.openStream(() => source.stream, 'wav');
    await pumpEventQueue();
    await session.close().timeout(const Duration(seconds: 5));
    await expectLater(opening, throwsA(isA<StagingCancelledException>()));
    expect(fixture.players, isEmpty);
  });
}

class _SeekFailingPlayer extends AudioFixturePlayer {
  var _failuresLeft = 1;

  @override
  Future<void> seek(Duration position) async {
    if (_failuresLeft > 0) {
      _failuresLeft--;
      throw StateError('native seek failed');
    }
    return super.seek(position);
  }
}
