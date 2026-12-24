import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'connection_manager.dart';
import 'hermes_sign_in.dart' show NoGatewayRedirects;
import '../../src/rust/api/local_runtime.dart' as rust_lr;

// Rust-only decisions (jalur cepat): native failure or an out-of-range code
// is a loud plan error, never a silent Dart fallback. Tokens/ids stay Dart.
final class _LrPlanError extends StateError {
  _LrPlanError(super.message);
}

bool _lrBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _LrPlanError('local_runtime plan failed: $e');
  }
}

int _lrCode(int Function() call, int max) {
  final int v;
  try {
    v = call();
  } catch (e) {
    throw _LrPlanError('local_runtime plan failed: $e');
  }
  if (v < 0 || v > max) {
    throw _LrPlanError('local_runtime code $v outside 0..$max');
  }
  return v;
}

/// Value passthrough (bytes/counts): no range, wire negatives stay as-is.
int _lrValue(int Function() call) {
  try {
    return call();
  } catch (e) {
    throw _LrPlanError('local_runtime plan failed: $e');
  }
}

int _lrTri(Object? value) => value == null
    ? 0
    : value == true
    ? 1
    : value == false
    ? 2
    : 3;

bool _lrTrue(Object? value) =>
    _lrBool(() => rust_lr.lrDefaultTrue(code: _lrTri(value)));

bool _lrFalse(Object? value) =>
    _lrBool(() => rust_lr.lrDefaultFalse(code: _lrTri(value)));

int _lrNum(Object? raw, int defaultValue) {
  // Malformed (non-num) or non-finite reads as absent and
  // takes the default, instead of a cast/toInt throw.
  final value = raw is num && raw.isFinite ? raw.toInt() : null;
  return _lrValue(
    () => rust_lr.lrNumOrDefault(
      present: value != null,
      value: value ?? 0,
      defaultValue: defaultValue,
    ),
  );
}

/// Build-time opt-in gate. Must match the `ARES_LOCAL_RUNTIME` Gradle
/// environment variable so remote-only, Play, Automotive, and release builds
/// never expose or ship the experimental local runtime.
const bool isLocalRuntimeBuild = bool.fromEnvironment('ARES_LOCAL_RUNTIME');

@immutable
class LocalRuntimeModelSpec {
  const LocalRuntimeModelSpec({
    required this.id,
    required this.displayName,
    required this.filename,
    required this.repository,
    required this.revision,
    required this.expectedBytes,
    required this.expectedSha256,
    required this.license,
    required this.fp16KvBytesAt4096,
    this.capabilityLabel = 'Basic chat only',
    this.description = '',
    this.estimatedMinRuntimeRamBytes = 0,
    this.minimumTotalRamBytes = 2000000000,
    this.ramRequirementLabel = '2 GB+',
    this.recommendedRamLabel = '4 GB recommended',
    this.accelerationDescription =
        'Standard llama.cpp decode; physical-device performance is unverified.',
    this.experimental = true,
    this.supportsTools = false,
    this.maxContextLength = 4096,
    this.decodeBackend = 'llama.cpp',
    this.totalDownloadBytes = 0,
    this.requiredFreeStorageBytes = 0,
    this.recommendedContextLength = 2048,
    this.recommendedThreads = 2,
    this.storageSufficient = true,
    this.memorySufficient = true,
    this.draftFilename,
    this.draftExpectedBytes = 0,
    this.draftExpectedSha256 = '',
  });

  final String id;
  final String displayName;
  final String filename;
  final String repository;
  final String revision;
  final int expectedBytes;
  final String expectedSha256;
  final String license;
  final int fp16KvBytesAt4096;
  final String capabilityLabel;
  final String description;
  final int estimatedMinRuntimeRamBytes;
  final int minimumTotalRamBytes;
  final String ramRequirementLabel;
  final String recommendedRamLabel;
  final String accelerationDescription;
  final bool experimental;
  final bool supportsTools;
  final int maxContextLength;
  final String decodeBackend;
  final int totalDownloadBytes;
  final int requiredFreeStorageBytes;
  final int recommendedContextLength;
  final int recommendedThreads;
  final bool storageSufficient;
  final bool memorySufficient;
  final String? draftFilename;
  final int draftExpectedBytes;
  final String draftExpectedSha256;

  int get effectiveDownloadBytes => _lrValue(
    () => rust_lr.lrEffectiveDownloadBytes(
      total: totalDownloadBytes,
      expected: expectedBytes,
    ),
  );

  factory LocalRuntimeModelSpec.fromMap(Map<Object?, Object?> map) {
    return LocalRuntimeModelSpec(
      id: (map['id'] as String?) ?? 'qwen3-0.6b-q8_0',
      displayName: (map['displayName'] as String?) ?? 'Qwen3 0.6B (Q8_0)',
      filename: (map['filename'] as String?) ?? 'Qwen3-0.6B-Q8_0.gguf',
      repository:
          (map['repository'] as String?) ??
          'https://huggingface.co/Qwen/Qwen3-0.6B-GGUF',
      revision: (map['revision'] as String?) ?? '',
      expectedBytes: _lrNum(map['expectedBytes'], 639446688),
      expectedSha256: (map['expectedSha256'] as String?) ?? '',
      license: (map['license'] as String?) ?? 'Apache-2.0',
      fp16KvBytesAt4096: _lrNum(map['fp16KvBytesAt4096'], 469762048),
      capabilityLabel: (map['capabilityLabel'] as String?) ?? 'Basic chat only',
      description: (map['description'] as String?) ?? '',
      estimatedMinRuntimeRamBytes: _lrNum(
        map['estimatedMinRuntimeRamBytes'],
        0,
      ),
      minimumTotalRamBytes: _lrNum(map['minimumTotalRamBytes'], 2000000000),
      ramRequirementLabel: (map['ramRequirementLabel'] as String?) ?? '2 GB+',
      recommendedRamLabel:
          (map['recommendedRamLabel'] as String?) ?? '4 GB recommended',
      accelerationDescription:
          (map['accelerationDescription'] as String?) ??
          'Standard llama.cpp decode; physical-device performance is unverified.',
      experimental: _lrTrue(map['experimental']),
      supportsTools: _lrFalse(map['supportsTools']),
      maxContextLength: _lrNum(map['maxContextLength'], 4096),
      decodeBackend: (map['decodeBackend'] as String?) ?? 'llama.cpp',
      totalDownloadBytes: _lrNum(map['totalDownloadBytes'], 0),
      requiredFreeStorageBytes: _lrNum(map['requiredFreeStorageBytes'], 0),
      recommendedContextLength: _lrNum(map['recommendedContextLength'], 2048),
      recommendedThreads: _lrNum(map['recommendedThreads'], 2),
      storageSufficient: _lrTrue(map['storageSufficient']),
      memorySufficient: _lrTrue(map['memorySufficient']),
      draftFilename: map['draftFilename'] as String?,
      draftExpectedBytes: _lrNum(map['draftExpectedBytes'], 0),
      draftExpectedSha256: (map['draftExpectedSha256'] as String?) ?? '',
    );
  }
}

