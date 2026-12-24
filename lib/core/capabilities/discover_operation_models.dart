import 'package:flutter/foundation.dart';

enum DiscoverOperationStage {
  preparing,
  awaitingConfirmation,
  installing,
  updating,
  verifying,
  ready,
  needsSetup,
  restartRequired,
  outcomeUnknown,
  failed,
}

/// Display-safe action receipt. Never contains configuration values or secrets.
@immutable
class DiscoverOperation {
  const DiscoverOperation({
    required this.keyId,
    required this.itemName,
    required this.verb,
    required this.stage,
    required this.updatedAtMs,
    this.source = '',
    this.version = '',
    this.ref = '',
    this.error,
    this.missingEnv = const [],
    this.missingDependencies = const [],
    this.enabled = false,
    this.installedVersion = '',
    this.installedRef = '',
  });

  /// Fail-closed, capped decode of a gateway-supplied receipt: wrong
  /// types degrade to empty/default (never stringified, never throw),
  /// strings and lists are length-capped so a hostile or buggy gateway
  /// cannot park unbounded text in the UI, an unknown stage is
  /// [DiscoverOperationStage.outcomeUnknown] (blocks mutation), and an
  /// unknown (or missing/non-string) verb decodes to '' -- neutral,
  /// never a real action such as 'install' -- so no consumer can
  /// honour it as one. Only install/update/uninstall survive.
  factory DiscoverOperation.fromJson(Map<String, dynamic> value) {
    String str(String key, int cap) {
      final v = value[key];
      if (v is! String) return '';
      return v.length <= cap ? v : v.substring(0, cap);
    }

    List<String> strList(String key) {
      final v = value[key];
      if (v is! List) return const [];
      return List.unmodifiable(
        v
            .whereType<String>()
            .take(64)
            .map((e) => e.length <= 256 ? e : e.substring(0, 256)),
      );
    }

    final rawVerb = str('verb', 32);
    final rawUpdated = value['updatedAtMs'];
    final error = value['error'];
    return DiscoverOperation(
      keyId: str('keyId', 256),
      itemName: str('itemName', 256),
      verb: const {'install', 'update', 'uninstall'}.contains(rawVerb)
          ? rawVerb
          : '',
      stage: DiscoverOperationStage.values.firstWhere(
        (stage) => stage.name == value['stage'],
        orElse: () => DiscoverOperationStage.outcomeUnknown,
      ),
      // Tier 13: non-finite updatedAtMs -> 0, never toInt() throw.
      updatedAtMs: rawUpdated is num && rawUpdated.isFinite
          ? rawUpdated.toInt().clamp(0, 4102444800000)
          : 0,
      source: str('source', 512),
      version: str('version', 128),
      ref: str('ref', 512),
      error: error is String
          ? (error.length <= 1024 ? error : error.substring(0, 1024))
          : null,
      enabled: value['enabled'] == true,
      installedVersion: str('installedVersion', 128),
      installedRef: str('installedRef', 512),
      missingEnv: strList('missingEnv'),
      missingDependencies: strList('missingDependencies'),
    );
  }

  final String keyId, itemName, verb, source, version, ref;
  final DiscoverOperationStage stage;
  final int updatedAtMs;
  final String? error;
  final List<String> missingEnv, missingDependencies;
  final bool enabled;
  final String installedVersion, installedRef;

  bool get busy => const {
    DiscoverOperationStage.preparing,
    DiscoverOperationStage.installing,
    DiscoverOperationStage.updating,
    DiscoverOperationStage.verifying,
  }.contains(stage);
  bool get blocksMutation =>
      busy || stage == DiscoverOperationStage.outcomeUnknown;

  DiscoverOperation copyWith({
    DiscoverOperationStage? stage,
    String? error,
    bool clearError = false,
    List<String>? missingEnv,
    List<String>? missingDependencies,
    bool? enabled,
    String? installedVersion,
    String? installedRef,
  }) => DiscoverOperation(
    keyId: keyId,
    itemName: itemName,
    verb: verb,
    source: source,
    version: version,
    ref: ref,
    stage: stage ?? this.stage,
    error: clearError ? null : error ?? this.error,
    missingEnv: missingEnv ?? this.missingEnv,
    missingDependencies: missingDependencies ?? this.missingDependencies,
    enabled: enabled ?? this.enabled,
    installedVersion: installedVersion ?? this.installedVersion,
    installedRef: installedRef ?? this.installedRef,
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );

  Map<String, dynamic> toJson() => {
    'keyId': keyId,
    'itemName': itemName,
    'verb': verb,
    'stage': stage.name,
    'updatedAtMs': updatedAtMs,
    'source': source,
    'version': version,
    'ref': ref,
    if (error != null) 'error': error,
    'missingEnv': missingEnv,
    'missingDependencies': missingDependencies,
    'enabled': enabled,
    'installedVersion': installedVersion,
    'installedRef': installedRef,
  };
}
