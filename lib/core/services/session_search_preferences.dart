import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/model_search.dart' as rust_model_search;
import '../models/connection.dart';

/// Rust session-search plan failed/malformed. Fail-loud, fence at callers.
final class SessionSearchPlanError extends StateError {
  SessionSearchPlanError(super.message);
}

T _sspPlan<T>(T Function() call) {
  try {
    return call();
  } on SessionSearchPlanError {
    rethrow;
  } catch (_) {
    throw SessionSearchPlanError('session search plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

bool _nonAscii(String s) => s.codeUnits.any((c) => c > 127);

/// Consent belongs to one saved connection AND its exact profile selector.
/// A structured, versioned identity cannot collide on separators or reuse the
/// old gateway-wide key. No legacy grant is migrated: the inspected Desktop
/// search hook has no equivalent consent migration, so each scope opts in anew.
String sessionSearchIdentity(SavedConnection connection) {
  final scope = [
    connection.id,
    connection.baseUrl,
    connection.gatewayPrefix,
    connection.desktopGatewayUrl,
    connection.dashboardPrefix,
    connection.dashboardPort,
    connection.gatewayProfile,
  ];
  final twin = 'v2:${jsonEncode(scope)}';
  final port = connection.dashboardPort;
  if (scope.whereType<String>().any(_hasUnpairedSurrogate) ||
      port < -2147483648 ||
      port > 2147483647) {
    return twin;
  }
  final result = _sspPlan(
    () => rust_model_search.searchIdentity(
      id: connection.id,
      baseUrl: connection.baseUrl,
      gatewayPrefix: connection.gatewayPrefix,
      desktopGatewayUrl: connection.desktopGatewayUrl,
      dashboardPrefix: connection.dashboardPrefix,
      dashboardPort: connection.dashboardPort,
      gatewayProfile: connection.gatewayProfile,
    ),
  );
  if (result != twin) throw SessionSearchPlanError('searchIdentity payload');
  return result;
}

/// How the session list search bar resolves a query.
enum SessionSearchMode {
  /// Filter the already-loaded session list on the device. Matches titles,
  /// previews, and model names only — no network call, no message bodies.
  local,

  /// Ask the dashboard's `GET /api/sessions/search` endpoint, which runs an
  /// FTS5 full-text query across stored message content and returns snippets.
  server,

  /// First ask a selected inexpensive model to rewrite a natural-language
  /// question into a focused FTS5 query, then run the same server search.
  ai,
}

extension SessionSearchModeCodec on SessionSearchMode {
  String get storageValue {
    final twin = switch (this) {
      SessionSearchMode.local => 'local',
      SessionSearchMode.server => 'server',
      SessionSearchMode.ai => 'ai',
    };
    final value = _sspPlan(
      () => rust_model_search.searchModeValue(index: index),
    );
    if (value != twin) {
      throw SessionSearchPlanError('searchModeValue payload');
    }
    return value;
  }

  static SessionSearchMode fromStorage(String? raw) {
    final twin = switch (raw?.trim()) {
      'server' => SessionSearchMode.server,
      'ai' => SessionSearchMode.ai,
      _ => SessionSearchMode.local,
    };
    if (raw != null && _hasUnpairedSurrogate(raw)) return twin;
    final code = _sspPlan(() => rust_model_search.searchModeCode(raw: raw));
    if (code == -1) {
      if (raw == null || !_nonAscii(raw)) {
        throw SessionSearchPlanError('searchModeCode decline');
      }
      return twin;
    }
    if (code != twin.index) {
      throw SessionSearchPlanError('searchModeCode payload');
    }
    return twin;
  }
}

/// Model selected for the inexpensive natural-language query rewrite.
class AiSearchModel {
  final String provider;
  final String model;

  const AiSearchModel({required this.provider, required this.model});

  bool get isRecommended {
    final twin = model.toLowerCase().contains('gpt-oss-20b');
    if (_hasUnpairedSurrogate(model)) return twin;
    final code = _sspPlan(
      () => rust_model_search.aiModelRecommendedCode(model: model),
    );
    if (code == -1) {
      if (!_nonAscii(model)) {
        throw SessionSearchPlanError('aiModelRecommendedCode decline');
      }
      return twin;
    }
    if (code != (twin ? 1 : 0)) {
      throw SessionSearchPlanError('aiModelRecommendedCode payload');
    }
    return twin;
  }

  /// Returns configured provider/model pairs, with the inexpensive GPT-OSS
  /// recommendation first and all other choices sorted predictably.
  static List<AiSearchModel> configuredFromOptions(
    Map<String, dynamic> options,
  ) {
    final choices = <AiSearchModel>[];
    final providers = options['providers'];
    if (providers is List) {
      for (final rawProvider in providers.whereType<Map>()) {
        if (rawProvider['authenticated'] != true) continue;
        final provider = rawProvider['slug']?.toString().trim() ?? '';
        final models = rawProvider['models'];
        if (provider.isEmpty || models is! List) continue;
        for (final rawModel in models) {
          final model = rawModel?.toString().trim() ?? '';
          if (model.isNotEmpty) {
            choices.add(AiSearchModel(provider: provider, model: model));
          }
        }
      }
    }
    final twin = [...choices]
      ..sort((a, b) {
        final byRecommendation = (b.isRecommended ? 1 : 0).compareTo(
          a.isRecommended ? 1 : 0,
        );
        if (byRecommendation != 0) return byRecommendation;
        final byProvider = a.provider.compareTo(b.provider);
        return byProvider != 0 ? byProvider : a.model.compareTo(b.model);
      });
    if (choices.any(
      (c) =>
          _hasUnpairedSurrogate(c.provider) || _hasUnpairedSurrogate(c.model),
    )) {
      return twin;
    }
    final plan = _sspPlan(
      () => rust_model_search.aiChoicesSortPlan(
        providers: [for (final c in choices) c.provider],
        models: [for (final c in choices) c.model],
      ),
    );
    if (plan.length == 1 && plan[0] == -1) {
      final trigger = choices.any(
        (c) => _nonAscii(c.provider) || _nonAscii(c.model),
      );
      if (!trigger) {
        throw SessionSearchPlanError('aiChoicesSortPlan decline');
      }
      return twin;
    }
    if (plan.length != choices.length ||
        plan.any((i) => i < 0 || i >= choices.length)) {
      throw SessionSearchPlanError('aiChoicesSortPlan payload');
    }
    // Bandingkan urutan pasangan, bukan indeks: sort Dart tak stabil.
    for (var i = 0; i < plan.length; i++) {
      final got = choices[plan[i]];
      if (got.provider != twin[i].provider || got.model != twin[i].model) {
        throw SessionSearchPlanError('aiChoicesSortPlan payload');
      }
    }
    return twin;
  }
}

/// Persists search choices per saved connection and profile.
///
/// [SessionSearchMode.local] stays the default. Versioned scoped identities
/// deliberately leave legacy gateway-wide choices behind rather than granting
/// access to another profile on upgrade.
class SessionSearchPreferences {
  static const _prefix = 'session_search';
  static final _modeChanges =
      StreamController<({String identity, SessionSearchMode mode})>.broadcast(
        sync: true,
      );

  // Share ordering across retained/replacement browsers addressing one scope.
  // Remove settled tails so a completed widget-test zone is never retained.
  static final _modeWrites = <String, Future<void>>{};
  static final _failedModes = <String>{};

  final SharedPreferences _preferences;

  SessionSearchPreferences(this._preferences);

  static Future<SessionSearchPreferences> open() async {
    return SessionSearchPreferences(await SharedPreferences.getInstance());
  }

  SessionSearchMode readMode({required String connectionIdentity}) {
    if (_modeWrites.containsKey(connectionIdentity) ||
        _failedModes.contains(connectionIdentity)) {
      return SessionSearchMode.local;
    }
    return SessionSearchModeCodec.fromStorage(switch (_preferences.get(
      _key(connectionIdentity, 'mode'),
    )) {
      String value => value,
      _ => null,
    });
  }

  Future<void> saveMode({
    required String connectionIdentity,
    required SessionSearchMode mode,
    bool Function()? maySave,
  }) async {
    if (maySave?.call() == false) return Future<void>.value();
    // Prevalidasi plan sebelum antre/broadcast: PlanError di dalam operasi
    // antre akan menandai _failedModes dan tertutup whenComplete.
    final String key;
    final String modeValue;
    final String localValue;
    try {
      key = _key(connectionIdentity, 'mode');
      modeValue = mode.storageValue;
      localValue = SessionSearchMode.local.storageValue;
    } on SessionSearchPlanError {
      // Consent turun durable secara plain dulu, baru fail-loud: tanpa
      // penulisan fisik terantre, grant in-flight/mode lama hidup lagi.
      _failedModes.add(connectionIdentity);
      if (mode == SessionSearchMode.local) {
        final plainKey =
            '$_prefix.${Uri.encodeComponent(connectionIdentity)}.mode';
        final previous = _modeWrites[connectionIdentity];
        final ready = previous == null
            ? Future<void>.value()
            : previous.then<void>((_) {}, onError: (Object _, StackTrace _) {});
        late final Future<void> revoke;
        revoke = ready
            .then((_) async {
              await _preferences.reload();
              if (!await _preferences.setString(plainKey, 'local')) {
                throw StateError('Search mode revoke was not saved.');
              }
              await _preferences.reload();
              if (_preferences.getString(plainKey) != 'local') {
                throw StateError('Search mode revoke could not be verified.');
              }
            })
            .whenComplete(() {
              if (identical(_modeWrites[connectionIdentity], revoke)) {
                _modeWrites.remove(connectionIdentity);
              }
            });
        _modeWrites[connectionIdentity] = revoke;
        _modeChanges.add((
          identity: connectionIdentity,
          mode: SessionSearchMode.local,
        ));
        await revoke;
      } else {
        _modeChanges.add((
          identity: connectionIdentity,
          mode: SessionSearchMode.local,
        ));
      }
      rethrow;
    }
    final previous = _modeWrites[connectionIdentity];
    final ready = previous == null
        ? Future<void>.value()
        : previous.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    late final Future<void> operation;
    operation = ready
        .then((_) async {
          if (maySave?.call() == false) return;
          try {
            // A legacy preference reload replaces the entire cache. Establish the
            // baseline inside this key's queue, never before acquiring its turn.
            await _preferences.reload();
            if (maySave?.call() == false) return;
            if (!await _preferences.setString(key, modeValue)) {
              throw StateError('Search mode was not saved.');
            }
            // A completed write is not yet an accepted grant. Recheck both after
            // the write and after exact physical readback. A departed prompt can
            // only retract its own captured key, never the newly selected scope.
            if (maySave?.call() != false) await _preferences.reload();
            if (maySave?.call() == false && mode != SessionSearchMode.local) {
              if (!await _preferences.setString(key, localValue)) {
                throw StateError('Stale search mode could not be withdrawn.');
              }
              await _preferences.reload();
              if (_preferences.getString(key) != localValue) {
                throw StateError('Stale search mode could not be verified.');
              }
            } else if (_preferences.getString(key) != modeValue) {
              throw StateError('Search mode could not be verified.');
            }
            // Validasi plan readback di dalam operasi: PlanError permukaan
            // lewat future ini, bukan tertelan whenComplete.
            SessionSearchModeCodec.fromStorage(_preferences.getString(key));
            _failedModes.remove(connectionIdentity);
          } catch (_) {
            // setString updates the cache before physical acknowledgement. Never
            // let a failed grant become authority for a retained/new browser.
            _failedModes.add(connectionIdentity);
            rethrow;
          }
        })
        .whenComplete(() {
          if (!identical(_modeWrites[connectionIdentity], operation)) return;
          _modeWrites.remove(connectionIdentity);
          // Cleanup dulu; PlanError readMode publish local, error asli
          // operasi tetap lewat future-nya.
          SessionSearchMode published;
          try {
            published = readMode(connectionIdentity: connectionIdentity);
          } on SessionSearchPlanError {
            _failedModes.add(connectionIdentity);
            published = SessionSearchMode.local;
          }
          _modeChanges.add((identity: connectionIdentity, mode: published));
        });
    _modeWrites[connectionIdentity] = operation;
    // Revoke before any await. Only confirmed readback can publish a grant.
    _modeChanges.add((
      identity: connectionIdentity,
      mode: SessionSearchMode.local,
    ));
    return operation;
  }

  AiSearchModel? readAiModel({required String connectionIdentity}) {
    final provider = _preferences.getString(
      _key(connectionIdentity, 'ai_provider'),
    );
    final model = _preferences.getString(_key(connectionIdentity, 'ai_model'));
    final AiSearchModel? twin =
        (provider == null ||
            provider.trim().isEmpty ||
            model == null ||
            model.trim().isEmpty)
        ? null
        : AiSearchModel(provider: provider.trim(), model: model.trim());
    if ((provider != null && _hasUnpairedSurrogate(provider)) ||
        (model != null && _hasUnpairedSurrogate(model))) {
      return twin;
    }
    final plan = _sspPlan(
      () => rust_model_search.aiModelReadPlan(provider: provider, model: model),
    );
    if (plan.length == 1 && plan[0].isEmpty) {
      final trigger =
          provider != null &&
          model != null &&
          (_nonAscii(provider) || _nonAscii(model));
      if (!trigger) throw SessionSearchPlanError('aiModelReadPlan decline');
      return twin;
    }
    if (twin == null) {
      if (plan.isNotEmpty) {
        throw SessionSearchPlanError('aiModelReadPlan payload');
      }
      return null;
    }
    if (plan.length != 2 || plan[0] != twin.provider || plan[1] != twin.model) {
      throw SessionSearchPlanError('aiModelReadPlan payload');
    }
    return twin;
  }

  Future<void> saveAiModel({
    required String connectionIdentity,
    required AiSearchModel selection,
  }) async {
    final providerKey = _key(connectionIdentity, 'ai_provider');
    final modelKey = _key(connectionIdentity, 'ai_model');
    final provider = selection.provider.trim();
    final model = selection.model.trim();
    await Future.wait([
      _preferences.setString(providerKey, provider),
      _preferences.setString(modelKey, model),
    ]);
  }

  Future<void> clear({required String connectionIdentity}) async {
    // Withdrawal dulu: PlanError key AI tidak boleh menahan revoke consent.
    Object? planError;
    try {
      await saveMode(
        connectionIdentity: connectionIdentity,
        mode: SessionSearchMode.local,
      );
    } on SessionSearchPlanError catch (e) {
      planError = e;
    }
    // Penghapusan plain tetap tuntas walau plan gagal.
    final ns = Uri.encodeComponent(connectionIdentity);
    String plainOrPlan(String field) {
      try {
        return _key(connectionIdentity, field);
      } on SessionSearchPlanError catch (e) {
        planError ??= e;
        return '$_prefix.$ns.$field';
      }
    }

    final providerKey = plainOrPlan('ai_provider');
    final modelKey = plainOrPlan('ai_model');
    final removed = await Future.wait([
      _preferences.remove(providerKey),
      _preferences.remove(modelKey),
    ]);
    await _preferences.reload();
    if (removed.contains(false) ||
        _preferences.getString(providerKey) != null ||
        _preferences.getString(modelKey) != null) {
      throw StateError('AI search model could not be cleared.');
    }
    final err = planError;
    if (err != null) throw err;
  }

  /// Namespaces keys by connection so identical hosts across profiles cannot
  /// collide, without writing gateway URLs into preference key names.
  static String _key(String connectionIdentity, String field) {
    final namespace = Uri.encodeComponent(connectionIdentity);
    final twin = '$_prefix.$namespace.$field';
    if (_hasUnpairedSurrogate(connectionIdentity) ||
        _hasUnpairedSurrogate(field)) {
      return twin;
    }
    final result = _sspPlan(
      () => rust_model_search.searchPrefKey(
        identity: connectionIdentity,
        field: field,
      ),
    );
    if (result != twin) throw SessionSearchPlanError('searchPrefKey payload');
    return result;
  }
}

/// The active browsers offer literal dashboard search, not AI rewriting.
/// Only the explicit server mode authorizes sending the original query.
class SessionSearchAccess extends ValueNotifier<bool> {
  SessionSearchAccess(this._preferences, this._identity)
    : super(
        _preferences.readMode(connectionIdentity: _identity) ==
            SessionSearchMode.server,
      ) {
    _subscription = SessionSearchPreferences._modeChanges.stream.listen((
      change,
    ) {
      if (change.identity == _identity) {
        value = change.mode == SessionSearchMode.server;
      }
    });
  }

  final SessionSearchPreferences _preferences;
  final String _identity;
  late final StreamSubscription<({String identity, SessionSearchMode mode})>
  _subscription;
  bool _closed = false;

  String get identity => _identity;
  bool get isActive => !_closed;

  Future<void> setServer(bool enabled) async {
    if (_closed) return;
    await _preferences.saveMode(
      connectionIdentity: _identity,
      mode: enabled ? SessionSearchMode.server : SessionSearchMode.local,
      // Withdrawal is durable even when the user leaves immediately. Only a
      // new grant requires the original prompt/browser to remain current.
      maySave: enabled ? () => !_closed : null,
    );
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _subscription.cancel();
    super.dispose();
  }
}