@immutable
class LocalRuntimeCapabilities {
  const LocalRuntimeCapabilities({
    required this.supported,
    required this.buildEnabled,
    this.reason,
    this.abi = 'unknown',
    this.apiLevel = 0,
    this.totalRamBytes = 0,
    this.availableRamBytes = 0,
    this.freeStorageBytes = 0,
    this.requiredFreeStorageBytes = 0,
    this.estimatedMinRuntimeRamBytes = 0,
    this.recommendedContextLength = 2048,
    this.recommendedThreads = 2,
    this.storageSufficient = false,
    this.memorySufficient = false,
    this.runtimeForkCommit = '',
    this.runtimeForkShort = '',
    this.runtimeUpstreamBaseCommit = '',
    this.runtimeUpstreamBaseShort = '',
    this.runtimeForkBranch = '',
    this.runtimePublishedUpstream = false,
    this.llamaCppCommit = '',
    this.singlePinnedModelOnly = true,
    this.basicChatTextOnly = true,
    this.desktopHost = false,
    this.model,
    this.models = const <LocalRuntimeModelSpec>[],
  });

  static const unsupported = LocalRuntimeCapabilities(
    supported: false,
    buildEnabled: false,
    reason: 'build_disabled',
  );

  final bool supported;
  final bool buildEnabled;
  final String? reason;
  final String abi;
  final int apiLevel;
  final int totalRamBytes;
  final int availableRamBytes;
  final int freeStorageBytes;
  final int requiredFreeStorageBytes;
  final int estimatedMinRuntimeRamBytes;
  final int recommendedContextLength;
  final int recommendedThreads;
  final bool storageSufficient;
  final bool memorySufficient;
  final String runtimeForkCommit;
  final String runtimeForkShort;
  final String runtimeUpstreamBaseCommit;
  final String runtimeUpstreamBaseShort;
  final String runtimeForkBranch;
  final bool runtimePublishedUpstream;
  final String llamaCppCommit;
  final bool singlePinnedModelOnly;
  final bool basicChatTextOnly;

  /// True only for the desktop host runtime (integrate23 dormant
  /// leaf prerequisite, upstream v5.5.2 field). Default false:
  /// phone runtimes never claim to be a desktop host.
  final bool desktopHost;
  final LocalRuntimeModelSpec? model;
  final List<LocalRuntimeModelSpec> models;

  List<LocalRuntimeModelSpec> get availableModels {
    final selected = model;
    final code = _lrCode(
      () => rust_lr.lrAvailableModelsCode(
        count: models.length,
        hasModel: selected != null,
      ),
      2,
    );
    if (code == 1) return models;
    return code == 0 ? const [] : [selected!];
  }

  factory LocalRuntimeCapabilities.fromMap(Map<Object?, Object?> map) {
    final modelRaw = map['model'];
    final modelsRaw = map['models'];
    return LocalRuntimeCapabilities(
      supported: _lrFalse(map['supported']),
      buildEnabled: _lrFalse(map['buildEnabled']),
      reason: map['reason'] as String?,
      abi: (map['abi'] as String?) ?? 'unknown',
      apiLevel: _lrNum(map['apiLevel'], 0),
      totalRamBytes: _lrNum(map['totalRamBytes'], 0),
      availableRamBytes: _lrNum(map['availableRamBytes'], 0),
      freeStorageBytes: _lrNum(map['freeStorageBytes'], 0),
      requiredFreeStorageBytes: _lrNum(map['requiredFreeStorageBytes'], 0),
      estimatedMinRuntimeRamBytes: _lrNum(
        map['estimatedMinRuntimeRamBytes'],
        0,
      ),
      recommendedContextLength: _lrNum(map['recommendedContextLength'], 2048),
      recommendedThreads: _lrNum(map['recommendedThreads'], 2),
      storageSufficient: _lrFalse(map['storageSufficient']),
      memorySufficient: _lrFalse(map['memorySufficient']),
      runtimeForkCommit: (map['runtimeForkCommit'] as String?) ?? '',
      runtimeForkShort: (map['runtimeForkShort'] as String?) ?? '',
      runtimeUpstreamBaseCommit:
          (map['runtimeUpstreamBaseCommit'] as String?) ?? '',
      runtimeUpstreamBaseShort:
          (map['runtimeUpstreamBaseShort'] as String?) ?? '',
      runtimeForkBranch: (map['runtimeForkBranch'] as String?) ?? '',
      runtimePublishedUpstream: _lrFalse(map['runtimePublishedUpstream']),
      llamaCppCommit: (map['llamaCppCommit'] as String?) ?? '',
      singlePinnedModelOnly: _lrTrue(map['singlePinnedModelOnly']),
      basicChatTextOnly: _lrTrue(map['basicChatTextOnly']),
      desktopHost: _lrFalse(map['desktopHost']),
      model:
          _lrCode(
                    () => rust_lr.lrModelShapeCode(
                      isMap: modelRaw is Map<Object?, Object?>,
                      isList: modelsRaw is List,
                    ),
                    3,
                  ) &
                  1 !=
              0
          ? LocalRuntimeModelSpec.fromMap(modelRaw as Map<Object?, Object?>)
          : null,
      models: modelsRaw is List
          ? modelsRaw
                .whereType<Map<Object?, Object?>>()
                .map(LocalRuntimeModelSpec.fromMap)
                .toList(growable: false)
          : const [],
    );
  }
}

