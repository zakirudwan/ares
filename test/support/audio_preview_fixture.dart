import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/attachment_audio_service.dart';
import 'package:hermes_android/core/services/attachment_video_service.dart';
import 'package:hermes_android/core/widgets/attachment_audio_preview.dart';

class AudioFixtureFile implements AttachmentVideoFile {
  int closes = 0;
  @override
  File get file => File('/private/ares-synthetic-audio/attachment.wav');
  @override
  Future<void> close() async => closes++;
}

class AudioFixtureStore extends AttachmentAudioFileStore {
  final reads = <String>[];
  final files = <AudioFixtureFile>[];
  Completer<Uint8List>? readGate;
  Completer<AttachmentVideoFile>? stageGate;
  Object? error;
  @override
  Future<Uint8List> readLocal(String path) async {
    reads.add(path);
    return readGate?.future ?? Uint8List.fromList([1, 2, 3]);
  }

  @override
  Stream<List<int>> openLocal(String path) {
    reads.add(path);
    final gate = readGate;
    if (gate != null) return Stream.fromFuture(gate.future);
    return Stream.value(Uint8List.fromList([1, 2, 3]));
  }

  @override
  Future<AttachmentVideoFile> stageStream(
    Stream<List<int>> source,
    String extension, {
    Future<void>? cancelled,
  }) async {
    if (error case final error?) throw error;
    // Drain like the real store: a held local read holds staging;
    // cancellation aborts the drain like the real store.
    final drain = () async {
      await for (final _ in source) {}
    }();
    if (cancelled != null) {
      await Future.any<void>([
        drain,
        cancelled.then((_) => throw const StagingCancelledException()),
      ]);
    } else {
      await drain;
    }
    if (stageGate case final gate?) return gate.future;
    final file = AudioFixtureFile();
    files.add(file);
    return file;
  }

  @override
  Future<AttachmentVideoFile> stage(Uint8List bytes, String extension) async {
    if (error case final error?) throw error;
    if (stageGate case final gate?) return gate.future;
    final file = AudioFixtureFile();
    files.add(file);
    return file;
  }
}

class AudioFixturePlayer extends Fake implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final events = StreamController<AudioEvent>.broadcast(sync: true);
  final sources = <Source>[];
  final seeks = <Duration>[];

  /// Native call order ('seek:2000', 'pause', 'resume') for ordering tests.
  final calls = <String>[];
  int plays = 0;
  int pauses = 0;
  int disposals = 0;
  Completer<void>? sourceGate;
  Completer<void>? playGate;
  Completer<void>? pauseGate;
  Completer<void>? seekGate;
  Completer<void>? disposeGate;
  Object? sourceError;
  Object? disposeError;
  Object? pauseError;
  Object? seekError;

  /// Real players may not emit the new position before (or at all
  /// after) a seek returns, especially while paused. Tests for
  /// post-settle catch-up set this false and emit positions manually;
  /// the default emit-before-return hid the flicker it masked.
  bool emitPositionOnSeek = true;

  /// Per-seek outcomes in call order (null = apply); takes precedence
  /// over [seekError] so gated A/B races can fail independently.
  final seekErrorQueue = <Object?>[];
  Completer<Duration?>? durationGate;
  Duration duration = const Duration(seconds: 10);
  @override
  Stream<PlayerState> get onPlayerStateChanged => states.stream;
  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Stream<Duration> get onDurationChanged => durations.stream;
  @override
  Stream<AudioEvent> get eventStream => events.stream;
  @override
  Future<void> setReleaseMode(ReleaseMode mode) async {}
  @override
  Future<void> setSource(Source source) async {
    sources.add(source);
    await sourceGate?.future;
    if (sourceError case final error?) throw error;
  }

  @override
  Future<Duration?> getDuration() async => durationGate?.future ?? duration;
  @override
  Future<void> resume() async {
    calls.add('resume');
    plays++;
    await playGate?.future;
    states.add(PlayerState.playing);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    pauses++;
    await pauseGate?.future;
    if (pauseError case final error?) throw error;
    states.add(PlayerState.paused);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    seeks.add(position);
    await seekGate?.future;
    final queued = seekErrorQueue.isEmpty
        ? seekError
        : seekErrorQueue.removeAt(0);
    if (queued case final error?) throw error;
    if (emitPositionOnSeek) positions.add(position);
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await disposeGate?.future;
    if (disposeError case final error?) throw error;
    await states.close();
    await positions.close();
    await durations.close();
    await events.close();
  }
}

class AudioFixture {
  final store = AudioFixtureStore();
  final players = <AudioFixturePlayer>[];
  final sessions = <AttachmentAudioSession>[];
  AudioFixturePlayer Function()? makePlayer;
  AttachmentAudioSession create() {
    final session = AttachmentAudioSession(
      fileStore: store,
      createPlayer: () {
        final player = makePlayer?.call() ?? AudioFixturePlayer();
        players.add(player);
        return player;
      },
    );
    sessions.add(session);
    return session;
  }

  Widget wrap(Widget child) =>
      AttachmentAudioEnvironment(createSession: create, child: child);
}
