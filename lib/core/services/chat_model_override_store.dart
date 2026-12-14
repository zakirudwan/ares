import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/model_override.dart' as rust_override;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ModelOverridePlanError extends StateError {
  ModelOverridePlanError(super.message);
}

T _overridePlan<T>(T Function() call) {
  try {
    return call();
  } on ModelOverridePlanError {
    rethrow;
  } catch (err) {
    throw ModelOverridePlanError('plan failed: $err');
  }
}

const _nonAsciiWs = {
  0x85,
  0xa0,
  0x1680,
  0x2000,
  0x2001,
  0x2002,
  0x2003,
  0x2004,
  0x2005,
  0x2006,
  0x2007,
  0x2008,
  0x2009,
  0x200a,
  0x2028,
  0x2029,
  0x202f,
  0x205f,
  0x3000,
  0xfeff,
};

bool _hasNonAsciiWs(String? v) =>
    v != null && v.codeUnits.any(_nonAsciiWs.contains);

class ChatModelOverride {
  final String provider;
  final String model;
  final String? reasoningEffort;

  const ChatModelOverride({
    required this.provider,
    required this.model,
    this.reasoningEffort,
  });
}

/// Persists a model override independently for each connection and chat.
///
/// The encoded namespace avoids leaking gateway URLs into preference keys while
/// still preventing identical session IDs from colliding across connections.
class ChatModelOverrideStore {
  static const _prefix = 'chat_model_override';

  final SharedPreferences _preferences;

  ChatModelOverrideStore(this._preferences);

  static Future<ChatModelOverrideStore> open() async {
    return ChatModelOverrideStore(await SharedPreferences.getInstance());
  }

  ChatModelOverride? read({
    required String connectionIdentity,
    required String sessionId,
  }) {
    final provider = _preferences.getString(
      _key(connectionIdentity, sessionId, 'provider'),
    );
    final model = _preferences.getString(
      _key(connectionIdentity, sessionId, 'model'),
    );
    final reasoningEffort = _preferences.getString(
      _key(connectionIdentity, sessionId, 'reasoning_effort'),
    );
    final want =
        (provider == null ||
            provider.trim().isEmpty ||
            model == null ||
            model.trim().isEmpty)
        ? null
        : ChatModelOverride(
            provider: provider.trim(),
            model: model.trim(),
            reasoningEffort: reasoningEffort?.trim().isEmpty == false
                ? reasoningEffort!.trim()
                : null,
          );
    final plan = _overridePlan(
      () => rust_override.modelOverrideReadPlan(
        provider: provider,
        model: model,
        reasoningEffort: reasoningEffort,
      ),
    );
    // Decline sah: non-ASCII whitespace keeps Dart trim.
    if (plan == null) {
      if (![provider, model, reasoningEffort].any(_hasNonAsciiWs)) {
        throw ModelOverridePlanError('override read declined plain input');
      }
      return want;
    }
    final wantPlan = want == null
        ? const <String>[]
        : [want.provider, want.model, want.reasoningEffort ?? ''];
    if (plan.length != wantPlan.length ||
        plan.asMap().entries.any((e) => e.value != wantPlan[e.key])) {
      throw ModelOverridePlanError('override read mismatch');
    }
    return want;
  }

  Future<void> save({
    required String connectionIdentity,
    required String sessionId,
    required String provider,
    required String model,
    String? reasoningEffort,
  }) async {
    final normalizedProvider = provider.trim();
    final normalizedModel = model.trim();
    final normalizedEffort = reasoningEffort?.trim().toLowerCase() ?? '';
    // Precompute plan + all keys before first write (no partial write).
    final providerKey = _key(connectionIdentity, sessionId, 'provider');
    final modelKey = _key(connectionIdentity, sessionId, 'model');
    final effortKey = _key(connectionIdentity, sessionId, 'reasoning_effort');
    final plan = _overridePlan(
      () => rust_override.modelOverrideSavePlan(
        provider: provider,
        model: model,
        reasoningEffort: reasoningEffort,
      ),
    );
    if (plan == null) {
      bool nonAsciiWs(String? v) => _hasNonAsciiWs(v);
      final effortNonAscii =
          reasoningEffort != null &&
          reasoningEffort.codeUnits.any((u) => u > 127);
      if (!nonAsciiWs(provider) && !nonAsciiWs(model) && !effortNonAscii) {
        throw ModelOverridePlanError('override save declined plain input');
      }
    } else {
      final wantPlan = (normalizedProvider.isEmpty || normalizedModel.isEmpty)
          ? const <String>[]
          : [normalizedProvider, normalizedModel, normalizedEffort];
      if (plan.length != wantPlan.length ||
          plan.asMap().entries.any((e) => e.value != wantPlan[e.key])) {
        throw ModelOverridePlanError('override save mismatch');
      }
    }
    if (normalizedProvider.isEmpty || normalizedModel.isEmpty) {
      throw ArgumentError('Provider and model are required');
    }
    await _preferences.setString(providerKey, normalizedProvider);
    await _preferences.setString(modelKey, normalizedModel);
    if (normalizedEffort.isEmpty) {
      await _preferences.remove(effortKey);
    } else {
      await _preferences.setString(effortKey, normalizedEffort);
    }
  }

  String _key(String connectionIdentity, String sessionId, String field) {
    final namespace = base64Url
        .encode(utf8.encode('$connectionIdentity\u0000$sessionId'))
        .replaceAll('=', '');
    final want = '$_prefix.$namespace.$field';
    final key = _overridePlan(
      () => rust_override.modelOverrideKey(
        connectionIdentity: connectionIdentity,
        sessionId: sessionId,
        field: field,
      ),
    );
    if (key != want) throw ModelOverridePlanError('override key mismatch');
    return want;
  }
}