/// Non-secret status & download progress snapshot.
/// Never carries session tokens or credentials.
@immutable
class LocalRuntimeStatus {
  const LocalRuntimeStatus({
    required this.supported,
    required this.runtimeState,
    this.running = false,
    this.port = 0,
    this.nCtx = 0,
    this.runtimeErrorCode,
    this.runtimeErrorMessage,
    this.modelId = 'qwen3-0.6b-q8_0',
    this.modelInstalled = false,
    this.localModelLoaded = false,
    this.downloadState = 'idle',
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.downloadErrorCode,
    this.downloadErrorMessage,
    this.generation = 0,
  });

  static const initial = LocalRuntimeStatus(
    supported: false,
    runtimeState: 'stopped',
  );

  final bool supported;
  final String
  runtimeState; // stopped | starting | running | stopping | error | unsupported
  final bool running;
  final int port;
  final int nCtx;
  final String? runtimeErrorCode;
  final String? runtimeErrorMessage;
  final String modelId;
  final bool modelInstalled;
  final bool localModelLoaded;
  final String
  downloadState; // idle | downloading | verifying | paused | ready | error
  final int downloadedBytes;
  final int totalBytes;
  final String? downloadErrorCode;
  final String? downloadErrorMessage;
  final int generation;

  bool get isDownloading => _lrBool(
    () => rust_lr.lrIsDownloading(
      downloading: downloadState == 'downloading',
      verifying: downloadState == 'verifying',
    ),
  );
  bool get isPaused =>
      _lrBool(() => rust_lr.lrIsPaused(paused: downloadState == 'paused'));
  bool get isStarting =>
      _lrBool(() => rust_lr.lrIsStarting(starting: runtimeState == 'starting'));
  bool get isStopping =>
      _lrBool(() => rust_lr.lrIsStopping(stopping: runtimeState == 'stopping'));

  double? get downloadFraction {
    final double fraction;
    try {
      fraction = rust_lr.lrDownloadFraction(
        downloaded: downloadedBytes,
        total: totalBytes,
      );
    } catch (e) {
      throw _LrPlanError('local_runtime plan failed: $e');
    }
    if (fraction == -1) return null;
    if (!fraction.isFinite || fraction < 0 || fraction > 1) {
      throw _LrPlanError('local_runtime fraction $fraction outside -1/0..1');
    }
    return fraction;
  }

  factory LocalRuntimeStatus.fromMap(Map<Object?, Object?> map) {
    return LocalRuntimeStatus(
      supported: _lrFalse(map['supported']),
      runtimeState: (map['runtimeState'] as String?) ?? 'stopped',
      running: _lrFalse(map['running']),
      port: _lrNum(map['port'], 0),
      nCtx: _lrNum(map['nCtx'], 0),
      runtimeErrorCode: map['runtimeErrorCode'] as String?,
      runtimeErrorMessage: map['runtimeErrorMessage'] as String?,
      modelId: (map['modelId'] as String?) ?? 'qwen3-0.6b-q8_0',
      modelInstalled: _lrFalse(map['modelInstalled']),
      localModelLoaded: _lrFalse(map['localModelLoaded']),
      downloadState: (map['downloadState'] as String?) ?? 'idle',
      downloadedBytes: _lrNum(map['downloadedBytes'], 0),
      totalBytes: _lrNum(map['totalBytes'], 0),
      downloadErrorCode: map['downloadErrorCode'] as String?,
      downloadErrorMessage: map['downloadErrorMessage'] as String?,
      generation: _lrNum(map['generation'], 0),
    );
  }
}

/// Direct MethodChannel reply from starting the worker.
/// [token] is secret material: pass only to [ConnectionManager] secure storage,
/// never to EventChannel, logs, or SharedPreferences.
@immutable
class LocalRuntimeStartResult {
  const LocalRuntimeStartResult({
    required this.ok,
    this.cancelled = false,
    this.port = 0,
    this.token,
    this.modelId,
    this.nCtx = 0,
    this.generation = 0,
    this.errorCode,
    this.errorMessage,
  });

  final bool ok;
  final bool cancelled;
  final int port;
  final String? token;
  final String? modelId;
  final int nCtx;
  final int generation;
  final String? errorCode;
  final String? errorMessage;

  factory LocalRuntimeStartResult.fromMap(Map<Object?, Object?> map) {
    return LocalRuntimeStartResult(
      ok: _lrFalse(map['ok']),
      cancelled: _lrFalse(map['cancelled']),
      port: _lrNum(map['port'], 0),
      token: map['token'] as String?,
      modelId: map['modelId'] as String?,
      nCtx: _lrNum(map['nCtx'], 0),
      generation: _lrNum(map['generation'], 0),
      errorCode: map['errorCode'] as String?,
      errorMessage: map['error'] as String?,
    );
  }
}

