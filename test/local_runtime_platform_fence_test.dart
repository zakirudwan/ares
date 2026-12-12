import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/local_runtime_platform.dart';

class _Fake implements LocalRuntimePlatform {
  LocalRuntimeStartResult result = const LocalRuntimeStartResult(
    ok: true,
    port: 0,
    token: 't',
    generation: 1,
  );
  Object? startError;
  int stopCalls = 0;
  int stopFailuresLeft = 0;
  Completer<LocalRuntimeStartResult>? pendingStart;

  @override
  Future<LocalRuntimeCapabilities> getCapabilities() async =>
      const LocalRuntimeCapabilities(supported: true, buildEnabled: true);
  @override
  Future<LocalRuntimeStatus> getStatus() async => const LocalRuntimeStatus(
    supported: true,
    runtimeState: 'stopped',
    modelInstalled: true,
  );
  @override
  Stream<LocalRuntimeStatus> statusStream() => const Stream.empty();
  @override
  Future<Map<String, Object?>> selectModel({String? modelId}) async => {};
  @override
  Future<Map<String, Object?>> startDownload({String? modelId}) async => {};
  @override
  Future<LocalRuntimeStatus> pauseDownload() => getStatus();
  @override
  Future<LocalRuntimeStatus> cancelDownload() => getStatus();
  @override
  Future<bool> deleteModel({String? modelId}) async => true;
  @override
  Future<LocalRuntimeStartResult> startRuntime({String? modelId}) async {
    if (pendingStart != null) return pendingStart!.future;
    if (startError != null) throw startError!;
    return result;
  }

  @override
  Future<void> stopRuntime() async {
    stopCalls++;
    if (stopFailuresLeft > 0) {
      stopFailuresLeft--;
      throw StateError('stop failed');
    }
  }
}

void main() {
  test('ok but invalid port stops the orphan worker', () async {
    final fake = _Fake();
    final c = LocalRuntimeController(
      platform: fake,
      healthProbe: (_, _) async => true,
    );
    final res = await c.startRuntime();
    expect(res.ok, isFalse); // invalid ok:true never passed through
    expect(fake.stopCalls, 1);
    expect(c.livePort, 0);
  });

  test('start exception compensates with stop and rethrows', () async {
    final fake = _Fake()..startError = StateError('boom');
    final c = LocalRuntimeController(
      platform: fake,
      healthProbe: (_, _) async => true,
    );
    await expectLater(c.startRuntime(), throwsStateError);
    expect(fake.stopCalls, 1);
  });

  test('superseded start stops even when result not ok', () async {
    final fake = _Fake()..pendingStart = Completer();
    final c = LocalRuntimeController(
      platform: fake,
      healthProbe: (_, _) async => true,
    );
    final start = c.startRuntime();
    await Future<void>.delayed(Duration.zero);
    final stop = c.stopRuntime();
    fake.pendingStart!.complete(
      const LocalRuntimeStartResult(ok: false, errorCode: 'x'),
    );
    final res = await start;
    await stop;
    expect(res.cancelled, isTrue);
    // explicit stop + compensation stop
    expect(fake.stopCalls, 2);
    expect(c.livePort, 0);
  });

  test('failed stop does not poison the next stop', () async {
    final fake = _Fake()..stopFailuresLeft = 1;
    final c = LocalRuntimeController(
      platform: fake,
      healthProbe: (_, _) async => true,
    );
    await expectLater(c.stopRuntime(), throwsStateError);
    await c.stopRuntime(); // must still reach the platform
    expect(fake.stopCalls, 2);
  });

  test('health probe throw compensates with stop', () async {
    final fake = _Fake()
      ..result = const LocalRuntimeStartResult(
        ok: true,
        port: 41234,
        token: 't',
        generation: 1,
      );
    final c = LocalRuntimeController(
      platform: fake,
      healthProbe: (_, _) async => throw StateError('probe boom'),
    );
    await expectLater(c.startRuntime(), throwsStateError);
    expect(fake.stopCalls, 1);
    expect(c.livePort, 0);
  });

  test('parse/getter decisions are Rust-backed', () {
    final s = LocalRuntimeStatus.fromMap({
      'supported': true,
      'downloadedBytes': 50,
      'totalBytes': 100,
    });
    expect(s.downloadFraction, 0.5);
    expect(
      const LocalRuntimeStatus(
        supported: true,
        runtimeState: 'stopped',
      ).downloadFraction,
      isNull,
    );
    expect(LocalRuntimeCapabilities.fromMap({}).availableModels, isEmpty);
  });
}
