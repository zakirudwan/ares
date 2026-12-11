import 'dart:convert';

import 'connection_manager.dart';
import 'model_admin.dart';
import '../../src/rust/api/remote_model_admin.dart' as rust_rma;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rmaNativeFailed = false;
void _rmaNoteFailure(Object error) {
  if (_rmaNativeFailed) return;
  _rmaNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _rmaNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _rmaNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _rmaPlan(Object Function() call, int Function() fallback, int max) {
  if (_rmaNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _rmaNoteFailure(e);
    return fallback();
  }
}

int _rmaProfilePlan(String? profile) => _rmaPlan(
  () => rust_rma.rmaProfileQuery(
    hasProfile: profile != null,
    profileEmpty: profile != null && profile.isEmpty,
  ),
  () => profile == null || profile.isEmpty ? 0 : 1,
  1,
);

int _rmaOkFalsePlan(Map<String, dynamic> saved) => _rmaPlan(
  () => rust_rma.rmaOkFalse(okIsFalse: saved['ok'] == false),
  () => saved['ok'] == false ? 1 : 0,
  1,
);

int _rmaOkTruePlan(Map<String, dynamic> saved) => _rmaPlan(
  () => rust_rma.rmaOkTrue(okIsTrue: saved['ok'] == true),
  () => saved['ok'] != true ? 0 : 1,
  1,
);

int _rmaRegexPlan(bool regexOk) => _rmaPlan(
  () => rust_rma.rmaRegexGate(regexOk: regexOk),
  () => regexOk ? 1 : 0,
  1,
);

/// Profile-scoped provider, delegation, mixture and billing calls.
///
/// Billing mutations are ordinary gateway methods. This type does not decide
/// that the user consented; the screen asks first and then calls them once.
class RemoteModelAdmin {
  final DashboardClient client;
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )?
  rpc;

  RemoteModelAdmin(this.client, {this.rpc});

  Map<String, String>? get _profileQuery {
    final profile = client.gatewayProfile;
    if (_rmaProfilePlan(profile) == 0) return null;
    return {'profile': profile!};
  }

  Future<Map<String, dynamic>> _exchange(
    String method,
    String path, {
    Object? body,
    bool profileQuery = true,
  }) async {
    final response = await client.apiRequest(
      method,
      path,
      body: body,
      queryParameters: profileQuery ? _profileQuery : null,
    );
    if (_rmaPlan(
          () => rust_rma.rmaExchangeStatus(statusCode: response.statusCode),
          () => response.statusCode < 200 || response.statusCode >= 300 ? 0 : 1,
          1,
        ) ==
        0) {
      throw ModelAdminException(
        ModelAdminFailure.httpError,
        statusCode: response.statusCode,
      );
    }
    final bodyEmpty = response.body.trim().isEmpty;
    if (_rmaPlan(
          () => rust_rma.rmaExchangeShape(phase: 0, flag: bodyEmpty),
          () => response.body.trim().isEmpty ? 1 : 0,
          1,
        ) ==
        1) {
      return {};
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw const ModelAdminException(ModelAdminFailure.responseUnreadable);
    }
    if (_rmaPlan(
          () => rust_rma.rmaExchangeShape(phase: 1, flag: decoded is Map),
          () => decoded is! Map ? 0 : 1,
          1,
        ) ==
        0) {
      throw const ModelAdminException(ModelAdminFailure.responseShape);
    }
    return (decoded as Map).map(
      (key, value) => MapEntry(key.toString(), value),
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params,
  ) async {
    final send = rpc;
    if (send == null) {
      throw const ModelAdminException(ModelAdminFailure.connectBeforeChange);
    }
    final response = await send(method, params);
    final error = response['error'];
    final hasJsonrpc = response.containsKey('jsonrpc');
    final hasResult = !hasJsonrpc && response.containsKey('result');
    if (_rmaPlan(
          () => rust_rma.rmaEnvelope(
            hasJsonrpc: hasJsonrpc,
            hasResult: hasResult,
            rpcError:
                !hasJsonrpc &&
                !hasResult &&
                error is Map &&
                error['code'] != null,
          ),
          () =>
              response.containsKey('jsonrpc') ||
                  response.containsKey('result') ||
                  (error is Map && error['code'] != null)
              ? 1
              : 0,
          1,
        ) ==
        0) {
      return response;
    }
    final hasError = error != null;
    final errorIsMap = hasError && error is Map;
    final errorPlan = _rmaPlan(
      () => rust_rma.rmaCallError(
        hasError: hasError,
        errorIsMap: errorIsMap,
        codeMethodMissing: errorIsMap && error['code'] == -32601,
      ),
      () => error is Map && error['code'] == -32601
          ? 1
          : (error != null ? (error is Map ? 2 : 3) : 0),
      3,
    );
    if (errorPlan == 1) {
      throw const ModelAdminException(ModelAdminFailure.operationUnavailable);
    }
    if (errorPlan == 2) {
      throw ModelAdminException.server((error as Map)['message']?.toString());
    }
    if (errorPlan == 3) {
      throw const ModelAdminException(ModelAdminFailure.requestRefused);
    }
    final result = response['result'];
    if (_rmaPlan(
          () => rust_rma.rmaCallResult(resultIsMap: result is Map),
          () => result is Map ? 1 : 0,
          1,
        ) ==
        1) {
      return (result as Map).map(
        (key, value) => MapEntry(key.toString(), value),
      );
    }
    throw const ModelAdminException(ModelAdminFailure.responseShape);
  }

  Future<List<ProviderKeyGroup>> keys() async =>
      providerKeyGroups(await _exchange('GET', 'env'));

  Future<void> saveKey(String envKey, String value) async {
    final key = envKey.trim();
    final secret = value.trim();
    final keyRegexOk = RegExp(r'^[A-Z][A-Z0-9_]{0,127}$').hasMatch(key);
    if (_rmaPlan(
          () => rust_rma.rmaSaveKey(
            keyRegexOk: keyRegexOk,
            secretEmpty: keyRegexOk && secret.isEmpty,
            secretLen: keyRegexOk ? secret.length : 0,
          ),
          () =>
              !RegExp(r'^[A-Z][A-Z0-9_]{0,127}$').hasMatch(key) ||
                  secret.isEmpty ||
                  secret.length > 4096
              ? 0
              : 1,
          1,
        ) ==
        0) {
      throw const ModelAdminException(ModelAdminFailure.keyRequired);
    }
    final saved = await _exchange(
      'PUT',
      'env',
      body: {'key': key, 'value': secret, 'provider_setup': true},
    );
    if (_rmaOkFalsePlan(saved) == 1) {
      throw const ModelAdminException(ModelAdminFailure.keySaveFailed);
    }
  }

  Future<void> clearKey(String envKey) async {
    final key = envKey.trim();
    if (_rmaRegexPlan(RegExp(r'^[A-Z][A-Z0-9_]{0,127}$').hasMatch(key)) == 0) {
      throw const ModelAdminException(ModelAdminFailure.keyClearRequired);
    }
    final cleared = await _exchange('DELETE', 'env', body: {'key': key});
    if (_rmaOkFalsePlan(cleared) == 1) {
      throw const ModelAdminException(ModelAdminFailure.keyClearFailed);
    }
  }

  Future<List<NamedEndpoint>> endpoints() async =>
      namedEndpoints(await _exchange('GET', 'providers/custom-endpoints'));

  Future<EndpointTestResult> testEndpoint(EndpointDraft draft) async {
    final body = await _exchange(
      'POST',
      'providers/custom-endpoints/validate',
      body: endpointRequestBody(draft),
    );
    return endpointTestResult(body);
  }

  Future<void> saveEndpoint(EndpointDraft draft) async {
    final saved = await _exchange(
      'POST',
      'providers/custom-endpoints',
      body: endpointRequestBody(draft),
    );
    if (_rmaOkFalsePlan(saved) == 1) {
      throw const ModelAdminException(ModelAdminFailure.endpointSaveFailed);
    }
  }

  Future<void> activateEndpoint(String id) async {
    if (_rmaRegexPlan(RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(id)) == 0) {
      throw const ModelAdminException(ModelAdminFailure.endpointIdInvalid);
    }
    final activated = await _exchange(
      'POST',
      'providers/custom-endpoints/${Uri.encodeComponent(id)}/activate',
    );
    final activateOkTrue = activated['ok'] == true;
    if (_rmaPlan(
          () => rust_rma.rmaActivateResult(
            okTrue: activateOkTrue,
            modelIsString: activateOkTrue && activated['model'] is String,
          ),
          () =>
              activated['ok'] != true || activated['model'] is! String ? 0 : 1,
          1,
        ) ==
        0) {
      throw const ModelAdminException(ModelAdminFailure.endpointActivateFailed);
    }
  }

  Future<void> deleteEndpoint(String id) async {
    if (_rmaRegexPlan(RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(id)) == 0) {
      throw const ModelAdminException(ModelAdminFailure.endpointIdInvalid);
    }
    await _exchange(
      'DELETE',
      'providers/custom-endpoints/${Uri.encodeComponent(id)}',
    );
  }

  Future<List<ProviderAccountRow>> accounts() async {
    if (client.providerOAuthUnavailableReason != null) {
      throw const ModelAdminException(ModelAdminFailure.accountsSecureRequired);
    }
    try {
      return providerAccounts(await client.getProviderOAuthCatalog());
    } on StateError {
      throw const ModelAdminException(ModelAdminFailure.accountsReadFailed);
    }
  }

  Future<void> disconnectAccount(String providerId) async {
    try {
      await client.disconnectProviderOAuth(providerId);
    } on StateError {
      throw const ModelAdminException(
        ModelAdminFailure.accountDisconnectFailed,
      );
    } on ArgumentError {
      throw const ModelAdminException(
        ModelAdminFailure.accountNotDisconnectable,
      );
    }
  }

  Future<Map<String, dynamic>> delegation() =>
      _exchange('GET', 'delegation/routing');

  Future<void> selectDelegationBackend(
    String backend,
    List<String> allowed,
  ) async {
    if (!allowed.contains(backend)) {
      throw const ModelAdminException(ModelAdminFailure.backendRequired);
    }
    final saved = await _exchange(
      'PUT',
      'delegation/backend',
      body: {'backend': backend},
    );
    if (_rmaOkTruePlan(saved) == 0) {
      throw const ModelAdminException(ModelAdminFailure.backendSaveFailed);
    }
  }

  Future<void> saveModelRoutes({
    required List<Map<String, dynamic>> routes,
    required String? defaultRoute,
  }) async {
    final saved = await _exchange(
      'PUT',
      'delegation/backends/model_map',
      body: modelRouteBody(routes: routes, defaultRoute: defaultRoute),
    );
    if (_rmaOkTruePlan(saved) == 0) {
      throw const ModelAdminException(ModelAdminFailure.routesSaveFailed);
    }
  }

  Future<void> saveProfileRoutes({
    required List<Map<String, dynamic>> profiles,
    required String? defaultProfile,
  }) async {
    final names = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final profile in profiles) {
      final name = profile['name']?.toString().trim() ?? '';
      final nameEmpty = name.isEmpty;
      final nameLen = nameEmpty ? 0 : name.length;
      final rowPlan = _rmaPlan(
        () => rust_rma.rmaProfileRow(
          nameEmpty: nameEmpty,
          nameLen: nameLen,
          alreadyPresent: !nameEmpty && nameLen <= 128 && names.contains(name),
        ),
        () => name.isEmpty || name.length > 128
            ? 0
            : (names.contains(name) ? 1 : 2),
        2,
      );
      if (rowPlan == 0) {
        throw const ModelAdminException(ModelAdminFailure.profileRouteRequired);
      }
      if (rowPlan == 1) {
        throw const ModelAdminException(ModelAdminFailure.profileRouteUnique);
      }
      names.add(name);
      rows.add({
        ...profile,
        'name': name,
        'description': profile['description']?.toString() ?? '',
      });
    }
    if (_rmaPlan(
          () => rust_rma.rmaProfileDefault(
            hasDefault: defaultProfile != null,
            defaultInNames:
                defaultProfile != null && names.contains(defaultProfile),
          ),
          () =>
              defaultProfile != null && !names.contains(defaultProfile) ? 0 : 1,
          1,
        ) ==
        0) {
      throw const ModelAdminException(
        ModelAdminFailure.profileRouteDefaultInvalid,
      );
    }
    final saved = await _exchange(
      'PUT',
      'delegation/backends/profile_routes',
      body: {'profiles': rows, 'default': defaultProfile},
    );
    if (_rmaOkTruePlan(saved) == 0) {
      throw const ModelAdminException(
        ModelAdminFailure.profileRoutesSaveFailed,
      );
    }
  }

  Future<DelegationLimits> limits() async =>
      delegationLimitsFromConfig(await _exchange('GET', 'config'));

  Future<void> saveLimits(DelegationLimits limits) async {
    final profile = client.gatewayProfile;
    final saved = await _exchange(
      'PUT',
      'config',
      profileQuery: false,
      body: {
        'config': {'delegation': delegationLimitsPatch(limits)},
        if (_rmaProfilePlan(profile) == 1) 'profile': profile,
      },
    );
    if (_rmaOkFalsePlan(saved) == 1) {
      throw const ModelAdminException(ModelAdminFailure.limitsSaveFailed);
    }
  }

  Future<Map<String, dynamic>> mixture() => _exchange('GET', 'model/moa');

  Future<void> saveMixture(Map<String, dynamic> body) async {
    final saved = await _exchange('PUT', 'model/moa', body: body);
    if (_rmaOkFalsePlan(saved) == 1) {
      throw const ModelAdminException(ModelAdminFailure.mixtureSaveFailed);
    }
  }

  Future<void> applyPreset({
    required String sessionId,
    required ModelPreset preset,
  }) async {
    final id = checkedSessionId(sessionId);
    final presetMask = _rmaPlan(
      () => rust_rma.rmaPresetMask(
        hasEffort: preset.effort != null,
        hasFast: preset.fast != null,
      ),
      () => (preset.effort != null ? 1 : 0) | (preset.fast != null ? 2 : 0),
      3,
    );
    if (presetMask & 1 != 0) {
      await _call('config.set', {
        'key': 'reasoning',
        'session_id': id,
        'value': preset.effort,
      });
    }
    if (presetMask & 2 != 0) {
      await _call('config.set', {
        'key': 'fast',
        'session_id': id,
        'value': preset.fast! ? 'fast' : 'normal',
      });
    }
  }

  Future<EffortClamp?> routeClamp(String sessionId) async {
    final info = await _call('session.info', {
      'session_id': checkedSessionId(sessionId),
    });
    final nested = info['info'] is Map
        ? Map<String, dynamic>.from(info['info'] as Map)
        : info;
    return reasoningEffortClamp(
      nested['reasoning_effort']?.toString(),
      nested['reasoning_effort_wire']?.toString(),
    );
  }

  Future<Map<String, dynamic>> billingState() => _call('billing.state', {});

  Future<Map<String, dynamic>> subscriptionState() =>
      _call('subscription.state', {});

  Future<Map<String, dynamic>> buyCredits(
    String amount, {
    String? idempotencyKey,
  }) {
    final selected = amount.trim();
    final amountEmpty = selected.isEmpty;
    final supplied = amountEmpty ? '' : (idempotencyKey?.trim() ?? '');
    final buyPlan = _rmaPlan(
      () => rust_rma.rmaBuyGate(
        amountEmpty: amountEmpty,
        suppliedEmpty: !amountEmpty && supplied.isEmpty,
      ),
      () => selected.isEmpty ? 0 : (supplied.isEmpty ? 1 : 2),
      2,
    );
    if (buyPlan == 0) {
      throw const ModelAdminException(ModelAdminFailure.creditAmountRequired);
    }
    final key = buyPlan == 1 ? newIdempotencyKey() : supplied;
    return _call('billing.charge', {
      'amount_usd': selected,
      'idempotency_key': key,
    }).then((result) => {...result, 'idempotency_key': key});
  }

  Future<Map<String, dynamic>> chargeStatus(String chargeId) {
    final id = chargeId.trim();
    if (id.isEmpty) {
      throw const ModelAdminException(ModelAdminFailure.chargeCheckFailed);
    }
    return _call('billing.charge_status', {'charge_id': id});
  }

  /// Poll `billing.charge_status` the way Desktop does: every 2 seconds, for
  /// at most 5 minutes, honouring a retry_after on a retryable refusal.
  /// A timeout or transport error stops as unknown so the same charge can be
  /// retried without minting another one.
  Future<Map<String, dynamic>> watchCharge(String chargeId) async {
    final started = DateTime.now();
    while (true) {
      Map<String, dynamic> status;
      try {
        status = await chargeStatus(chargeId);
      } catch (error) {
        if (chargeSendIsAmbiguous(error)) {
          return {'outcome': 'unknown'};
        }
        rethrow;
      }
      final outcome = classifyChargeStatus(status);
      final outcomeCode = outcome == 'settled'
          ? 0
          : (outcome == 'failed' ? 1 : (outcome == 'unknown' ? 2 : 3));
      final watchPlan = _rmaPlan(
        () => rust_rma.rmaWatchOutcome(
          outcomeCode: outcomeCode,
          capReached:
              outcomeCode == 3 &&
              DateTime.now().difference(started) >= chargePollCap,
        ),
        () =>
            outcome == 'settled' || outcome == 'failed' || outcome == 'unknown'
            ? 0
            : (DateTime.now().difference(started) >= chargePollCap ? 1 : 2),
        2,
      );
      if (watchPlan == 0) {
        return {...status, 'outcome': outcome};
      }
      if (watchPlan == 1) {
        return {...status, 'outcome': 'unknown'};
      }
      await Future<void>.delayed(chargeStatusWait(status));
    }
  }

  Future<Map<String, dynamic>> setAutoReload({
    required bool enabled,
    required String thresholdUsd,
    required String reloadToUsd,
  }) {
    if (thresholdUsd.trim().isEmpty || reloadToUsd.trim().isEmpty) {
      throw const ModelAdminException(ModelAdminFailure.reloadAmountsMissing);
    }
    return _call('billing.auto_reload', {
      'enabled': enabled,
      'threshold': thresholdUsd,
      'top_up_amount': reloadToUsd,
    });
  }

  Future<Map<String, dynamic>> setKeepGoing(bool enabled) =>
      _call('billing.keep_going_on_credits', {'enabled': enabled});

  Future<Map<String, dynamic>> previewPlan(String tierId) {
    if (tierId.trim().isEmpty) {
      throw const ModelAdminException(ModelAdminFailure.planRequired);
    }
    return _call('subscription.preview', {'subscription_type_id': tierId});
  }

  Future<Map<String, dynamic>> schedulePlan(String tierId, String? effect) {
    if (!planChangeCanCommit(effect)) {
      throw const ModelAdminException(ModelAdminFailure.planScheduledOnly);
    }
    return _call('subscription.change', {'subscription_type_id': tierId});
  }
}