abstract interface class LocalRuntimePlatform {
  Future<LocalRuntimeCapabilities> getCapabilities();
  Future<LocalRuntimeStatus> getStatus();
  Stream<LocalRuntimeStatus> statusStream();
  Future<Map<String, Object?>> selectModel({String? modelId});
  Future<Map<String, Object?>> startDownload({String? modelId});
  Future<LocalRuntimeStatus> pauseDownload();
  Future<LocalRuntimeStatus> cancelDownload();
  Future<bool> deleteModel({String? modelId});
  Future<LocalRuntimeStartResult> startRuntime({String? modelId});
  Future<void> stopRuntime();
}

abstract interface class LocalRuntimeModelControlPlatform {
  Future<Map<String, Object?>> loadLocalModel();
}

class MethodChannelLocalRuntimePlatform
    implements LocalRuntimePlatform, LocalRuntimeModelControlPlatform {
  MethodChannelLocalRuntimePlatform({
    this.buildEnabled = isLocalRuntimeBuild,
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.hermesagent.ares/local_runtime'),
       _eventChannel =
           eventChannel ??
           const EventChannel('com.hermesagent.ares/local_runtime_events');

  final bool buildEnabled;
  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  @override
  Future<LocalRuntimeCapabilities> getCapabilities() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return LocalRuntimeCapabilities.unsupported;
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'getCapabilities',
      );
      if (_lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))) {
        return LocalRuntimeCapabilities.unsupported;
      }
      return LocalRuntimeCapabilities.fromMap({
        ...raw!,
        ...await _runtimeProfileFlags(),
      });
    } on MissingPluginException {
      return LocalRuntimeCapabilities.unsupported;
    } on PlatformException {
      return LocalRuntimeCapabilities.unsupported;
    }
  }

  /// The full runtime's profile flags (`runtimeCapabilities`) are the
  /// authority for what the embedded Hermes can do; an older native side
  /// without that method keeps its `getCapabilities` answer.
  Future<Map<Object?, Object?>> _runtimeProfileFlags() async {
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'runtimeCapabilities',
      );
      final textOnly = raw?['basicChatTextOnly'];
      final code = _lrCode(
        () => rust_lr.lrProfileOverrideCode(
          isBool: textOnly is bool,
          value: textOnly == true,
        ),
        2,
      );
      return code == 0 ? const {} : {'basicChatTextOnly': code == 2};
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  @override
  Future<LocalRuntimeStatus> getStatus() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return LocalRuntimeStatus.initial;
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'getStatus',
      );
      if (_lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))) {
        return LocalRuntimeStatus.initial;
      }
      return LocalRuntimeStatus.fromMap(raw!);
    } on MissingPluginException {
      return LocalRuntimeStatus.initial;
    } on PlatformException {
      return LocalRuntimeStatus.initial;
    }
  }

  @override
  Stream<LocalRuntimeStatus> statusStream() {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const Stream<LocalRuntimeStatus>.empty();
    }
    return _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map<Object?, Object?>)
        .map(
          (event) => LocalRuntimeStatus.fromMap(event as Map<Object?, Object?>),
        );
  }

  @override
  Future<Map<String, Object?>> selectModel({String? modelId}) async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const {'ok': false, 'errorCode': 'build_disabled'};
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'selectModel',
      {'modelId': modelId},
    );
    return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
        ? const {'ok': false, 'errorCode': 'no_reply'}
        : raw!.map((k, v) => MapEntry(k.toString(), v));
  }

  @override
  Future<Map<String, Object?>> startDownload({String? modelId}) async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const {'ok': false, 'errorCode': 'build_disabled'};
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'startDownload',
      {'modelId': modelId},
    );
    return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
        ? const {'ok': false, 'errorCode': 'no_reply'}
        : raw!.map((k, v) => MapEntry(k.toString(), v));
  }

  @override
  Future<LocalRuntimeStatus> pauseDownload() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return LocalRuntimeStatus.initial;
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'pauseDownload',
    );
    return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
        ? LocalRuntimeStatus.initial
        : LocalRuntimeStatus.fromMap(raw!);
  }

  @override
  Future<LocalRuntimeStatus> cancelDownload() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return LocalRuntimeStatus.initial;
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'cancelDownload',
    );
    return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
        ? LocalRuntimeStatus.initial
        : LocalRuntimeStatus.fromMap(raw!);
  }

  @override
  Future<bool> deleteModel({String? modelId}) async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return false;
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'deleteModel',
      {'modelId': modelId},
    );
    return _lrBool(() => rust_lr.lrOkReply(okCode: _lrTri(raw?['ok'])));
  }

  @override
  Future<LocalRuntimeStartResult> startRuntime({String? modelId}) async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const LocalRuntimeStartResult(
        ok: false,
        errorCode: 'build_disabled',
        errorMessage: 'On-device local Hermes is not enabled in this build.',
      );
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'startRuntime',
      {'modelId': modelId},
    );
    if (_lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))) {
      return const LocalRuntimeStartResult(
        ok: false,
        errorCode: 'no_reply',
        errorMessage: 'No response from local runtime service.',
      );
    }
    return LocalRuntimeStartResult.fromMap(raw!);
  }

  @override
  Future<Map<String, Object?>> loadLocalModel() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const {'ok': false, 'errorCode': 'build_disabled'};
    }
    final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'loadLocalModel',
    );
    return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
        ? const {'ok': false, 'errorCode': 'no_reply'}
        : raw!.map((k, v) => MapEntry(k.toString(), v));
  }

  @override
  Future<void> stopRuntime() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return;
    }
    await _methodChannel.invokeMethod<Map<Object?, Object?>>('stopRuntime');
  }
}

/// Reply from `setBackgroundEnabled` on the local runtime MethodChannel.
///
/// Carries no secrets. [errorCode] `unavailable` means this build's native
/// side does not implement background operation yet.
@immutable
class LocalRuntimeBackgroundResult {
  const LocalRuntimeBackgroundResult({
    required this.ok,
    this.enabled = false,
    this.errorCode,
    this.errorMessage,
  });

  static const unavailable = LocalRuntimeBackgroundResult(
    ok: false,
    errorCode: 'unavailable',
  );

  final bool ok;

  /// Whether native background operation is on after the call.
  final bool enabled;
  final String? errorCode;
  final String? errorMessage;

  factory LocalRuntimeBackgroundResult.fromMap(Map<Object?, Object?> map) =>
      LocalRuntimeBackgroundResult(
        ok: _lrFalse(map['ok']),
        // The Android bridge answers with its status map (`backgroundEnabled`)
        // plus `enabled`; accept either spelling.
        enabled: _lrBool(
          () => rust_lr.lrEnabledFallback(
            enabled: _lrTri(map['enabled']),
            background: _lrTri(map['backgroundEnabled']),
          ),
        ),
        errorCode: map['errorCode'] as String?,
        errorMessage: map['error'] as String?,
      );
}

/// Background-operation and runtime-capability bridge for the full on-device
/// Hermes profile. Kept separate from [LocalRuntimePlatform] so existing
/// platform implementations stay source compatible.
///
/// MethodChannel `com.hermesagent.ares/local_runtime`:
/// - `setBackgroundEnabled` `{enabled: bool}` →
///   `{ok: bool, enabled: bool, errorCode?: String, error?: String}`.
///   Enabling keeps cloud-model turns alive with a persistent notification;
///   the on-device model stays foreground-only regardless.
/// - `runtimeCapabilities` → `Map` (see docs/ng-mobile-full-ui.md), e.g.
///   `{profile: 'full', backgroundSupported: true, backgroundEnabled: false,
///   localModelForegroundOnly: true}`.
abstract interface class LocalRuntimeBackgroundPlatform {
  Future<LocalRuntimeBackgroundResult> setBackgroundEnabled(bool enabled);
  Future<Map<String, Object?>> runtimeCapabilities();
}

class MethodChannelLocalRuntimeBackground
    implements LocalRuntimeBackgroundPlatform {
  MethodChannelLocalRuntimeBackground({
    this.buildEnabled = isLocalRuntimeBuild,
    MethodChannel? methodChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.hermesagent.ares/local_runtime');

  final bool buildEnabled;
  final MethodChannel _methodChannel;

  @override
  Future<LocalRuntimeBackgroundResult> setBackgroundEnabled(
    bool enabled,
  ) async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return LocalRuntimeBackgroundResult.unavailable;
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'setBackgroundEnabled',
        {'enabled': enabled},
      );
      if (_lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))) {
        return LocalRuntimeBackgroundResult.unavailable;
      }
      return LocalRuntimeBackgroundResult.fromMap(raw!);
    } on MissingPluginException {
      return LocalRuntimeBackgroundResult.unavailable;
    } on PlatformException catch (e) {
      return LocalRuntimeBackgroundResult(
        ok: false,
        errorCode: e.code,
        errorMessage: e.message,
      );
    }
  }

  @override
  Future<Map<String, Object?>> runtimeCapabilities() async {
    if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
      return const {};
    }
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'runtimeCapabilities',
      );
      return _lrBool(() => rust_lr.lrRawMissing(rawPresent: raw != null))
          ? const {}
          : raw!.map((k, v) => MapEntry(k.toString(), v));
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }
}

typedef LocalHealthProbe = Future<bool> Function(int port, String sessionToken);

/// `setBackgroundWork {workId, active, label?}` on the local runtime channel.
Future<bool> methodChannelSetBackgroundWork(
  String workId, {
  required bool active,
  String? label,
  bool buildEnabled = isLocalRuntimeBuild,
  MethodChannel channel = const MethodChannel(
    'com.hermesagent.ares/local_runtime',
  ),
}) async {
  if (_lrBool(() => rust_lr.lrBuildDisabled(buildEnabled: buildEnabled))) {
    return false;
  }
  try {
    final raw = await channel.invokeMethod<Map<Object?, Object?>>(
      'setBackgroundWork',
      {'workId': workId, 'active': active, 'label': ?label},
    );
    return _lrBool(() => rust_lr.lrOkReply(okCode: _lrTri(raw?['ok'])));
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<bool> defaultLocalHealthProbe(int port, String sessionToken) async {
  if (!_lrBool(
    () => rust_lr.lrHealthPrecheck(
      port: port,
      tokenNonempty: sessionToken.isNotEmpty,
    ),
  )) {
    return false;
  }
  // Session token is a credential: never follow a redirect hop with it,
  // even to another loopback port.
  final client = NoGatewayRedirects(http.Client());
  try {
    final res = await client
        .get(
          Uri.parse('http://127.0.0.1:$port/api/local-runtime/ready'),
          headers: {'X-Hermes-Session-Token': sessionToken},
        )
        .timeout(const Duration(seconds: 3));
    final decoded = res.statusCode == 200 ? jsonDecode(res.body) : null;
    return _lrBool(
      () => rust_lr.lrHealthReady(
        statusCode: res.statusCode,
        isMap: decoded is Map,
        statusOk: decoded is Map && decoded['status'] == 'ok',
        runtimeCode: _lrTri(decoded is Map ? decoded['runtime_ready'] : null),
        modelCode: _lrTri(decoded is Map ? decoded['model_ready'] : null),
      ),
    );
  } on _LrPlanError {
    rethrow;
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

/// Shared application-level controller for the experimental on-device Hermes
/// runtime. Enforces:
/// - Explicit user consent (refresh/open NEVER initiates a download).
/// - Single-flight start with generation fencing and late-start compensation.
/// - Real health + model-readiness verification before binding/reconnecting.
/// - Secrets kept strictly out of status broadcasts and plaintext preferences.
class LocalRuntimeController extends ChangeNotifier {
  LocalRuntimeController({
    LocalRuntimePlatform? platform,
    LocalHealthProbe? healthProbe,
  }) : _platform = platform ?? MethodChannelLocalRuntimePlatform(),
       _healthProbe = healthProbe ?? defaultLocalHealthProbe;

  static LocalRuntimeController instance = LocalRuntimeController();

  final LocalRuntimePlatform _platform;
  final LocalHealthProbe _healthProbe;

  StreamSubscription<LocalRuntimeStatus>? _statusSub;
  LocalRuntimeCapabilities _capabilities = LocalRuntimeCapabilities.unsupported;
  LocalRuntimeStatus _status = LocalRuntimeStatus.initial;
  bool _initialized = false;
  int _operationGeneration = 0;
  Future<LocalRuntimeStartResult>? _startInFlight;
  int _startGeneration = 0;
  int _nativeGeneration = 0;
  Future<void>? _stopInFlight;

  // Native stop is unconditional and queued on its control executor. Drain it
  // before allowing a newer start; never fire-and-forget stale cleanup.
  Future<void> _stopNative() {
    final previous = _stopInFlight;
    final next = () async {
      // A failed earlier stop must not poison the chain: this stop still runs.
      if (previous != null) {
        try {
          await previous;
        } catch (_) {}
      }
      await _platform.stopRuntime();
    }();
    _stopInFlight = next;
    return next.whenComplete(() {
      if (identical(_stopInFlight, next)) _stopInFlight = null;
    });
  }

  // In-memory live endpoint metadata for the currently running worker only.
  int _livePort = 0;
  String? _liveToken;

  LocalRuntimeCapabilities get capabilities => _capabilities;
  LocalRuntimeStatus get status => _status;
  bool get initialized => _initialized;
  bool get isSupported => _capabilities.supported;
  bool get isModelInstalled => _status.modelInstalled;
  bool get isRunning => _lrBool(
    () => rust_lr.lrIsRunning(running: _status.running, livePort: _livePort),
  );
  int get livePort => _livePort;
  int get operationGeneration => _operationGeneration;

  bool matchesLiveEndpoint(SavedConnection connection) {
    final token = _liveToken;
    if (!_lrBool(
      () => rust_lr.lrMatchesGate(
        isLocal: connection.isLocalDevice,
        running: isRunning,
        tokenNonempty: token != null && token.isNotEmpty,
      ),
    )) {
      return false;
    }
    return _lrBool(
      () => rust_lr.lrMatchesEqual(
        portEqual: connection.port == _livePort,
        tokenEqual: connection.deploymentToken == token,
      ),
    );
  }

  /// Re-reads the native worker and returns the same stable local account bound
  /// to its current live endpoint. Never starts/stops the worker or changes
  /// account identity. The token remains only in the in-memory connection.
  Future<SavedConnection?> refreshLiveConnection(
    SavedConnection connection,
  ) async {
    final entry = _lrCode(
      () => rust_lr.lrLiveEntryCode(
        isLocal: connection.isLocalDevice,
        initialized: _initialized,
      ),
      2,
    );
    if (entry == 0) return null;
    if (entry == 1) {
      await refresh();
    } else {
      _onStatusEvent(await _platform.getStatus());
    }
    final token = _liveToken;
    if (!_lrBool(
      () => rust_lr.lrLiveReady(
        running: isRunning,
        tokenNonempty: token != null && token.isNotEmpty,
      ),
    )) {
      return null;
    }
    return connection.copyWith(port: _livePort, deploymentToken: token);
  }

  /// Foreground/Retry check for the bound on-device account. Re-reads the
  /// native runtime state (Android may have stopped or frozen the worker while
  /// Ares was in the background) and, only when it still claims this exact
  /// endpoint, probes private-loopback readiness with the account's own
  /// credential. Never starts, stops or downloads anything.
  Future<bool> verifyLiveEndpoint(SavedConnection connection) async {
    final token = connection.deploymentToken;
    final entry = _lrCode(
      () => rust_lr.lrVerifyEntryCode(
        isLocal: connection.isLocalDevice,
        tokenNonempty: token != null && token.isNotEmpty,
        initialized: _initialized,
      ),
      2,
    );
    if (entry == 0) return false;
    if (entry == 1) {
      await refresh();
    } else {
      _onStatusEvent(await _platform.getStatus());
    }
    if (!matchesLiveEndpoint(connection)) return false;
    final generation = _operationGeneration;
    final healthy = await _healthProbe(connection.port, token!);
    return _lrBool(
      () => rust_lr.lrVerifyFinal(
        healthy: healthy,
        generationEqual: generation == _operationGeneration,
        matches: matchesLiveEndpoint(connection),
      ),
    );
  }

  /// Queries device capabilities and current disk/runtime state ONLY.
  /// Never initiates a download or starts inference.
  Future<void> refresh() async {
    _capabilities = await _platform.getCapabilities();
    if (_capabilities.supported) {
      _onStatusEvent(await _platform.getStatus());
      if (_lrCode(
            () => rust_lr.lrRefreshBranch(
              supported: _capabilities.supported,
              statusRunning: _status.running,
            ),
            2,
          ) ==
          1) {
        _livePort = 0;
        _liveToken = null;
      }
      _statusSub ??= _platform.statusStream().listen(
        (next) {
          try {
            _onStatusEvent(next);
          } on _LrPlanError {
            // Managed fail-loud: drop the live endpoint, surface via status.
            _livePort = 0;
            _liveToken = null;
            _status = LocalRuntimeStatus.initial;
            notifyListeners();
            rethrow;
          }
        },
        onError: (Object e) {
          _livePort = 0;
          _liveToken = null;
          notifyListeners();
          if (e is _LrPlanError) throw e;
        },
      );
    } else {
      _status = LocalRuntimeStatus.initial;
      _livePort = 0;
      _liveToken = null;
    }
    _initialized = true;
    notifyListeners();
  }

  void _onStatusEvent(LocalRuntimeStatus next) {
    final eventCode = _lrCode(
      () => rust_lr.lrStatusEventCode(
        nextGeneration: next.generation,
        nativeGeneration: _nativeGeneration,
        nextRunning: next.running,
      ),
      2,
    );
    if (eventCode == 0) return;
    _nativeGeneration = next.generation;
    _status = next;
    if (eventCode == 1) {
      _livePort = 0;
      _liveToken = null;
    }
    notifyListeners();
  }

  Future<Map<String, Object?>> selectModel(String modelId) async {
    if (_lrBool(
      () => rust_lr.lrSelectBlocked(
        hasStart: _startInFlight != null,
        running: _status.running,
        downloading: _status.isDownloading,
      ),
    )) {
      return const {
        'ok': false,
        'errorCode': 'model_switch_blocked',
        'error': 'Stop Local Hermes before changing models.',
      };
    }
    final result = await _platform.selectModel(modelId: modelId);
    if (_lrBool(() => rust_lr.lrOkReply(okCode: _lrTri(result['ok'])))) {
      await refresh();
    } else {
      notifyListeners();
    }
    return result;
  }

  Future<Map<String, Object?>> startDownload() async {
    if (_lrBool(
      () => rust_lr.lrUnsupported(supported: _capabilities.supported),
    )) {
      await refresh();
      if (_lrBool(
        () => rust_lr.lrUnsupported(supported: _capabilities.supported),
      )) {
        return const {'ok': false, 'errorCode': 'unsupported'};
      }
    }
    final res = await _platform.startDownload(modelId: _capabilities.model?.id);
    _onStatusEvent(await _platform.getStatus());
    notifyListeners();
    return res;
  }

  Future<void> pauseDownload() async {
    _onStatusEvent(await _platform.pauseDownload());
    notifyListeners();
  }

  Future<void> cancelDownload() async {
    _onStatusEvent(await _platform.cancelDownload());
    notifyListeners();
  }

  Future<bool> deleteModel() async {
    _operationGeneration++;
    _livePort = 0;
    _liveToken = null;
    // Never delete the model under a running worker.
    await _stopNative();
    final ok = await _platform.deleteModel(modelId: _capabilities.model?.id);
    _onStatusEvent(await _platform.getStatus());
    notifyListeners();
    return ok;
  }

  /// Single-flight start with generation fencing.
  /// If [stopRuntime] is called while a start is in flight, the late start
  /// compensates by stopping the worker and never exposes the stale endpoint.
  Future<LocalRuntimeStartResult> startRuntime() async {
    final existing = _startInFlight;
    if (existing != null) {
      if (_lrBool(
        () => rust_lr.lrExistingCurrent(
          hasExisting: true,
          generationEqual: _startGeneration == _operationGeneration,
        ),
      )) {
        return existing;
      }
      final waitingGeneration = _operationGeneration;
      try {
        await existing;
      } catch (_) {
        // Superseded start failed; fall through to the generation fence.
        if (_operationGeneration == waitingGeneration) rethrow;
      }
      if (_lrBool(
        () => rust_lr.lrGenerationMismatch(
          snapshot: waitingGeneration,
          current: _operationGeneration,
        ),
      )) {
        return const LocalRuntimeStartResult(ok: false, cancelled: true);
      }
      return startRuntime();
    }
    final pendingStop = _stopInFlight;
    if (pendingStop != null) {
      final waitingGeneration = _operationGeneration;
      try {
        await pendingStop;
      } catch (_) {
        if (_operationGeneration == waitingGeneration) rethrow;
      }
      if (_lrBool(
        () => rust_lr.lrGenerationMismatch(
          snapshot: waitingGeneration,
          current: _operationGeneration,
        ),
      )) {
        return const LocalRuntimeStartResult(ok: false, cancelled: true);
      }
      return startRuntime();
    }

    if (_lrBool(() => rust_lr.lrNeedsInit(initialized: _initialized))) {
      final waitingGeneration = _operationGeneration;
      await refresh();
      if (_lrBool(
        () => rust_lr.lrGenerationMismatch(
          snapshot: waitingGeneration,
          current: _operationGeneration,
        ),
      )) {
        return const LocalRuntimeStartResult(ok: false, cancelled: true);
      }
      return startRuntime();
    }
    if (_lrBool(
      () => rust_lr.lrUnsupported(supported: _capabilities.supported),
    )) {
      return const LocalRuntimeStartResult(
        ok: false,
        errorCode: 'unsupported',
        errorMessage: 'On-device local Hermes is not supported on this device.',
      );
    }

    final myGen = ++_operationGeneration;
    _startGeneration = myGen;
    final future = _performStart(myGen);
    _startInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_startInFlight, future)) {
        _startInFlight = null;
      }
    }
  }

  Future<LocalRuntimeStartResult> _performStart(int myGen) async {
    // Plain generation check for compensation paths: a plan throw must never
    // skip stopping a worker this start may have brought up.
    bool superseded() => myGen != _operationGeneration;
    LocalRuntimeStartResult cancelled(String message) =>
        LocalRuntimeStartResult(
          ok: false,
          cancelled: true,
          generation: myGen,
          errorCode: 'cancelled',
          errorMessage: message,
        );
    final LocalRuntimeStartResult result;
    try {
      result = await _platform.startRuntime(modelId: _capabilities.model?.id);
    } catch (_) {
      // Native side may have started the worker before failing: compensate
      // best-effort so a stop failure never masks the original error.
      try {
        await _stopNative();
      } catch (_) {}
      rethrow;
    }
    try {
      if (_lrBool(
        () => rust_lr.lrGenerationMismatch(
          snapshot: myGen,
          current: _operationGeneration,
        ),
      )) {
        // Stop even when !ok: a partial native start can leave a worker.
        await _stopNative();
        _livePort = 0;
        _liveToken = null;
        return cancelled('Local Hermes start was superseded.');
      }
      if (_lrBool(
        () => rust_lr.lrPerformInvalid(
          ok: result.ok,
          port: result.port,
          tokenNonempty: result.token != null && result.token!.isNotEmpty,
        ),
      )) {
        // Unconditional stop: !ok does not prove no worker was spawned.
        _livePort = 0;
        _liveToken = null;
        await _stopNative();
        _onStatusEvent(await _platform.getStatus());
        notifyListeners();
        // Never pass an invalid ok:true reply through to callers.
        return LocalRuntimeStartResult(
          ok: false,
          generation: myGen,
          errorCode: result.errorCode ?? 'invalid_start_reply',
          errorMessage:
              result.errorMessage ?? 'Local Hermes start reply was invalid.',
        );
      }
      if (_lrBool(
        () => rust_lr.lrNativeAdvance(
          resultGeneration: result.generation,
          nativeGeneration: _nativeGeneration,
        ),
      )) {
        _nativeGeneration = result.generation;
      }
      final healthy = await _healthProbe(result.port, result.token!);
      if (superseded()) {
        await _stopNative();
        _livePort = 0;
        _liveToken = null;
        return cancelled('Local Hermes start was cancelled before readiness.');
      }
      if (!healthy) {
        await _stopNative();
        _livePort = 0;
        _liveToken = null;
        _onStatusEvent(await _platform.getStatus());
        notifyListeners();
        return LocalRuntimeStartResult(
          ok: false,
          generation: myGen,
          errorCode: 'health_check_failed',
          errorMessage:
              'Local Hermes started but failed its runtime readiness health check.',
        );
      }
      _livePort = result.port;
      _liveToken = result.token;
      _onStatusEvent(await _platform.getStatus());
      if (superseded()) {
        await _stopNative();
        _livePort = 0;
        _liveToken = null;
        return cancelled('Local Hermes start was superseded.');
      }
    } catch (_) {
      // Plan/health/status failure after a native start: never orphan worker.
      // Best-effort stop so its failure never masks the original error.
      _livePort = 0;
      _liveToken = null;
      try {
        await _stopNative();
      } catch (_) {}
      rethrow;
    }
    notifyListeners();
    return LocalRuntimeStartResult(
      ok: true,
      port: result.port,
      token: result.token,
      modelId: result.modelId,
      nCtx: result.nCtx,
      generation: myGen,
    );
  }

  Future<void> stopRuntime() async {
    _operationGeneration++;
    _livePort = 0;
    _liveToken = null;
    await _stopNative();
    _onStatusEvent(await _platform.getStatus());
    notifyListeners();
  }

  Future<Map<String, Object?>> loadLocalModel() async {
    final platform = _platform;
    if (platform is! LocalRuntimeModelControlPlatform) {
      final result = await startRuntime();
      return {'ok': result.ok, 'error': result.errorMessage};
    }
    final result = await (platform as LocalRuntimeModelControlPlatform)
        .loadLocalModel();
    _onStatusEvent(await _platform.getStatus());
    notifyListeners();
    return result;
  }

  /// Ensures the local backend is genuinely running & ready, then saves
  /// or updates the single stable local-device account in [connManager].
  /// Returns null if cancelled/superseded by a newer operation.
  Future<SavedConnection?> ensureRunningAndBind(
    ConnectionManager connManager, {
    String label = 'This device (Local Hermes)',
    bool Function()? isCurrent,
  }) async {
    if (_lrBool(() => rust_lr.lrNeedsInit(initialized: _initialized))) {
      await refresh();
    }
    if (isCurrent != null && !isCurrent()) return null;
    final genBefore = _operationGeneration;
    var bindingGeneration = genBefore;
    var port = _livePort;
    var token = _liveToken;
    if (!(_lrBool(
          () => rust_lr.lrEnsureProbeNeeded(
            running: isRunning,
            tokenPresent: token != null,
          ),
        ) &&
        await _healthProbe(port, token!))) {
      if (_lrBool(
            () => rust_lr.lrGenerationMismatch(
              snapshot: genBefore,
              current: _operationGeneration,
            ),
          ) ||
          (isCurrent != null && !isCurrent())) {
        return null;
      }
      final startRes = await startRuntime();
      if (startRes.cancelled) return null;
      if (_lrBool(
        () => rust_lr.lrEnsureInvalid(
          ok: startRes.ok,
          tokenPresent: startRes.token != null,
          port: startRes.port,
        ),
      )) {
        throw StateError(
          startRes.errorMessage ??
              'Could not start Local Hermes on this device.',
        );
      }
      bindingGeneration = startRes.generation;
      port = startRes.port;
      token = startRes.token;
    }
    // Plain ownership: evaluated inside the save catch, where a plan throw
    // would mask the real save error. Mirrors lrGenerationMismatch+lrOwnsPartial.
    bool ownsBinding() =>
        bindingGeneration == _operationGeneration &&
        (isCurrent == null || isCurrent()) &&
        _operationGeneration == bindingGeneration &&
        _status.running &&
        _livePort > 0 &&
        _livePort == port &&
        _liveToken == token;
    if (!ownsBinding()) return null;
    try {
      final saved = await connManager.saveLocalDeviceConnection(
        port: port,
        sessionToken: token!,
        label: label,
        isCurrent: ownsBinding,
      );
      return ownsBinding() ? saved : null;
    } catch (_) {
      if (!ownsBinding()) return null;
      rethrow;
    }
  }

  @override
  void dispose() {
    unawaited(_statusSub?.cancel());
    _statusSub = null;
    super.dispose();
  }
}
